import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:collection';
import '../diagnostics/diagnostic_log.dart';
import '../feed/stream_transfer.dart';
import 'reading_store.dart';

final _mediaHostPrefix = RegExp(r'^(?:w[xw][1-4]|ss(?:[1-9]|1[0-6]))$');

/// Emits only fixed media buckets so signed URLs and IDs stay out of logs.
String sanitizedMediaDiagnosticPath(Uri uri) {
  final label = uri.host.toLowerCase().split('.').first;
  final host = _mediaHostPrefix.stringMatch(label) == label ||
          const {'h5', 'n', 'photo', 'tvax', 'tva'}.contains(label)
      ? label
      : 'other';
  final segments = uri.path.toLowerCase().split('/');
  final first = segments.length > 2 ? segments[1] : '';
  final size = const {
    'orj360',
    'orj480',
    'bmiddle',
    'thumbnail',
    'thumb180',
    'thumb150',
    'large',
    'largest',
    'original',
    'mw690',
    'mw1024',
    'mw2000',
    'wap360',
    'wap720',
    'crop',
  }.contains(first)
      ? first
      : 'other';
  final name = segments.last;
  final dot = name.lastIndexOf('.');
  final suffix = dot > 0 ? name.substring(dot + 1) : '';
  final ext = const {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'heic',
    'avif',
    'mp4',
    'mov',
    'm3u8',
  }.contains(suffix)
      ? suffix
      : 'none';
  return '/media/$host/$size/$ext';
}

class OfflineStorageFull implements Exception {
  const OfflineStorageFull();
}

class MediaCacheCancelled implements Exception {
  const MediaCacheCancelled();
}

class MediaResponse {
  const MediaResponse(
      {required this.bytes,
      required this.contentType,
      this.length = -1,
      this.uri,
      this.close});
  final Stream<List<int>> bytes;
  final String contentType;
  final int length;
  final Uri? uri;
  final void Function()? close;
}

class MediaFileLease {
  MediaFileLease(this.file, this._release);
  final File file;
  void Function()? _release;

  void release() {
    final release = _release;
    _release = null;
    release?.call();
  }
}

class MediaCache {
  MediaCache(this.store,
      {Future<MediaResponse> Function(Uri)? fetch,
      Future<MediaResponse> Function(Uri, String)? attachmentFetch,
      StreamTransfer? streamTransfer})
      : _streamTransfer = streamTransfer ?? _defaultStreamTransfer,
        _attachmentFetch = attachmentFetch {
    _fetch = fetch ?? ((uri) => _network(uri, _streamTransfer));
  }
  static final _defaultStreamTransfer = StreamTransfer();
  final ReadingStore store;
  final StreamTransfer _streamTransfer;
  final Future<MediaResponse> Function(Uri, String)? _attachmentFetch;
  late final Future<MediaResponse> Function(Uri) _fetch;
  final _pending = <(String, String, bool, bool, int), _MediaJob>{};
  static const _thumbnailLimit = 4;
  var _activeThumbnails = 0;
  final _thumbnailQueue = Queue<void Function()>();
  static int _job = 0;

  Future<File?> _queueThumbnail(Future<File?> Function() download) {
    final result = Completer<File?>();
    _thumbnailQueue.add(() async {
      try {
        result.complete(await download());
      } catch (error, stack) {
        result.completeError(error, stack);
      } finally {
        _activeThumbnails--;
        _startThumbnails();
      }
    });
    _startThumbnails();
    return result.future;
  }

  void _startThumbnails() {
    while (_activeThumbnails < _thumbnailLimit && _thumbnailQueue.isNotEmpty) {
      _activeThumbnails++;
      _thumbnailQueue.removeFirst()();
    }
  }

  static bool isPrivateAttachment(Uri uri) =>
      allowed(uri) &&
      ((const {'attachment.api.weibo.com', 'upload.api.weibo.com'}
                  .contains(uri.host) &&
              const {'/2/mss/msget', '/2/mss/msget_thumbnail'}
                  .contains(uri.path)) ||
          (uri.host == 'api.weibo.com' &&
              RegExp(r'^/amrdata/[A-Za-z0-9_-]+$').hasMatch(uri.path)));
  static bool allowed(Uri uri) =>
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      (!uri.hasPort || uri.port == 443) &&
      [
        'sinaimg.cn',
        'sinajs.cn',
        'weibocdn.com',
        'sina.com.cn',
        'sina.cn',
        'weibo.com',
        'weibo.cn'
      ].any((host) => uri.host == host || uri.host.endsWith('.$host'));
  Future<File?> cached(String uid, String url) => store.cachedMedia(uid, url);
  Future<MediaFileLease?> cachedLease(String uid, String url) async {
    MediaFileLease? lease;
    await store.cachedMedia(uid, url,
        onFound: (file) => lease = store.retainMedia(file));
    return lease;
  }

