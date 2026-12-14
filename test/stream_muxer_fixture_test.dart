import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/stream_muxer.dart';
import 'package:flutterweibo/feed/stream_transfer.dart';

import 'fixtures/stream_media_fixture.dart';

void main() {
  final ffmpeg = Platform.environment['STREAM_TEST_FFMPEG'];
  final ffprobe = Platform.environment['STREAM_TEST_FFPROBE'];
  final enabled = ffmpeg != null && ffprobe != null;
  late Directory directory;
  late HostNativeRunner runner;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('real-stream-mux-');
    runner = HostNativeRunner(ffmpeg ?? '', ffprobe ?? '');
  });
  tearDown(() async => directory.delete(recursive: true));

  for (final kind in ['ts', 'split', 'silent', 'unknown-audio', 'aes']) {
    test('actual local remux preserves complete $kind fixture', () async {
      final fixture = await writeStreamMediaFixture(directory);
      final output = File('${directory.path}/$kind.mp4');
      final inputs = switch (kind) {
        'split' => [fixture.videoPlaylist, fixture.audioPlaylist],
        'silent' => [fixture.silentPlaylist],
        'aes' => [fixture.aesPlaylist],
        _ => [fixture.tsPlaylist],
      };
      await StreamMuxer(runner: runner).mux(
          inputs, output, const Duration(seconds: 1),
          expectVideo: true,
          expectAudio: !['silent', 'unknown-audio'].contains(kind),
          maxOutputBytes: 1024 * 1024);
      final probe = await Process.run(ffprobe!, [
        '-v',
        'error',
        '-print_format',
        'json',
        '-show_format',
        '-show_streams',
        output.path
      ]);
      expect(probe.exitCode, 0, reason: '${probe.stderr}');
      final info = jsonDecode(probe.stdout as String) as Map;
      final streams = (info['streams'] as List).cast<Map>();
      expect(
          streams.where((s) => s['codec_type'] == 'video').single['codec_name'],
          'h264');
      expect(streams.where((s) => s['codec_type'] == 'audio').length,
          kind == 'silent' ? 0 : 1);
      if (kind != 'silent') {
        expect(
            streams
                .where((s) => s['codec_type'] == 'audio')
                .single['codec_name'],
            'aac');
      }
      expect(double.parse((info['format'] as Map)['duration'] as String),
          closeTo(1, 0.1));
      expect(await output.length(), inInclusiveRange(32, 1024 * 1024));
    },
        skip: !enabled
            ? 'Set STREAM_TEST_FFMPEG and STREAM_TEST_FFPROBE for host binary validation.'
            : false);
  }
  test('actual DASH clips an overlong final B-frame fragment to presentation',
      () async {
    final fixture = await writeStreamMediaFixture(directory);
    final staging = await Directory('${directory.path}/staging').create();
    final transfer = StreamTransfer(
        fetch: (uri, range) async {
          final data = await File('${directory.path}/${uri.pathSegments.last}')
              .readAsBytes();
          return StreamTransferResponse(
              bytes: Stream.value(data),
              length: data.length,
              contentType: 'video/mp4');
        },
        mux: StreamMuxer(runner: runner).mux);
    final output = await transfer.run(
        Uri.parse('https://f.video.weibocdn.com/boundary.mpd'), staging,
        manifest: await File(fixture.boundaryManifest).readAsString());
    final result = await Process.run(ffprobe!, [
      '-v',
      'error',
      '-print_format',
      'json',
      '-show_format',
      '-show_streams',
      output.path
    ]);
    expect(result.exitCode, 0);
    final info = jsonDecode(result.stdout as String) as Map;
    final video = (info['streams'] as List).single as Map;
    expect(video['codec_name'], 'h264');
    expect(video['has_b_frames'], 2);
    // Decode-order stream copy retains at most the bounded reordered tail;
    // the original two fragments contain four seconds and must be clipped.
    expect(double.parse((info['format'] as Map)['duration'] as String),
        inInclusiveRange(3.0, 3.3));
  }, skip: !enabled ? 'Host binary validation opt-in.' : false);
  test('actual native demux refuses network references inside a local playlist',
      () async {
    final playlist = await File('${directory.path}/remote.m3u8')
        .writeAsString('#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXTINF:1,\n'
            'http://127.0.0.1:9/forbidden.ts\n#EXT-X-ENDLIST\n');
    final output = File('${directory.path}/forbidden.mp4');
    await expectLater(
        StreamMuxer(runner: runner).mux(
            [playlist.path], output, const Duration(seconds: 1),
            expectVideo: true, expectAudio: true),
        throwsA(isA<StreamMuxException>()));
    expect(await output.exists(), isFalse);
  }, skip: !enabled ? 'Host binary validation opt-in.' : false);
}

class HostNativeRunner implements StreamNativeRunner {
  HostNativeRunner(this.ffmpeg, this.ffprobe);
  final String ffmpeg;
  final String ffprobe;
  final _processes = <int, Process>{};
  int _id = 0;
  @override
  Future<StreamNativeSession> start(List<String> arguments,
      {required bool probe, void Function(int)? onTime}) async {
    final process = await Process.start(probe ? ffprobe : ffmpeg, arguments);
    final id = ++_id;
    _processes[id] = process;
    final output = process.stdout.transform(utf8.decoder).join();
    final errors = process.stderr.transform(utf8.decoder).join();
    final completed = () async {
      final code = await process.exitCode;
      final stdout = await output;
      final stderr = await errors;
      _processes.remove(id);
      if (code != 0) throw StreamMuxException('host_native_$code: $stderr');
      return StreamNativeResult(code, stdout);
    }();
    return StreamNativeSession(id, completed);
  }

  @override
  Future<void> cancel(int id) async {
    _processes[id]?.kill();
  }
}
