import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

var _licensesRegistered = false;

/// Registers the exact notices shipped with the pinned minimal native build.
/// Call once during startup so the license page is complete before first use.
void registerStreamMuxerLicenses() {
  if (_licensesRegistered) return;
  _licensesRegistered = true;
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
        const ['FlutterWeibo'],
        await rootBundle.loadString('assets/licenses/flutterweibo/LICENSE'));
    yield LicenseEntryWithLineBreaks(
        const ['Noto Color Emoji'],
        await rootBundle.loadString('assets/licenses/noto_emoji/NOTICE.txt'));
    for (final path in const <String>[
      'assets/licenses/ffmpeg/android__FFmpeg__COPYING.GPLv3',
      'assets/licenses/ffmpeg/android__FFmpeg__COPYING.LGPLv3',
      'assets/licenses/ffmpeg/android__FFmpeg__LICENSE.md',
      'assets/licenses/ffmpeg/android__NOTICE.txt',
      'assets/licenses/ffmpeg/android__ffmpeg-kit__FFTOOLS-CHANGES.txt',
      'assets/licenses/ffmpeg/android__ffmpeg-kit__LICENSE',
      'assets/licenses/ffmpeg/android__third-party__cpu-features__LICENSE',
      'assets/licenses/ffmpeg/flutter-plugin__LICENSE',
      'assets/licenses/ffmpeg/ios-spm__ffmpegkit__SOURCE',
      'assets/licenses/ffmpeg/ios__FFmpeg__COPYING.GPLv3',
      'assets/licenses/ffmpeg/ios__FFmpeg__COPYING.LGPLv3',
      'assets/licenses/ffmpeg/ios__FFmpeg__LICENSE.md',
      'assets/licenses/ffmpeg/ios__NOTICE.txt',
      'assets/licenses/ffmpeg/ios__ffmpeg-kit__FFTOOLS-CHANGES.txt',
      'assets/licenses/ffmpeg/ios__ffmpeg-kit__LICENSE',
      'assets/licenses/ffmpeg/platform-interface__LICENSE',
    ]) {
      yield LicenseEntryWithLineBreaks(
          const ['FFmpeg / FFmpegKit minimal native libraries'],
          await rootBundle.loadString(path));
    }
  });
}

class StreamMuxException implements Exception {
  const StreamMuxException([this.reason = 'stream_mux_failed']);
  final String reason;
  @override
  String toString() => reason;
}

class StreamMuxCancelled implements Exception {
  const StreamMuxCancelled();
}

class StreamNativeResult {
  const StreamNativeResult(this.returnCode, this.output);
  final int returnCode;
  final String output;
}

class StreamNativeSession {
  const StreamNativeSession(this.id, this.completed);
  final int id;
  final Future<StreamNativeResult> completed;
}

/// Boundary around platform FFmpeg sessions; downloads never cross this API.
abstract interface class StreamNativeRunner {
  Future<StreamNativeSession> start(List<String> arguments,
      {required bool probe, void Function(int)? onTime});
  Future<void> cancel(int id);
}

class FFmpegKitStreamRunner implements StreamNativeRunner {
  @override
  Future<StreamNativeSession> start(List<String> arguments,
      {required bool probe, void Function(int)? onTime}) async {
    final done = Completer<StreamNativeResult>();
    Future<void> complete(Session session) async {
      try {
        final code = await session.getReturnCode();
        final output = probe ? await session.getOutput() ?? '' : '';
        done.complete(StreamNativeResult(code?.getValue() ?? -1, output));
      } catch (error, stack) {
        done.completeError(error, stack);
      }
    }

    // Each call has its own completion/statistics callbacks. No global logging,
    // callbacks or cancellation: other native operations may run concurrently.
    final Session session;
    if (probe) {
      session = await FFprobeKit.executeWithArgumentsAsync(arguments, complete);
    } else {
      session = await FFmpegKit.executeWithArgumentsAsync(arguments, complete,
          null, (statistics) => onTime?.call(statistics.getTime()));
    }
    return StreamNativeSession(session.getSessionId()!, done.future);
  }

  @override
  Future<void> cancel(int id) => FFmpegKit.cancel(id);
}

