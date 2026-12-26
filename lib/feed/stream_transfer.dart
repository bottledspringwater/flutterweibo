import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../diagnostics/diagnostic_log.dart';
import '../reading/media_cache.dart';
import '../session/weibo_site.dart';
import 'stream_downloader.dart';
import 'stream_manifest.dart';
import 'stream_muxer.dart';

final _manifestExtension = RegExp(r'\.(m3u8|mpd)$', caseSensitive: false);
final _contentRange = RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$');

typedef StreamMux = Future<void> Function(
    List<String> inputs, File output, Duration duration,
    {bool Function()? isActive,
    void Function(double)? onProgress,
    required bool expectAudio,
    required bool expectVideo,
    int? maxOutputBytes});

class StreamTransferResponse {
  const StreamTransferResponse(
      {required this.bytes,
      required this.contentType,
      this.length = -1,
      this.statusCode = 200,
      this.contentRange,
      this.uri,
      this.close});
  final Stream<List<int>> bytes;
  final String contentType;
  final int length, statusCode;
  final String? contentRange;
  final Uri? uri;
  final void Function()? close;
}

/// Owns only controlled HTTPS requests and a local, disposable remux workspace.
class StreamTransfer {
  StreamTransfer(
      {Future<StreamTransferResponse> Function(Uri, StreamByteRange?)? fetch,
      HttpClient Function()? client,
      StreamMux? mux,
      int maxBytes = StreamDownloader.defaultMaxBytes})
      : maxBytes = maxBytes.clamp(0, StreamDownloader.defaultMaxBytes),
        _fetch = fetch,
        _client = client,
        _mux = mux ?? StreamMuxer().mux;
  final Future<StreamTransferResponse> Function(Uri, StreamByteRange?)? _fetch;
  final HttpClient Function()? _client;
  final StreamMux _mux;
  final int maxBytes;
  static HttpClient? _sharedClient;

  static HttpClient _defaultSharedClient() => _sharedClient ??= HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..maxConnectionsPerHost = 6;

  static bool isManifest(Uri uri, String contentType) {
    final type = contentType.split(';').first.trim().toLowerCase();
    return const {
          'application/vnd.apple.mpegurl',
          'application/x-mpegurl',
          'audio/mpegurl',
          'audio/x-mpegurl',
          'application/dash+xml',
        }.contains(type) ||
        _manifestExtension.hasMatch(uri.path);
  }

  static void validate(Uri uri) {
    if (!MediaCache.allowed(uri) ||
        uri.hasFragment ||
        MediaCache.isPrivateAttachment(uri))
      throw const FormatException('Unsupported stream URL');
  }

  Future<StreamTransferResponse> fetch(Uri uri,
      [StreamByteRange? range]) async {
    validate(uri);
    if (_fetch != null) return _fetch(uri, range);
    final customClient = _client;
    final client = customClient != null
        ? (customClient()..connectionTimeout = const Duration(seconds: 20))
        : _defaultSharedClient();
    void closeClient() {
      if (customClient != null) client.close(force: true);
    }

    try {
      var current = uri;
      final seen = <Uri>{};
      for (var redirects = 0; redirects <= 5; redirects++) {
        validate(current);
        if (!seen.add(current)) throw const HttpException('Redirect loop');
        // A pooled connection may have gone idle before this GET.
        late final HttpClientResponse response;
        for (var attempt = 0;; attempt++) {
          try {
            final opening = client.getUrl(current);
            final request = await opening.timeout(const Duration(seconds: 30),
                onTimeout: () {
              unawaited(opening.then((r) => r.abort(), onError: (Object _) {}));
              throw TimeoutException(
                  'Stream open timed out', const Duration(seconds: 30));
            });
            request.followRedirects = false;
            request.headers
                .set(HttpHeaders.refererHeader, 'https://m.weibo.cn/');
            request.headers
                .set(HttpHeaders.userAgentHeader, WeiboSite.mobileUserAgent);
            request.headers.set(
                HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
            if (range != null) {
              request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
              request.headers.set(
                  HttpHeaders.rangeHeader, 'bytes=${range.start}-${range.end}');
            }
            try {
              response =
                  await request.close().timeout(const Duration(seconds: 30));
            } catch (_) {
              request.abort();
              rethrow;
            }
            break;
          } on SocketException {
            if (customClient != null || attempt != 0) rethrow;
          } on HttpException {
            if (customClient != null || attempt != 0) rethrow;
          }
        }
        var bodyClaimed = false;
        Future<void> discardBody() async {
          if (bodyClaimed) return;
          bodyClaimed = true;
          await cancelUnusedStreamBody(response);
        }

        try {
          if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
            // Release the connection before resolving or validating Location.
            await discardBody();
            final location = response.headers.value(HttpHeaders.locationHeader);
            if (location == null || redirects == 5) {
              throw const HttpException('Invalid media redirect');
            }
            final next = current.resolve(location);
            validate(next);
            current = next;
            continue;
          }
          if (response.statusCode != (range == null ? 200 : 206)) {
            DiagnosticLog.app.record(
              DiagnosticEvent.http,
              DiagnosticOutcome.failed,
              stage: DiagnosticStage.response,
              path: sanitizedMediaDiagnosticPath(current),
              http: response.statusCode,
            );
            throw const HttpException('Media unavailable');
          }
          final contentRange =
              response.headers.value(HttpHeaders.contentRangeHeader);
          if (range != null &&
              (response.compressionState !=
                      HttpClientResponseCompressionState.notCompressed ||
                  (response.headers
                              .value(HttpHeaders.contentEncodingHeader)
                              ?.toLowerCase() ??
                          'identity') !=
                      'identity')) {
            throw const HttpException('Compressed media byte range');
          }
          if (range != null && !_validRange(contentRange, range)) {
            throw const HttpException('Invalid media byte range');
          }
          var closed = false;
          return StreamTransferResponse(
              bytes: Stream<List<int>>.eventTransformed(response, (sink) {
                bodyClaimed = true;
                return sink;
              }),
              contentType: response.headers.contentType?.mimeType ?? '',
              length: response.compressionState ==
                      HttpClientResponseCompressionState.decompressed
                  ? -1
                  : response.contentLength,
              statusCode: response.statusCode,
              contentRange: contentRange,
              uri: current,
              close: () {
                if (closed) return;
                closed = true;
                unawaited(discardBody());
                closeClient();
              });
        } catch (_) {
          await discardBody();
          rethrow;
        }
      }
      throw const HttpException('Too many media redirects');
    } catch (_) {
      closeClient();
      rethrow;
    }
  }

