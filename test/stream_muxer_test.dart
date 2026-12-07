import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/stream_muxer.dart';

void main() {
  late Directory directory;
  late File input;
  late File output;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('stream-mux-test-');
    input = await File('${directory.path}/video playlist.m3u8')
        .writeAsString('#EXTM3U\n#EXT-X-ENDLIST\n');
    output = File('${directory.path}/result file.mp4');
  });
  tearDown(() async => directory.delete(recursive: true));

  Future<void> mux(StreamMuxer muxer,
          {List<String>? inputs,
          bool Function()? isActive,
          void Function(double)? onProgress}) =>
      muxer.mux(inputs ?? [input.path], output, const Duration(seconds: 4),
          expectVideo: true,
          expectAudio: true,
          isActive: isActive,
          onProgress: onProgress);

  test('rejects network inputs before invoking native code', () async {
    final runner = FakeRunner(output);
    await expectLater(
        mux(StreamMuxer(runner: runner),
            inputs: ['https://evil.invalid/video.m3u8']),
        throwsA(isA<StreamMuxException>()));
    expect(runner.arguments, isEmpty);
  });
  test('rejects absent inputs without leaving an output', () async {
    await expectLater(
        mux(StreamMuxer(runner: FakeRunner(output)),
            inputs: ['${directory.path}/missing.m3u8']),
        throwsA(isA<StreamMuxException>()));
    expect(await output.exists(), isFalse);
  });
  test(
      'maps split video and audio with local protocols and argument boundaries',
      () async {
    final audio =
        await File('${directory.path}/audio.m3u8').writeAsString('#EXTM3U');
    final runner = FakeRunner(output);
    final progress = <double>[];
    await mux(StreamMuxer(runner: runner),
        inputs: [input.path, audio.path], onProgress: progress.add);
    final args = runner.arguments.first;
    expect(args.where((a) => a == 'file,crypto'), hasLength(2));
    expect(
        args,
        containsAllInOrder([
          '-i',
          input.path,
          '-i',
          audio.path,
          '-map',
          '0:v:0',
          '-map',
          '1:a:0',
          '-c',
          'copy'
        ]));
    expect(args.last, output.path);
    expect(args, isNot(contains('https')));
    expect(progress.last, 1);
  });
  test('preserves optional audio when muxed HLS audio metadata is unknown',
      () async {
    final runner = FakeRunner(output);
    await StreamMuxer(runner: runner).mux(
        [input.path], output, const Duration(seconds: 4),
        expectVideo: true, expectAudio: false);
    expect(runner.arguments.first, containsAllInOrder(['-map', '0:a:0?']));
  });
  test('passes presentation duration as an output stream-copy cutoff',
      () async {
    final runner = FakeRunner(output);
    await mux(StreamMuxer(runner: runner));
    final args = runner.arguments.first;
    expect(args,
        containsAllInOrder(['-i', input.path, '-c', 'copy', '-t', '4.000000']));
  });
  test('accepts only bounded positive B-frame presentation tail', () async {
    final runner = FakeRunner(output)
      ..probeOutput = jsonEncode({
        'streams': [
          {
            'codec_type': 'video',
            'codec_name': 'h264',
            'duration': '3.2',
            'has_b_frames': 2,
            'avg_frame_rate': '10/1'
          }
        ],
        'format': {'duration': '3.2', 'format_name': 'mp4'},
      });
    await StreamMuxer(runner: runner).mux(
        [input.path], output, const Duration(seconds: 3),
        expectVideo: true, expectAudio: false);
    expect(await output.exists(), isTrue);
  });
  for (final duration in ['2.8', '3.6']) {
    test(
        'does not use B-frame allowance for missing or excessive media: $duration',
        () async {
      final runner = FakeRunner(output)
        ..probeOutput = jsonEncode({
          'streams': [
            {
              'codec_type': 'video',
              'codec_name': 'h264',
              'duration': duration,
              'has_b_frames': 2,
              'avg_frame_rate': '10/1'
            }
          ],
          'format': {'duration': duration, 'format_name': 'mp4'},
        });
      await expectLater(
          StreamMuxer(runner: runner).mux(
              [input.path], output, const Duration(seconds: 3),
              expectVideo: true, expectAudio: false),
          throwsA(isA<StreamMuxException>()));
      expect(await output.exists(), isFalse);
    });
  }
  test('supports genuinely silent video without requiring an audio track',
      () async {
    final runner = FakeRunner(output)
      ..probeOutput = jsonEncode({
        'streams': [
          {'codec_type': 'video', 'codec_name': 'h264', 'duration': '4'}
        ],
        'format': {'duration': '4', 'format_name': 'mov,mp4,m4a,3gp,3g2,mj2'},
      });
    await StreamMuxer(runner: runner).mux(
        [input.path], output, const Duration(seconds: 4),
        expectVideo: true, expectAudio: false);
    expect(await output.exists(), isTrue);
  });
  test('keeps pre-existing output intact', () async {
    await output.writeAsString('existing');
    await expectLater(mux(StreamMuxer(runner: FakeRunner(output))),
        throwsA(isA<StreamMuxException>()));
    expect(await output.readAsString(), 'existing');
  });
  test('applies caller output reservation with native overhead allowance',
      () async {
    final runner = FakeRunner(output);
    await StreamMuxer(runner: runner).mux(
        [input.path], output, const Duration(seconds: 4),
        expectVideo: true, expectAudio: true, maxOutputBytes: 2 * 1024 * 1024);
    expect(runner.arguments.first, containsAllInOrder(['-fs', '1835008']));
  });
  test('waits for native completion and output verification', () async {
    final runner = FakeRunner(output)
      ..holdMux = Completer<StreamNativeResult>();
    var completed = false;
    final task = mux(StreamMuxer(runner: runner)).then((_) => completed = true);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(completed, isFalse);
    expect(runner.arguments, hasLength(1));
    runner.holdMux!.complete(const StreamNativeResult(0, ''));
    await task;
    expect(completed, isTrue);
    expect(runner.arguments, hasLength(2));
  });
  for (final badProbe in [
    '{"streams":[{"codec_type":"video","codec_name":"h264"}],"format":{"duration":"4","format_name":"mp4"}}',
    '{"streams":[{"codec_type":"video","codec_name":"h264"},{"codec_type":"audio","codec_name":"aac"}],"format":{"duration":"1","format_name":"mp4"}}',
    '{"streams":[{"codec_type":"video","codec_name":"h264"},{"codec_type":"audio","codec_name":"aac"}],"format":{"duration":"NaN","format_name":"mp4"}}',
    'invalid json',
  ]) {
    test('rejects invalid tracks/duration and removes output: $badProbe',
        () async {
      final runner = FakeRunner(output)..probeOutput = badProbe;
      await expectLater(
          mux(StreamMuxer(runner: runner)), throwsA(isA<StreamMuxException>()));
      expect(await output.exists(), isFalse);
    });
  }
  test('does not accept half of a short clip as duration rounding', () async {
    final runner = FakeRunner(output)
      ..probeOutput = jsonEncode({
        'streams': [
          {'codec_type': 'video', 'codec_name': 'h264', 'duration': '0.5'},
          {'codec_type': 'audio', 'codec_name': 'aac', 'duration': '0.5'},
        ],
        'format': {'duration': '0.5', 'format_name': 'mp4'},
      });
    await expectLater(
        StreamMuxer(runner: runner).mux(
            [input.path], output, const Duration(seconds: 1),
            expectVideo: true, expectAudio: true),
        throwsA(isA<StreamMuxException>()));
    expect(await output.exists(), isFalse);
  });
  test('rejects a successful but physically over-budget output', () async {
    final runner = FakeRunner(output)..outputBytes = 1024 * 1024 + 1;
    await expectLater(
        StreamMuxer(runner: runner).mux(
            [input.path], output, const Duration(seconds: 4),
            expectVideo: true, expectAudio: true, maxOutputBytes: 1024 * 1024),
        throwsA(isA<StreamMuxException>()));
    expect(await output.exists(), isFalse);
  });
  test('probe process failure removes otherwise successful output', () async {
    final runner = FakeRunner(output)..probeCode = 1;
    await expectLater(
        mux(StreamMuxer(runner: runner)), throwsA(isA<StreamMuxException>()));
    expect(await output.exists(), isFalse);
  });
  test('cancellation during probe targets the probe session only', () async {
    var active = true;
    final runner = FakeRunner(output)
      ..holdProbe = Completer<StreamNativeResult>();
    final assertion = expectLater(
        mux(StreamMuxer(runner: runner), isActive: () => active),
        throwsA(isA<StreamMuxCancelled>()));
    while (runner.arguments.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    active = false;
    await assertion;
    expect(runner.cancelledIds, [42]);
    expect(await output.exists(), isFalse);
  });
  test('native failure never reports complete and cleans partial output',
      () async {
    final runner = FakeRunner(output)..muxCode = 1;
    final progress = <double>[];
    await expectLater(
        mux(StreamMuxer(runner: runner), onProgress: progress.add),
        throwsA(isA<StreamMuxException>()));
    expect(progress, isNot(contains(1)));
    expect(await output.exists(), isFalse);
  });
  test('rejects zero-byte native success', () async {
    final runner = FakeRunner(output)..writeOutput = false;
    await expectLater(
        mux(StreamMuxer(runner: runner)), throwsA(isA<StreamMuxException>()));
  });
  test('cancels only this active native session and awaits its shutdown',
      () async {
    var active = true;
    final runner = FakeRunner(output)
      ..holdMux = Completer<StreamNativeResult>();
    final task = mux(StreamMuxer(runner: runner), isActive: () => active);
    final assertion = expectLater(task, throwsA(isA<StreamMuxCancelled>()));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    active = false;
    await assertion;
    expect(runner.cancelledIds, [41]);
    expect(await output.exists(), isFalse);
  });
  test('detects cancellation before native launch', () async {
    final runner = FakeRunner(output);
    await expectLater(mux(StreamMuxer(runner: runner), isActive: () => false),
        throwsA(isA<StreamMuxCancelled>()));
    expect(runner.arguments, isEmpty);
  });
}

