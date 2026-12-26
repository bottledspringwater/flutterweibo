import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'stream_manifest.dart';

final _contentRange = RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$');
final _segmentExtension =
    RegExp(r'\.(ts|m4s|mp4|aac|mp3|ac3|vtt)$', caseSensitive: false);

class StreamDownloadCancelled implements Exception {
  const StreamDownloadCancelled();
}

/// The transport validates every redirect and never forwards account cookies.
class StreamFetchResponse {
  const StreamFetchResponse(
      {required this.bytes,
      this.length = -1,
      this.statusCode = 200,
      this.contentRange,
      this.close});
  final Stream<List<int>> bytes;
  final int length, statusCode;
  final String? contentRange;
  final void Function()? close;
}

Future<void> cancelUnusedStreamBody(Stream<List<int>> bytes) async {
  try {
    await bytes.listen((_) {}, onError: (Object _) {}).cancel();
  } catch (_) {
    // Preserve the original failure when the response cannot be cancelled.
  }
}

class StreamDownloadResult {
  const StreamDownloadResult(
      {required this.directory,
      required this.inputPaths,
      required this.duration,
      required this.expectsAudio,
      required this.expectsVideo});
  final Directory directory;
  final List<String> inputPaths;
  final Duration duration;
  final bool expectsAudio, expectsVideo;
  Future<void> dispose() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}

class StreamDownloader {
  StreamDownloader(
      {required this.fetch,
      required this.validateUri,
      int maxBytes = defaultMaxBytes})
      : maxBytes = maxBytes.clamp(0, defaultMaxBytes);
  final Future<StreamFetchResponse> Function(Uri, StreamByteRange?) fetch;
  final void Function(Uri) validateUri;
  static const defaultMaxBytes = 256 * 1024 * 1024;
  final int maxBytes;

