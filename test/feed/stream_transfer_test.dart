import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/stream_transfer.dart';
import 'package:flutterweibo/reading/media_cache.dart';

void main() {
  late Directory directory;
  setUp(() async =>
      directory = await Directory.systemTemp.createTemp('stream-transfer-'));
  tearDown(() async => directory.delete(recursive: true));
  final mpd = Uri.parse('https://f.video.weibocdn.com/v/main.mpd');
  const segmentBase = '''
<MPD mediaPresentationDuration="PT2S"><BaseURL>dash/</BaseURL>
<Period><BaseURL>vod/</BaseURL><SegmentBase indexRange="2-3"/>
<AdaptationSet mimeType="video/mp4" codecs="avc1.64001e">
<BaseURL>video/</BaseURL><SegmentBase><Initialization range="0-1"/></SegmentBase>
<Representation><BaseURL>media.mp4</BaseURL></Representation>
</AdaptationSet></Period></MPD>
''';

  for (final audio in ['', 'base', 'list']) {
    test('SegmentBase stages complete MP4 and muxes with audio layout $audio',
        () async {
      final audioAdaptation = switch (audio) {
        'base' => '<AdaptationSet mimeType="audio/mp4" codecs="mp4a.40.2">'
            '<Representation><BaseURL>audio.m4a</BaseURL>'
            '<SegmentBase><Initialization sourceURL="init.mp4" range="1-2"/>'
            '</SegmentBase></Representation></AdaptationSet>',
        'list' => '<AdaptationSet mimeType="audio/mp4"><Representation>'
            '<SegmentList duration="2"><SegmentURL media="audio.m4s"/>'
            '</SegmentList></Representation></AdaptationSet>',
        _ => '',
      };
      final requests = <String>[];
      final progress = <double>[];
      final transfer = StreamTransfer(fetch: (uri, range) async {
        requests.add(uri.path);
        if (uri.path.endsWith('init.mp4')) {
          expect(range!.start, 1);
          expect(range.end, 2);
          return StreamTransferResponse(
              bytes: Stream.value([7, 8]),
              length: 2,
              contentType: 'video/mp4',
              statusCode: 206,
              contentRange: 'bytes 1-2/5');
        }
        expect(range, isNull);
        return StreamTransferResponse(
            bytes: Stream.fromIterable([
              [1, 2],
              [3, 4],
              [5, 6]
            ]),
            length: 6,
            contentType: 'video/mp4');
      }, mux: (inputs, output, duration,
          {isActive,
          onProgress,
          required expectAudio,
          required expectVideo,
          maxOutputBytes}) async {
        expect(duration, const Duration(seconds: 2));
        expect(expectVideo, true);
        expect(expectAudio, audio.isNotEmpty);
        expect(inputs.length, audio.isEmpty ? 1 : 2);
        expect(inputs.first, endsWith('.mp4'));
        expect(await File(inputs.first).readAsBytes(), [1, 2, 3, 4, 5, 6]);
        if (audio == 'base') {
          expect(inputs.last, endsWith('.mp4'));
          expect(
              await File(inputs.last).readAsBytes(), [7, 8, 1, 2, 3, 4, 5, 6]);
        }
        if (audio == 'list') expect(inputs.last, endsWith('.m3u8'));
        await output.writeAsBytes([9]);
      });
      final output = await transfer.run(mpd, directory,
          manifest: segmentBase.replaceFirst(
              '</Period>', '$audioAdaptation</Period>'),
          onProgress: progress.add);
      expect(requests, [
        '/v/dash/vod/video/media.mp4',
        if (audio == 'base') ...[
          '/v/dash/vod/init.mp4',
          '/v/dash/vod/audio.m4a'
        ],
        if (audio == 'list') '/v/dash/vod/audio.m4s',
      ]);
      expect(progress.where((p) => p > 0 && p < .8).length, greaterThan(1));
      expect(progress, orderedEquals([...progress]..sort()));
      expect(progress.last, 1);
      expect(await directory.list().map((entry) => entry.path).toList(),
          [output.path]);
    });
  }

  for (final (label, manifest) in [
    ('dynamic', segmentBase.replaceFirst('<MPD ', '<MPD type="dynamic" ')),
    (
      'DRM',
      segmentBase.replaceFirst(
          '<Representation>', '<Representation><ContentProtection/>')
    ),
    ('multi-period', segmentBase.replaceFirst('</MPD>', '<Period/></MPD>')),
    ('bad index', segmentBase.replaceFirst('2-3', '3-2')),
    ('bad initialization range', segmentBase.replaceFirst('0-1', '0x0-1')),
    (
      'range overflow',
      segmentBase.replaceFirst('2-3', '0-9223372036854775807')
    ),
    (
      'unsupported container',
      segmentBase.replaceFirst('video/mp4', 'video/webm')
    ),
    ('unsupported codec', segmentBase.replaceFirst('avc1.64001e', 'vp8')),
  ]) {
    test('SegmentBase rejects $label before fetching media', () async {
      final transfer =
          StreamTransfer(fetch: (_, __) async => fail('Unexpected fetch'));
      await expectLater(transfer.run(mpd, directory, manifest: manifest),
          throwsFormatException);
      expect(await directory.list().toList(), isEmpty);
    });
  }

  test('SegmentBase stops at the 256 MiB Content-Length limit before reading',
      () async {
    var closed = false;
    Stream<List<int>> body() async* {
      fail('Oversized response must not be read');
    }

    final transfer = StreamTransfer(
        fetch: (_, __) async => StreamTransferResponse(
            bytes: body(),
            contentType: 'video/mp4',
            length: 256 * 1024 * 1024 + 1,
            close: () => closed = true));
    await expectLater(transfer.run(mpd, directory, manifest: segmentBase),
        throwsFormatException);
    expect(closed, true);
    expect(await directory.list().toList(), isEmpty);
  });

  for (final cancel in [true, false]) {
    test(
        'SegmentBase cleans partial data on ${cancel ? 'cancellation' : 'actual byte overflow'}',
        () async {
      var active = true;
      var closed = false;
      final progress = <double>[];
      final transfer = StreamTransfer(
          maxBytes: 3,
          fetch: (_, __) async => StreamTransferResponse(
              bytes: Stream.fromIterable([
                [1, 2],
                [3, 4]
              ]),
              contentType: 'video/mp4',
              close: () => closed = true));
      await expectLater(
          transfer.run(mpd, directory,
              manifest: segmentBase,
              isActive: () => active,
              onProgress: (value) {
                progress.add(value);
                if (cancel) active = false;
              }),
          cancel ? throwsA(isA<MediaCacheCancelled>()) : throwsFormatException);
      expect(progress.single, greaterThan(0));
      expect(closed, true);
      expect(await directory.list().toList(), isEmpty);
    });
  }

  test('SegmentBase fails when the index extends past the complete response',
      () async {
    final transfer = StreamTransfer(
        fetch: (_, __) async => StreamTransferResponse(
            bytes: Stream.value([1, 2, 3]),
            contentType: 'video/mp4',
            length: 3),
        mux: (_, __, ___,
                {isActive,
                onProgress,
                required expectAudio,
                required expectVideo,
                maxOutputBytes}) async =>
            fail('An incomplete track must not reach mux'));
    await expectLater(transfer.run(mpd, directory, manifest: segmentBase),
        throwsFormatException);
    expect(await directory.list().toList(), isEmpty);
  });

  test('manifest detection supports both signed suffixes and MIME types', () {
    expect(
        StreamTransfer.isManifest(
            Uri.parse('https://f.video.weibocdn.com/v.M3U8?sign=x'), ''),
        true);
    expect(
        StreamTransfer.isManifest(Uri.parse('https://f.video.weibocdn.com/v'),
            'application/dash+xml; charset=utf-8'),
        true);
    expect(
        StreamTransfer.isManifest(
            Uri.parse('https://f.video.weibocdn.com/v.mp4'), 'video/mp4'),
        false);
  });
  test(
      'complete segments are staged before mux and cleanup preserves only output',
      () async {
    final reservations = <int>[];
    var muxed = false;
    final transfer = StreamTransfer(
        fetch: (uri, range) async => StreamTransferResponse(
              bytes: Stream.value(uri.path.endsWith('.m3u8')
                  ? utf8.encode('#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST\n')
                  : [1, 2, 3]),
              contentType: uri.path.endsWith('.m3u8')
                  ? 'application/vnd.apple.mpegurl'
                  : 'video/mp2t',
            ),
        mux: (inputs, output, duration,
            {isActive,
            onProgress,
            required expectAudio,
            required expectVideo,
            maxOutputBytes}) async {
          expect(await File(inputs.single).exists(), true);
          expect(duration, const Duration(seconds: 2));
          expect(reservations.last, greaterThan(3));
          await output.writeAsBytes([0, 0, 0, 24, 102, 116, 121, 112]);
          muxed = true;
        });
    final output = await transfer.run(
        Uri.parse('https://f.video.weibocdn.com/v.m3u8'), directory,
        reserveBytes: (n) async => reservations.add(n));
    expect(muxed, true);
    expect(await output.exists(), true);
    expect((await directory.list().toList()).map((entry) => entry.path),
        [output.path]);
  });
  test('failed complete-output validation removes output and staging',
      () async {
    final transfer = StreamTransfer(
        fetch: (uri, _) async => StreamTransferResponse(
            bytes: Stream.value(uri.path.endsWith('.m3u8')
                ? utf8.encode('#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST\n')
                : [1]),
            contentType: 'application/octet-stream'),
        mux: (inputs, output, duration,
            {isActive,
            onProgress,
            required expectAudio,
            required expectVideo,
            maxOutputBytes}) async {
          await output.writeAsBytes([]);
        });
    await expectLater(
        transfer.run(
            Uri.parse('https://f.video.weibocdn.com/v.m3u8'), directory),
        throwsFormatException);
    expect(await directory.list().toList(), isEmpty);
  });
  test('an existing output file survives a rejected transfer', () async {
    final existing =
        await File('${directory.path}/existing.mp4').writeAsBytes([7, 8, 9]);
    final transfer = StreamTransfer(
        fetch: (uri, _) async => StreamTransferResponse(
            bytes: Stream.value(uri.path.endsWith('.m3u8')
                ? utf8.encode('#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST\n')
                : [1]),
            contentType: 'application/octet-stream'));
    await expectLater(
        transfer.run(
            Uri.parse('https://f.video.weibocdn.com/v.m3u8'), directory,
            outputFile: existing),
        throwsA(isA<FileSystemException>()));
    expect(await existing.readAsBytes(), [7, 8, 9]);
    expect((await directory.list().toList()).map((entry) => entry.path),
        [existing.path]);
  });
  test('untrusted manifests are rejected before any request', () async {
    final transfer = StreamTransfer(
        fetch: (_, __) async => throw StateError('must not fetch'));
    await expectLater(
        transfer.run(Uri.parse('https://evil.test/v.m3u8'), directory),
        throwsFormatException);
    expect(await directory.list().toList(), isEmpty);
  });
  test('cancellation before mux removes staged media and cannot publish output',
      () async {
    var active = true;
    final transfer = StreamTransfer(fetch: (uri, _) async {
      if (uri.path.endsWith('.ts')) active = false;
      return StreamTransferResponse(
          bytes: Stream.value(uri.path.endsWith('.m3u8')
              ? utf8.encode('#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST\n')
              : [1]),
          contentType: 'application/octet-stream');
    });
    await expectLater(
        transfer.run(
            Uri.parse('https://f.video.weibocdn.com/v.m3u8'), directory,
            isActive: () => active),
        throwsA(isA<MediaCacheCancelled>()));
    expect(await directory.list().toList(), isEmpty);
  });
}