/// Remuxes application-generated local inputs and verifies a complete MP4.
///
/// Inputs are one muxed track or video followed by a separate audio track.
/// The caller owns an isolated download directory and supplies local MP4 tracks
/// or generated playlists with local segment and key references.
/// Output is temporary until this method succeeds; publication belongs to caller.
class StreamMuxer {
  StreamMuxer({StreamNativeRunner? runner})
      : _runner = runner ?? FFmpegKitStreamRunner();
  final StreamNativeRunner _runner;

  static bool _active(bool Function()? isActive) {
    try {
      return isActive?.call() != false;
    } catch (_) {
      return false;
    }
  }

  Future<void> mux(List<String> inputs, File output, Duration expectedDuration,
      {bool Function()? isActive,
      void Function(double)? onProgress,
      required bool expectAudio,
      required bool expectVideo,
      int? maxOutputBytes}) async {
    void ensureActive() {
      if (!_active(isActive)) throw const StreamMuxCancelled();
    }

    ensureActive();
    if (inputs.isEmpty ||
        inputs.length > 2 ||
        (!expectAudio && !expectVideo) ||
        (inputs.length == 2 && (!expectVideo || !expectAudio)) ||
        expectedDuration <= Duration.zero ||
        !_absoluteLocalPath(output.path) ||
        (maxOutputBytes != null && maxOutputBytes < 1024 * 1024)) {
      throw const StreamMuxException('invalid_local_mux_plan');
    }
    // Never remove/overwrite a file that predates this operation.
    if (await output.exists()) {
      throw const StreamMuxException('mux_output_exists');
    }
    for (final input in inputs) {
      if (!_absoluteLocalPath(input) ||
          !await File(input).exists() ||
          await File(input).length() == 0) {
        throw const StreamMuxException('missing_local_mux_input');
      }
    }
    final args = <String>['-hide_banner', '-v', 'error', '-nostdin', '-y'];
    for (final input in inputs) {
      args.addAll(['-protocol_whitelist', 'file,crypto']);
      if (input.endsWith('.m3u8')) {
        args.addAll(['-allowed_extensions', 'ALL', '-extension_picky', '0']);
      } else if (input.endsWith('.mp4')) {
        args.addAll(['-f', 'mov']);
      }
      args.addAll(['-i', input]);
    }
    if (expectVideo) args.addAll(['-map', '0:v:0']);
    if (expectAudio) {
      args.addAll(['-map', inputs.length == 2 ? '1:a:0' : '0:a:0']);
    }
    if (expectVideo && !expectAudio && inputs.length == 1) {
      args.addAll(['-map', '0:a:0?']);
    }
    args.addAll([
      '-c',
      'copy',
      '-t',
      (expectedDuration.inMicroseconds / Duration.microsecondsPerSecond)
          .toStringAsFixed(6),
      '-map_metadata',
      '-1',
      '-map_chapters',
      '-1',
      '-movflags',
      '+faststart'
    ]);
    // FFmpeg documents that -fs can exceed its limit slightly. Leave room for
    // packet/header overhead inside the caller's reserved output allowance.
    if (maxOutputBytes != null) {
      args.addAll(['-fs', '${maxOutputBytes - 256 * 1024}']);
    }
    args.addAll(['-f', 'mp4', output.path]);
    try {
      ensureActive();
      onProgress?.call(0);
      await _execute(args, probe: false, isActive: isActive, onTime: (time) {
        onProgress?.call((time / expectedDuration.inMilliseconds)
            .clamp(0.0, 0.98)
            .toDouble());
      });
      ensureActive();
      if (!await output.exists() ||
          await output.length() < 32 ||
          (maxOutputBytes != null && await output.length() > maxOutputBytes)) {
        throw const StreamMuxException('invalid_mux_output_file');
      }
      final probe = await _execute([
        '-v',
        'error',
        '-protocol_whitelist',
        'file',
        '-print_format',
        'json',
        '-show_format',
        '-show_streams',
        '-i',
        output.path,
      ], probe: true, isActive: isActive);
      ensureActive();
      _verify(probe.output, expectedDuration,
          expectAudio: expectAudio, expectVideo: expectVideo);
      ensureActive();
      onProgress?.call(1);
    } catch (_) {
      // _execute waits for native completion even on cancellation, so cleanup
      // cannot race a native writer that still holds this output open.
      try {
        if (await output.exists()) await output.delete();
      } on FileSystemException {
        /* Caller also removes its temporary directory. */
      }
      rethrow;
    }
  }

