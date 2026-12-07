import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/stream_manifest.dart';
import 'package:flutterweibo/feed/stream_downloader.dart';

void main() {
  late Directory parent;
  final uri = Uri.parse('https://f.video.weibocdn.com/v/all.mp4');
  setUp(() async {
    parent = await Directory.systemTemp.createTemp('stream-download-test-');
  });
  tearDown(() async {
    await parent.delete(recursive: true);
  });
  StreamDownloadPlan plan(List<StreamSegment> segments) => StreamDownloadPlan(
          tracks: [
            StreamTrackPlan(
                kind: StreamTrackKind.muxed,
                segments: segments,
                mediaSequence: 9)
          ],
          duration: const Duration(seconds: 2),
          expectsAudio: false,
          expectsVideo: true);
  test('known content lengths keep the full quota reserved while streaming',
      () async {
    final reservations = <int>[];
    final downloader = StreamDownloader(
        validateUri: (_) {},
        fetch: (_, __) async => StreamFetchResponse(
            bytes: Stream.fromIterable([
              [1],
              [2],
              [3]
            ]),
            length: 3));
    final result = await downloader.download(
        plan([StreamSegment(uri, duration: const Duration(seconds: 2))]),
        parent, reserveBytes: (n) async {
      reservations.add(n);
    });
    expect(reservations.first, 3);
    expect(reservations.every((n) => n >= 3), isTrue);
    await result.dispose();
  });
  test('unencrypted initialization is emitted before its encrypted media key',
      () async {
    final downloader = StreamDownloader(
        validateUri: (_) {},
        fetch: (u, _) async => StreamFetchResponse(
            bytes: Stream.value(
                List.filled(u.path.endsWith('/key') ? 16 : 3, 1))));
    final result = await downloader.download(
        plan([
          StreamSegment(uri,
              duration: const Duration(seconds: 2),
              initialization: StreamResource(uri.resolve('init.mp4')),
              key: StreamEncryptionKey(uri.resolve('key')))
        ]),
        parent);
    final playlist = await File(result.inputPaths.single).readAsString();
    expect(playlist.indexOf('#EXT-X-MAP:'),
        lessThan(playlist.indexOf('#EXT-X-KEY:METHOD=AES-128')));
    await result.dispose();
  });
  test(
      'range fragments become local-only playlist and reservation precedes bytes',
      () async {
    final reservations = <int>[];
    final progress = <int>[];
    final downloader = StreamDownloader(
        validateUri: (_) {},
        fetch: (uri, range) async {
          if (uri.path.endsWith('/key'))
            return StreamFetchResponse(
                bytes: Stream.value(List.filled(16, 1)), length: 16);
          return StreamFetchResponse(
              bytes: Stream.value([1, 2, 3]),
              length: 3,
              statusCode: 206,
              contentRange: 'bytes ${range!.start}-${range.end}/100');
        });
    final result = await downloader.download(
        plan([
          StreamSegment(uri,
              duration: const Duration(seconds: 2),
              range: const StreamByteRange(20, 3),
              initialization:
                  StreamResource(uri, range: const StreamByteRange(0, 3)),
              key: StreamEncryptionKey(uri.resolve('key'),
                  iv: '0x00000000000000000000000000000009'))
        ]),
        parent,
        reserveBytes: (n) async {
          reservations.add(n);
        },
        onProgress: (n, _) => progress.add(n));
    final playlist = await File(result.inputPaths.single).readAsString();
    expect(playlist, contains('#EXT-X-MEDIA-SEQUENCE:9'));
    expect(playlist, contains('#EXT-X-MAP:URI="'));
    expect(playlist, contains('#EXT-X-KEY:METHOD=AES-128,URI="'));
    expect(playlist, contains('#EXT-X-ENDLIST'));
    expect(playlist, isNot(contains('https:')));
    expect(playlist, isNot(contains('BYTERANGE')));
    expect(progress.last, greaterThanOrEqualTo(22));
    expect(reservations.last, greaterThanOrEqualTo(progress.last));
    final localFiles = await result.directory
        .list()
        .where((f) => !f.path.endsWith('.m3u8'))
        .toList();
    expect(localFiles.length, 3);
    expect(await File(localFiles.first.path).length(), greaterThan(0));
    await result.dispose();
    expect(await parent.list().toList(), isEmpty);
  });
  test(
      'missing/truncated segment fails and removes the entire staging directory',
      () async {
    final downloader = StreamDownloader(
        validateUri: (_) {},
        fetch: (_, __) async =>
            StreamFetchResponse(bytes: Stream.value([1]), length: 2));
    await expectLater(
        downloader.download(
            plan([StreamSegment(uri, duration: const Duration(seconds: 2))]),
            parent),
        throwsFormatException);
    expect(await parent.list().toList(), isEmpty);
  });
  test('ignored or mismatched byte ranges are rejected', () async {
    for (final response in [
      StreamFetchResponse(bytes: Stream.value([1, 2]), length: 2),
      StreamFetchResponse(
          bytes: Stream.value([1, 2]),
          length: 2,
          statusCode: 206,
          contentRange: 'bytes 0-1/10'),
    ]) {
      final downloader = StreamDownloader(
          validateUri: (_) {}, fetch: (_, __) async => response);
      await expectLater(
          downloader.download(
              plan([
                StreamSegment(uri,
                    range: const StreamByteRange(2, 2),
                    duration: const Duration(seconds: 2))
              ]),
              parent),
          throwsFormatException);
      expect(await parent.list().toList(), isEmpty);
    }
  });
  test(
      'wrong AES key size, byte cap and quota failure never publish staging files',
      () async {
    final keyed = plan([
      StreamSegment(uri,
          duration: const Duration(seconds: 2),
          key: StreamEncryptionKey(uri.resolve('key')))
    ]);
    final invalidKey = StreamDownloader(
        validateUri: (_) {},
        fetch: (_, __) async =>
            StreamFetchResponse(bytes: Stream.value([1, 2]), length: 2));
    await expectLater(
        invalidKey.download(keyed, parent), throwsFormatException);
    final capped = StreamDownloader(
        maxBytes: 2,
        validateUri: (_) {},
        fetch: (_, __) async =>
            StreamFetchResponse(bytes: Stream.value([1, 2, 3])));
    await expectLater(
        capped.download(
            plan([StreamSegment(uri, duration: const Duration(seconds: 2))]),
            parent),
        throwsFormatException);
    final quota = StreamDownloader(
        validateUri: (_) {},
        fetch: (_, __) async =>
            StreamFetchResponse(bytes: Stream.value([1, 2, 3])));
    await expectLater(
        quota.download(
            plan([StreamSegment(uri, duration: const Duration(seconds: 2))]),
            parent,
            reserveBytes: (_) async => throw StateError('Quota')),
        throwsStateError);
    expect(await parent.list().toList(), isEmpty);
  });
  test('cancellation during a body closes response and removes partial bytes',
      () async {
    var active = true, closed = false;
    Stream<List<int>> body() async* {
      yield [1, 2];
      active = false;
      yield [3, 4];
    }

    final downloader = StreamDownloader(
        validateUri: (_) {},
        fetch: (_, __) async => StreamFetchResponse(
            bytes: body(),
            close: () {
              closed = true;
            }));
    await expectLater(
        downloader.download(
            plan([StreamSegment(uri, duration: const Duration(seconds: 2))]),
            parent,
            isActive: () => active),
        throwsA(isA<StreamDownloadCancelled>()));
    expect(closed, isTrue);
    expect(await parent.list().toList(), isEmpty);
  });
}