  Future<MediaFileLease?> obtainLease(String uid, String url,
      {bool video = false,
      bool attachment = false,
      void Function(double)? transferProgress,
      void Function(double?)? fractionProgress,
      bool Function()? isActive}) async {
    MediaFileLease? lease;
    await obtain(uid, url,
        video: video,
        attachment: attachment,
        transferProgress: transferProgress,
        fractionProgress: fractionProgress,
        isActive: isActive,
        onLease: (value) => lease = value);
    return lease;
  }

  Future<File?> obtain(String uid, String url,
      {bool video = false,
      bool attachment = false,
      bool protect = false,
      bool thumbnail = false,
      String? tag,
      void Function(int)? progress,
      void Function(double)? transferProgress,
      void Function(double?)? fractionProgress,
      bool Function()? isActive,
      void Function(MediaFileLease)? onLease}) async {
    final uri = Uri.tryParse(url), generation = store.generation;
    if (uri == null || !allowed(uri))
      throw const FormatException('Unsupported media URL');
    if (!store.isCurrent(uid, generation)) throw const MediaCacheCancelled();
    final key = (uid, url, video, attachment, generation);
    var job = _pending[key];
    final consumer =
        _MediaConsumer(isActive, progress, transferProgress, fractionProgress);
    if (job == null) {
      job = _MediaJob();
      job.consumers.add(consumer);
      _pending[key] = job;
      final current = job;
      Future<File?> download() => _download(
          uid,
          url,
          uri,
          video,
          attachment,
          generation,
          current.report,
          current.reportTransfer,
          current.reportFraction,
          (file) => current.lease = store.retainMedia(file),
          () => current.active && store.isCurrent(uid, generation));
      job.future =
          !video && !attachment ? _queueThumbnail(download) : download();
    } else {
      job.consumers.add(consumer);
    }
    try {
      final file = await job.future;
      if (!store.isCurrent(uid, generation) || !consumer.active) {
        throw const MediaCacheCancelled();
      }
      if (file != null) {
        if (protect) {
          await store.protectMedia(
              uid, file, tag ?? 'manual:$uid:$url', generation,
              isActive: isActive);
        }
        if (!video && !attachment) {
          store.rememberImageFile(uid, url, generation, file);
        }
        if (onLease != null) onLease(store.retainMedia(file));
      }
      return file;
    } finally {
      job.consumers.remove(consumer);
      if (job.consumers.isEmpty) {
        job.lease?.release();
        if (identical(_pending[key], job)) _pending.remove(key);
      }
    }
  }