class FakeRunner implements StreamNativeRunner {
  FakeRunner(this.output);
  final File output;
  final arguments = <List<String>>[];
  final cancelledIds = <int>[];
  Completer<StreamNativeResult>? holdMux;
  int muxCode = 0;
  int probeCode = 0;
  int outputBytes = 64;
  Completer<StreamNativeResult>? holdProbe;
  bool writeOutput = true;
  String probeOutput = jsonEncode({
    'streams': [
      {'codec_type': 'video', 'codec_name': 'h264', 'duration': '4'},
      {'codec_type': 'audio', 'codec_name': 'aac', 'duration': '4'},
    ],
    'format': {'duration': '4.02', 'format_name': 'mov,mp4,m4a,3gp,3g2,mj2'},
  });
  @override
  Future<StreamNativeSession> start(List<String> args,
      {required bool probe, void Function(int)? onTime}) async {
    arguments.add(List.of(args));
    if (probe)
      return StreamNativeSession(
          42,
          holdProbe?.future ??
              Future.value(StreamNativeResult(probeCode, probeOutput)));
    if (writeOutput) await output.writeAsBytes(List.filled(outputBytes, 1));
    onTime?.call(4000);
    return StreamNativeSession(
        41, holdMux?.future ?? Future.value(StreamNativeResult(muxCode, '')));
  }

  @override
  Future<void> cancel(int id) async {
    cancelledIds.add(id);
    if (id == 41) holdMux?.complete(const StreamNativeResult(255, ''));
    if (id == 42) holdProbe?.complete(const StreamNativeResult(255, ''));
  }
}
