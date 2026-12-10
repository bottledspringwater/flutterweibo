import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum MediaRemoteAction {
  play,
  pause,
  togglePlayPause,
  seekForward,
  seekBackward,
  stop,
  pipRestored,
}

class MediaRemoteCommand {
  const MediaRemoteCommand(
    this.action, {
    this.positionMs,
    this.isPlaying,
  });

  final MediaRemoteAction action;
  final int? positionMs;
  final bool? isPlaying;
}

/// Platform channel bridge for OS system media volume, hardware screen
/// brightness, system Picture-in-Picture, and lock-screen / notification
/// background playback controls.
abstract final class MediaSystemControl {
  static const MethodChannel channel = MethodChannel('weibo/media_control');

  static final ValueNotifier<bool> isInPictureInPicture =
      ValueNotifier<bool>(false);
  static final StreamController<MediaRemoteCommand> _commands =
      StreamController<MediaRemoteCommand>.broadcast();

  static Stream<MediaRemoteCommand> get remoteCommands => _commands.stream;

  static bool _initialized = false;

  static void ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    channel.setMethodCallHandler(_handlePlatformCall);
  }

  static Future<dynamic> _handlePlatformCall(MethodCall call) async {
    switch (call.method) {
      case 'onPipChanged':
        final active = call.arguments == true;
        isInPictureInPicture.value = active;
        return null;
      case 'onRemoteCommand':
        final args = call.arguments;
        final String? actionName = args is String
            ? args
            : args is Map
                ? args['action'] as String?
                : null;
        final pos = args is Map ? (args['positionMs'] as num?)?.toInt() : null;
        final playing = args is Map ? args['isPlaying'] as bool? : null;
        final action = switch (actionName) {
          'play' => MediaRemoteAction.play,
          'pause' => MediaRemoteAction.pause,
          'togglePlayPause' => MediaRemoteAction.togglePlayPause,
          'seekForward' => MediaRemoteAction.seekForward,
          'seekBackward' => MediaRemoteAction.seekBackward,
          'stop' => MediaRemoteAction.stop,
          'pipRestored' => MediaRemoteAction.pipRestored,
          _ => null,
        };
        if (action != null) {
          _commands.add(MediaRemoteCommand(
            action,
            positionMs: pos,
            isPlaying: playing,
          ));
        }
        return null;
      default:
        return null;
    }
  }

  static Future<double?> getSystemVolume() async {
    ensureInitialized();
    try {
      final result = await channel.invokeMethod<num>('getSystemVolume');
      return result?.toDouble().clamp(0.0, 1.0);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> setSystemVolume(double volume) async {
    ensureInitialized();
    try {
      final result = await channel.invokeMethod<bool>(
        'setSystemVolume',
        volume.clamp(0.0, 1.0),
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<double?> getScreenBrightness() async {
    ensureInitialized();
    try {
      final result = await channel.invokeMethod<num>('getScreenBrightness');
      return result?.toDouble().clamp(0.01, 1.0);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> setScreenBrightness(double brightness) async {
    ensureInitialized();
    try {
      final result = await channel.invokeMethod<bool>(
        'setScreenBrightness',
        brightness.clamp(0.01, 1.0),
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> restoreScreenBrightness() async {
    ensureInitialized();
    try {
      await channel.invokeMethod<void>('restoreScreenBrightness');
    } catch (_) {
      // Ignore on unsupported platforms or during teardown.
    }
  }

  static Future<void> setBackgroundPlaybackEnabled(bool enabled) async {
    ensureInitialized();
    try {
      await channel.invokeMethod<void>('setBackgroundPlaybackEnabled', enabled);
    } catch (_) {}
  }

  static Future<void> setAudioMixWithOthers(bool mix) async {
    ensureInitialized();
    try {
      await channel.invokeMethod<void>('setAudioMixWithOthers', mix);
    } catch (_) {}
  }

  static Future<void> updateNowPlaying({
    required String title,
    String subtitle = '',
    required bool isPlaying,
    required Duration position,
    required Duration duration,
    double speed = 1.0,
    bool backgroundAllowed = false,
    bool isLive = false,
  }) async {
    ensureInitialized();
    try {
      await channel.invokeMethod<void>('updateNowPlaying', {
        'title': title,
        'subtitle': subtitle,
        'isPlaying': isPlaying,
        'positionMs': position.inMilliseconds,
        'durationMs': duration.inMilliseconds,
        'speed': speed,
        'backgroundAllowed': backgroundAllowed,
        'isLive': isLive,
      });
    } catch (_) {}
  }

  static Future<void> clearNowPlaying() async {
    ensureInitialized();
    try {
      await channel.invokeMethod<void>('clearNowPlaying');
    } catch (_) {}
  }

  static Future<void> setAutoPip({
    required bool enabled,
    int aspectWidth = 16,
    int aspectHeight = 9,
    bool isLive = false,
    bool isPlaying = false,
  }) async {
    ensureInitialized();
    try {
      await channel.invokeMethod<void>('setAutoPip', {
        'enabled': enabled,
        'aspectWidth': aspectWidth,
        'aspectHeight': aspectHeight,
        'isLive': isLive,
        'isPlaying': isPlaying,
      });
    } catch (_) {}
  }

  static Future<bool> enterPictureInPicture({
    String? streamUrl,
    String? filePath,
    Map<String, String> headers = const {},
    int positionMs = 0,
    double speed = 1.0,
    bool muted = false,
    bool isPlaying = true,
    int aspectWidth = 16,
    int aspectHeight = 9,
    bool isLive = false,
  }) async {
    ensureInitialized();
    try {
      final result = await channel.invokeMethod<bool>('enterPictureInPicture', {
        if (streamUrl != null) 'streamUrl': streamUrl,
        if (filePath != null) 'filePath': filePath,
        if (headers.isNotEmpty) 'headers': headers,
        'positionMs': positionMs,
        'speed': speed,
        'muted': muted,
        'isPlaying': isPlaying,
        'aspectWidth': aspectWidth,
        'aspectHeight': aspectHeight,
        'isLive': isLive,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> exitPictureInPicture() async {
    ensureInitialized();
    try {
      await channel.invokeMethod<void>('exitPictureInPicture');
    } catch (_) {}
  }
}