  Future<StreamNativeResult> _execute(List<String> arguments,
      {required bool probe,
      bool Function()? isActive,
      void Function(int)? onTime}) async {
    final session =
        await _runner.start(arguments, probe: probe, onTime: onTime);
    var cancelled = false;
    Future<void>? cancellation;
    void check() {
      if (!cancelled && !_active(isActive)) {
        cancelled = true;
        cancellation = Future<void>.sync(() => _runner.cancel(session.id))
            .catchError((Object _) {
          // Still await completion before releasing the caller's local files.
        });
      }
    }

    Timer? timer;
    try {
      check();
      timer = Timer.periodic(const Duration(milliseconds: 100), (_) => check());
      final result = await session.completed;
      check();
      if (cancelled || result.returnCode == 255)
        throw const StreamMuxCancelled();
      if (result.returnCode != 0) {
        throw StreamMuxException(
            probe ? 'mux_probe_failed' : 'mux_native_failed');
      }
      return result;
    } finally {
      timer?.cancel();
      await cancellation;
    }
  }

  static bool _absoluteLocalPath(String path) =>
      path.startsWith('/') &&
      !path.contains('\u0000') &&
      !path.contains('\n') &&
      !path.contains('\r') &&
      Uri.tryParse(path)?.hasScheme == false;

  static void _verify(String output, Duration expected,
      {required bool expectAudio, required bool expectVideo}) {
    try {
      final json = jsonDecode(output) as Map<String, dynamic>;
      final format = json['format'] as Map<String, dynamic>;
      if (!(format['format_name'] as String).split(',').contains('mp4')) {
        throw const StreamMuxException('invalid_mux_container');
      }
      final target = expected.inMicroseconds / Duration.microsecondsPerSecond;
      final tolerance = math.max(0.1, math.min(0.5, target * 0.01));
      final streams = (json['streams'] as List).cast<Map<String, dynamic>>();
      double videoTail(Map<String, dynamic> stream) {
        if (stream['codec_type'] != 'video') return 0;
        final reordered = int.tryParse('${stream['has_b_frames']}') ?? 0;
        final rate = '${stream['avg_frame_rate']}'.split('/');
        if (reordered <= 0 || rate.length != 2) return 0;
        final numerator = double.tryParse(rate[0]);
        final denominator = double.tryParse(rate[1]);
        if (numerator == null ||
            denominator == null ||
            !numerator.isFinite ||
            !denominator.isFinite ||
            numerator <= 0 ||
            denominator <= 0) return 0;
        // Stream-copy -t cuts decode-order packets. A final reordered frame
        // can present later; permit only its frame-derived, capped positive
        // tail. This allowance never hides missing media or short audio.
        return math.min(0.5, (reordered + 1) * denominator / numerator);
      }

      bool validDuration(Object? value, {double positiveTail = 0}) {
        final seconds = double.tryParse('$value');
        if (seconds == null || !seconds.isFinite || seconds <= 0) return false;
        final difference = seconds - target;
        return difference >= -tolerance &&
            difference <= math.max(tolerance, positiveTail);
      }

      final tail = streams.fold<double>(
          0, (largest, stream) => math.max(largest, videoTail(stream)));
      if (!validDuration(format['duration'], positiveTail: tail)) {
        throw const StreamMuxException('incomplete_mux_duration');
      }
      for (final type in [if (expectVideo) 'video', if (expectAudio) 'audio']) {
        final tracks = streams.where((stream) => stream['codec_type'] == type);
        if (tracks.isEmpty ||
            tracks.any((stream) =>
                stream['codec_name'] == null ||
                (stream['duration'] != null &&
                    !validDuration(stream['duration'],
                        positiveTail: videoTail(stream))))) {
          throw const StreamMuxException('incomplete_mux_tracks');
        }
      }
    } on StreamMuxException {
      rethrow;
    } catch (_) {
      throw const StreamMuxException('invalid_mux_probe');
    }
  }
}