  Future<File?> _download(
      String uid,
      String url,
      Uri uri,
      bool video,
      bool attachment,
      int generation,
      void Function(int)? progress,
      void Function(double) transferProgress,
      void Function(double?) fractionProgress,
      void Function(File) retain,
      bool Function() active) async {
    void check() {
      if (!active()) throw const MediaCacheCancelled();
    }

    check();
    final existing = await store.cachedMedia(uid, url, onFound: retain);
    if (existing != null) return existing;
    final job = '${DateTime.now().microsecondsSinceEpoch}-${_job++}';
    File? temporary;
    MediaResponse? response;
    Directory? staging;
    try {
      temporary = await store.temporaryMedia(uid, job, generation);
      check();
      final fetchFuture = isPrivateAttachment(uri)
          ? (_attachmentFetch?.call(uri, uid) ??
              Future<MediaResponse>.error(
                  const HttpException('Private attachment login unavailable')))
          : _fetch(uri);
      response =
          await fetchFuture.timeout(const Duration(seconds: 30), onTimeout: () {
        unawaited(
            fetchFuture.then((r) => r.close?.call(), onError: (Object _) {}));
        throw TimeoutException(
            'Media fetch timed out', const Duration(seconds: 30));
      });
      check();
      if (video &&
          !attachment &&
          !isPrivateAttachment(uri) &&
          StreamTransfer.isManifest(uri, response.contentType)) {
        final bytes = <int>[];
        await for (final chunk
            in response.bytes.timeout(const Duration(seconds: 30))) {
          check();
          if (bytes.length + chunk.length > 2 * 1024 * 1024)
            throw const FormatException('Manifest too large');
          bytes.addAll(chunk);
        }
        if (response.length >= 0 && bytes.length != response.length)
          throw const HttpException('Incomplete manifest');
        final source = response.uri ?? uri;
        response.close?.call();
        response = null;
        StreamTransfer.validate(source);
        staging = await Directory.systemTemp.createTemp('weibo-stream-cache-');
        await _streamTransfer.run(source, staging,
            outputFile: temporary,
            manifest: utf8.decode(bytes), reserveBytes: (bytes) async {
          check();
          await store.reserveMedia(uid, job, bytes, generation);
          check();
        }, isActive: active, onProgress: transferProgress);
        check();
        return await store.commitMedia(uid, url, temporary, job, generation,
            video: true, isActive: active, onCommit: retain);
      }
      final mime = response.contentType.split(';').first.trim().toLowerCase();
      final effectiveUri = response.uri ?? uri;
      final lowerPath = effectiveUri.path.toLowerCase();
      var hasVideoQueryHint = false;
      try {
        hasVideoQueryHint = effectiveUri.queryParameters.values.any((v) {
          final lower = v.toLowerCase();
          return lower.endsWith('.mov') || lower.endsWith('.mp4');
        });
      } on FormatException {
        hasVideoQueryHint = false;
      } on ArgumentError {
        hasVideoQueryHint = false;
      }
      final genericMime = mime.isEmpty ||
          mime == 'application/octet-stream' ||
          mime == 'binary/octet-stream';
      final imageOctet = !video &&
          !attachment &&
          genericMime &&
          (RegExp(r'\.(?:jpg|jpeg|png|gif|webp|heic|avif|bmp)$')
                  .hasMatch(lowerPath) ||
              ((effectiveUri.host == 'sinaimg.cn' ||
                      effectiveUri.host.endsWith('.sinaimg.cn')) &&
                  RegExp(r'/[0-9a-f]{16,64}&\d+$', caseSensitive: false)
                      .hasMatch(lowerPath)));
      final videoOctet = video &&
          (genericMime || mime == 'application/mp4') &&
          (lowerPath.endsWith('.mov') ||
              lowerPath.endsWith('.mp4') ||
              hasVideoQueryHint);
      if (attachment
          ? mime.isEmpty ||
              const {
                'text/html',
                'application/xhtml+xml',
                'application/javascript',
                'text/javascript'
              }.contains(mime)
          : !(mime.startsWith(video ? 'video/' : 'image/') ||
              videoOctet ||
              imageOctet)) {
        DiagnosticLog.app.record(
          DiagnosticEvent.http,
          DiagnosticOutcome.invalidResponse,
          stage: DiagnosticStage.response,
          reason: DiagnosticReason.invalidResponse,
          path: sanitizedMediaDiagnosticPath(effectiveUri),
        );
        throw const FormatException('Unsupported media type');
      }
      if (attachment && response.length > 100 * 1024 * 1024)
        throw const FormatException('Attachment too large');
      var reserved = response.length > 0 ? response.length + 64 * 1024 : 0;
      if (reserved > 0)
        await store.reserveMedia(uid, job, reserved, generation);
      final output = temporary.openWrite();
      var received = 0;
      final total = response.length;
      try {
        await for (final chunk
            in response.bytes.timeout(const Duration(seconds: 30))) {
          check();
          received += chunk.length;
          if (attachment && received > 100 * 1024 * 1024)
            throw const FormatException('Attachment too large');
          if (received + 64 * 1024 > reserved) {
            reserved =
                ((received + 256 * 1024 - 1) ~/ (256 * 1024)) * (256 * 1024) +
                    64 * 1024;
            await store.reserveMedia(uid, job, reserved, generation);
          }
          output.add(chunk);
          progress?.call(received);
          fractionProgress(
              total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : null);
        }
        await output.flush();
      } finally {
        await output.close();
      }
      if (received == 0 ||
          (response.length >= 0 && response.length != received))
        throw const HttpException('Incomplete media');
      check();
      return await store.commitMedia(uid, url, temporary, job, generation,
          video: video,
          attachment: attachment,
          isActive: active,
          onCommit: retain);
    } finally {
      try {
        response?.close?.call();
      } finally {
        try {
          await staging?.delete(recursive: true);
        } finally {
          await store.releaseMedia(job, temporary);
        }
      }
    }
  }

  static Future<MediaResponse> _network(
      Uri uri, StreamTransfer transfer) async {
    final response = await transfer.fetch(uri);
    return MediaResponse(
        bytes: response.bytes,
        contentType: response.contentType,
        length: response.length,
        uri: response.uri,
        close: response.close);
  }
}

class _MediaConsumer {
  _MediaConsumer(
      this.isActive, this.progress, this.transferProgress, this.fraction);
  final bool Function()? isActive;
  final void Function(double?)? fraction;
  final void Function(int)? progress;
  final void Function(double)? transferProgress;
  bool get active {
    try {
      return isActive?.call() != false;
    } catch (_) {
      return false;
    }
  }
}

class _MediaJob {
  final consumers = <_MediaConsumer>{};
  late Future<File?> future;
  MediaFileLease? lease;
  bool get active => consumers.any((consumer) => consumer.active);
  void reportTransfer(double value) {
    for (final consumer in consumers.toList()) {
      if (!consumer.active) continue;
      consumer.transferProgress?.call(value);
      consumer.fraction?.call(value.clamp(0.0, 1.0).toDouble());
    }
  }

  void reportFraction(double? value) {
    for (final consumer in consumers.toList()) {
      if (consumer.active) consumer.fraction?.call(value);
    }
  }

  void report(int received) {
    for (final consumer in consumers.toList()) {
      if (consumer.active) consumer.progress?.call(received);
    }
  }
}