  static bool _validRange(String? value, StreamByteRange range) {
    final match =
        _contentRange.firstMatch(value ?? '');
    return match != null &&
        int.parse(match[1]!) == range.start &&
        int.parse(match[2]!) == range.end &&
        (match[3] == '*' || int.parse(match[3]!) > range.end);
  }

  Future<File> run(Uri uri, Directory parent,
      {String? manifest,
      File? outputFile,
      Future<void> Function(int)? reserveBytes,
      bool Function()? isActive,
      void Function(double)? onProgress}) async {
    void check() {
      if (isActive?.call() == false) throw const MediaCacheCancelled();
    }

    check();
    validate(uri);
    final canonical = <Uri, Uri>{};
    Future<String> text(Uri source) async {
      check();
      if (source == uri && manifest != null) return manifest;
      final response = await fetch(source);
      var readingBody = false;
      try {
        canonical[source] = response.uri ?? source;
        validate(canonical[source]!);
        final bytes = <int>[];
        readingBody = true;
        await for (final chunk
            in response.bytes.timeout(const Duration(seconds: 30))) {
          check();
          if (bytes.length + chunk.length > 2 * 1024 * 1024)
            throw const FormatException('Manifest too large');
          bytes.addAll(chunk);
        }
        if (response.length >= 0 && response.length != bytes.length)
          throw const HttpException('Incomplete manifest');
        return utf8.decode(bytes);
      } finally {
        if (response.close case final close?) {
          close();
        } else if (!readingBody) {
          await cancelUnusedStreamBody(response.bytes);
        }
      }
    }

    StreamDownloadResult? staged;
    File? output;
    var success = false;
    try {
      final plan = await StreamManifestResolver(
          fetchManifest: text,
          validateUri: validate,
          canonicalUri: (source) => canonical[source] ?? source).resolve(uri);
      check();
      var stagedBytes = 0;
      staged = await StreamDownloader(
              fetch: (source, range) async {
                final response = await fetch(source, range);
                return StreamFetchResponse(
                    bytes: response.bytes,
                    length: response.length,
                    statusCode: response.statusCode,
                    contentRange: response.contentRange,
                    close: response.close);
              },
              validateUri: validate,
              maxBytes: maxBytes)
          .download(plan, parent,
              reserveBytes: (bytes) async {
                stagedBytes = bytes;
                await reserveBytes?.call(bytes * 2 + 1024 * 1024);
              },
              isActive: isActive,
              onProgress: (received, total) {
                // A multi-resource plan does not know the final size in advance.
                final fraction = total == null
                    ? received / (received + 8 * 1024 * 1024)
                    : (received / total).clamp(0, 1);
                onProgress?.call(fraction * .8);
              });
      check();
      onProgress?.call(.8);
      check();
      final outputBudget = stagedBytes + 1024 * 1024;
      final target = outputFile ??
          File(
              '${parent.path}/stream-${DateTime.now().microsecondsSinceEpoch}.mp4');
      if (await target.exists())
        throw const FileSystemException('Output already exists');
      output = target;
      await _mux(staged.inputPaths, output, staged.duration,
          isActive: isActive,
          expectAudio: staged.expectsAudio,
          expectVideo: staged.expectsVideo,
          maxOutputBytes: outputBudget,
          onProgress: (value) =>
              onProgress?.call(.8 + value.clamp(0, 1) * .19));
      check();
      final size = await output.length();
      if (size == 0 || size > outputBudget || size > maxBytes)
        throw const FormatException('Invalid complete video size');
      await reserveBytes?.call(stagedBytes + size);
      check();
      await staged.dispose();
      staged = null;
      check();
      onProgress?.call(1);
      success = true;
      return output;
    } on StreamDownloadCancelled {
      throw const MediaCacheCancelled();
    } on StreamMuxCancelled {
      throw const MediaCacheCancelled();
    } catch (_) {
      if (isActive?.call() == false) throw const MediaCacheCancelled();
      rethrow;
    } finally {
      try {
        await staged?.dispose();
      } finally {
        // The result belongs to the caller after validation and cleanup succeed.
        if (output != null && !success && await output.exists()) {
          await output.delete();
        }
      }
    }
  }
}