  Future<StreamDownloadResult> download(
      StreamDownloadPlan plan, Directory parent,
      {Future<void> Function(int stagedBytes)? reserveBytes,
      bool Function()? isActive,
      void Function(int bytes, int? total)? onProgress}) async {
    void check() {
      if (isActive?.call() == false) throw const StreamDownloadCancelled();
    }

    check();
    if (plan.tracks.isEmpty ||
        plan.tracks.length > 2 ||
        plan.tracks.any((t) => t.segments.isEmpty)) {
      throw const FormatException('Missing stream tracks');
    }
    await parent.create(recursive: true);
    final directory = await parent.createTemp('stream-');
    var received = 0;
    var reserved = 0;
    var resourceNumber = 0;
    final resources = <String, String>{};
    final paths = <String>[];
    Future<void> reserve(int bytes) async {
      check();
      if (bytes > maxBytes)
        throw const FormatException('Stream exceeds storage limit');
      if (bytes > reserved) {
        await reserveBytes?.call(bytes);
        reserved = bytes;
      }
      check();
    }

    Future<String> resource(StreamResource resource,
        {bool key = false,
        bool init = false,
        String? target,
        bool append = false,
        bool reportsTotal = false,
        int minimumLength = 0}) async {
      check();
      final uri = resource.uri;
      if (uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment ||
          (uri.hasPort && uri.port != 443))
        throw const FormatException('Unsafe stream resource');
      validateUri(uri);
      final range = resource.range;
      final identity =
          '${uri.toString()}|${range?.start}|${range?.length}|$key';
      final existing = target == null ? resources[identity] : null;
      if (existing != null) return existing;
      final extension = key
          ? 'key'
          : init
              ? 'mp4'
              : _extension(uri.path);
      final name = target ?? 'part_${resourceNumber++}.$extension';
      final file = File('${directory.path}/$name');
      StreamFetchResponse? response;
      IOSink? sink;
      var readingBody = false;
      try {
        response = await fetch(uri, range).timeout(const Duration(seconds: 30));
        check();
        if (range != null) {
          final match = _contentRange
              .firstMatch(response.contentRange ?? '');
          if (response.statusCode != 206 ||
              match == null ||
              int.parse(match[1]!) != range.start ||
              int.parse(match[2]!) != range.end ||
              (match[3] != '*' && int.parse(match[3]!) <= range.end)) {
            throw const FormatException(
                'Server did not honor stream byte range');
          }
        } else if (response.statusCode != 200) {
          throw const FormatException('Missing stream resource');
        }
        final expected =
            range?.length ?? (response.length >= 0 ? response.length : null);
        if (range != null &&
            response.length >= 0 &&
            response.length != range.length) {
          throw const FormatException('Incorrect stream range length');
        }
        if (key && expected != null && expected != 16)
          throw const FormatException('Invalid AES-128 key');
        if (expected != null) {
          if (expected > maxBytes - received) {
            throw const FormatException('Stream exceeds storage limit');
          }
          await reserve(received + expected);
        }
        sink = file.openWrite(mode: append ? FileMode.append : FileMode.write);
        var size = 0;
        readingBody = true;
        await for (final chunk
            in response.bytes.timeout(const Duration(seconds: 30))) {
          check();
          if (chunk.isEmpty) continue;
          size += chunk.length;
          if ((expected != null && size > expected) || (key && size > 16)) {
            throw const FormatException(
                'Stream resource exceeds declared size');
          }
          await reserve(received + chunk.length);
          sink.add(chunk);
          // Await disk acceptance so synchronous body producers cannot accumulate
          // an unbounded queue of pending writes.
          await sink.flush();
          received += chunk.length;
          onProgress?.call(received, reportsTotal ? expected : null);
        }
        check();
        if (size == 0 ||
            size < minimumLength ||
            (expected != null && size != expected) ||
            (key && size != 16)) {
          throw const FormatException('Incomplete stream resource');
        }
        await sink.close();
        sink = null;
        if (target == null) resources[identity] = name;
        return name;
      } finally {
        try {
          if (response?.close case final close?) {
            close();
          } else if (response != null && !readingBody) {
            await cancelUnusedStreamBody(response.bytes);
          }
        } finally {
          await sink?.close();
        }
      }
    }

    try {
      for (var index = 0; index < plan.tracks.length; index++) {
        check();
        final track = plan.tracks[index];
        final segment = track.segments.singleOrNull;
        if (segment is StreamSegmentBase) {
          final name = 'track_$index.mp4';
          final initialization = segment.initialization;
          final externalInit =
              initialization != null && initialization.uri != segment.uri;
          if (externalInit) await resource(initialization, target: name);
          final indexEnd = segment.indexRange?.end ?? -1;
          final initEnd = externalInit ? -1 : initialization?.range?.end ?? -1;
          await resource(segment,
              target: name,
              append: externalInit,
              reportsTotal: !externalInit && plan.tracks.length == 1,
              minimumLength: (indexEnd > initEnd ? indexEnd : initEnd) + 1);
          paths.add(File('${directory.path}/$name').absolute.path);
          continue;
        }
        final playlist = StringBuffer(
            '#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-PLAYLIST-TYPE:VOD\n');
        final longest = track.segments
            .map((s) => s.duration.inMicroseconds)
            .reduce((a, b) => a > b ? a : b);
        playlist.writeln('#EXT-X-TARGETDURATION:${(longest / 1000000).ceil()}');
        playlist.writeln('#EXT-X-MEDIA-SEQUENCE:${track.mediaSequence}');
        String? previousMap, previousKey, previousMapKey;
        Future<String?> encryptionTag(StreamEncryptionKey? encryption) async {
          if (encryption == null) return null;
          final local =
              await resource(StreamResource(encryption.uri), key: true);
          return '#EXT-X-KEY:METHOD=AES-128,URI="$local"${encryption.iv == null ? '' : ',IV=${encryption.iv}'}';
        }

        void emitKey(String? tag) {
          if (tag != previousKey) {
            playlist.writeln(tag ?? '#EXT-X-KEY:METHOD=NONE');
            previousKey = tag;
          }
        }

        for (final segment in track.segments) {
          check();
          if (segment.discontinuity) playlist.writeln('#EXT-X-DISCONTINUITY');
          final initialization = segment.initialization;
          if (initialization != null) {
            final local = await resource(initialization, init: true);
            final mapKey = await encryptionTag(segment.initializationKey);
            if (local != previousMap || mapKey != previousMapKey) {
              emitKey(mapKey);
              playlist.writeln('#EXT-X-MAP:URI="$local"');
            }
            previousMap = local;
            previousMapKey = mapKey;
          } else if (previousMap != null) {
            throw const FormatException('Initialization disappears mid-stream');
          }
          emitKey(await encryptionTag(segment.key));
          final local = await resource(segment);
          playlist.writeln(
              '#EXTINF:${(segment.duration.inMicroseconds / 1000000).toStringAsFixed(6)},');
          playlist.writeln(local);
        }
        playlist.writeln('#EXT-X-ENDLIST');
        final bytes = utf8.encode(playlist.toString());
        await reserve(received + bytes.length);
        final file = File('${directory.path}/track_$index.m3u8');
        await file.writeAsBytes(bytes, flush: true);
        received += bytes.length;
        onProgress?.call(received, null);
        paths.add(file.absolute.path);
      }
      check();
      return StreamDownloadResult(
          directory: directory,
          inputPaths: List.unmodifiable(paths),
          duration: plan.duration,
          expectsAudio: plan.expectsAudio,
          expectsVideo: plan.expectsVideo);
    } catch (_) {
      if (await directory.exists()) await directory.delete(recursive: true);
      rethrow;
    }
  }

  String _extension(String path) {
    final match =
        _segmentExtension
            .firstMatch(path);
    return match?[1]?.toLowerCase() ?? 'bin';
  }
}
