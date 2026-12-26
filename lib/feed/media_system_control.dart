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

enum PhysicalDeviceOrientation { portrait, landscape, landscapeReverse }

enum VideoFullscreenOrientation {
  systemDefault,
  portrait,
  landscape,
  landscapeReverse,
}

class PhysicalOrientationEvent {
  const PhysicalOrientationEvent(this.orientation, {this.systemRotationLocked});

  final PhysicalDeviceOrientation orientation;
  final bool? systemRotationLocked;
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

  static final ValueNotifier<PhysicalOrientationEvent?> physicalOrientation =
      ValueNotifier<PhysicalOrientationEvent?>(null);
  static final StreamController<PhysicalOrientationEvent>
      _physicalOrientations =
      StreamController<PhysicalOrientationEvent>.broadcast();

  static Stream<PhysicalOrientationEvent> get physicalOrientationChanges =>
      _physicalOrientations.stream;

  static final Set<String> _orientationSensorOwners = <String>{};
  static String? _fullscreenOrientationOwner;
  static int _orientationRevision = 0;

  static Future<void> setOrientationSensorFor(
      String owner, bool enabled) async {
    final wasEmpty = _orientationSensorOwners.isEmpty;
    final changed = enabled
        ? _orientationSensorOwners.add(owner)
        : _orientationSensorOwners.remove(owner);
    if (!changed) return;
    if (enabled && wasEmpty) {
      ensureInitialized();
      try {
        await channel.invokeMethod<void>('startOrientationSensor');
      } catch (_) {}
    } else if (!enabled && _orientationSensorOwners.isEmpty) {
      physicalOrientation.value = null;
      ensureInitialized();
      try {
        await channel.invokeMethod<void>('stopOrientationSensor');
      } catch (_) {}
    }
  }

  static Future<void> setVideoFullscreenOrientation({
    required String owner,
    required VideoFullscreenOrientation mode,
    bool immersive = false,
  }) async {
    if (mode == VideoFullscreenOrientation.systemDefault) {
      if (_fullscreenOrientationOwner != null &&
          _fullscreenOrientationOwner != owner) {
        return;
      }
      _fullscreenOrientationOwner = null;
    } else {
      _fullscreenOrientationOwner = owner;
    }
    final revision = ++_orientationRevision;
    final wire = switch (mode) {
      VideoFullscreenOrientation.systemDefault => 'default',
      VideoFullscreenOrientation.portrait => 'portrait',
      VideoFullscreenOrientation.landscape => 'landscape',
      VideoFullscreenOrientation.landscapeReverse => 'landscapeReverse',
    };
    ensureInitialized();
    try {
      await channel.invokeMethod<void>('setVideoFullscreenOrientation', {
        'mode': wire,
        'immersive': immersive,
      });
    } catch (_) {}
    if (revision != _orientationRevision) return;
    try {
      await SystemChrome.setEnabledSystemUIMode(
        immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        overlays: immersive ? null : SystemUiOverlay.values,
      );
    } catch (_) {}
  }

  static Future<void> resetVideoFullscreenOrientationFor(String owner) async {
    if (_fullscreenOrientationOwner != owner) return;
    await setVideoFullscreenOrientation(
      owner: owner,
      mode: VideoFullscreenOrientation.systemDefault,
      immersive: false,
    );
  }

  static final Set<String> _keepScreenOnOwners = <String>{};
  static bool? _lastKeepScreenOn;
  static int _keepScreenOnRevision = 0;
  static int _keepScreenOnSyncToken = 0;
  static Future<void>? _keepScreenOnSync;
  static bool _keepScreenOnDirty = false;
  static String? _nowPlayingOwner;
  static String? _autoPipOwner;

  static Future<void> setKeepScreenOnFor(String owner, bool enabled) {
    final changed = enabled
        ? _keepScreenOnOwners.add(owner)
        : _keepScreenOnOwners.remove(owner);
    if (!changed &&
        !enabled &&
        _lastKeepScreenOn == null &&
        !_keepScreenOnDirty) {
      return Future<void>.value();
    }
    return _flushKeepScreenOn();
  }

  /// Forces a platform re-sync of the current keep-screen-on state (for
  /// example after `AppLifecycleState.resumed` following Android Activity
  /// recreation or a prior transient channel failure).
  static Future<void> resyncKeepScreenOn() {
    if (_keepScreenOnSync != null) return _keepScreenOnSync!;
    if (_keepScreenOnOwners.isEmpty && !_keepScreenOnDirty) {
      return Future<void>.value();
    }
    _lastKeepScreenOn = null;
    return _flushKeepScreenOn();
  }

  static Future<void> _flushKeepScreenOn() {
    final desired = _keepScreenOnOwners.isNotEmpty;
    if (_keepScreenOnSync == null && _lastKeepScreenOn == desired) {
      return Future<void>.value();
    }
    _keepScreenOnRevision++;
    final active = _keepScreenOnSync;
    if (active != null) {
      return active;
    }
    final token = ++_keepScreenOnSyncToken;
    final future = _runKeepScreenOnSync(token);
    _keepScreenOnSync = future;
    return future;
  }

  static Future<void> _runKeepScreenOnSync(int token) async {
    try {
      while (token == _keepScreenOnSyncToken) {
        final desired = _keepScreenOnOwners.isNotEmpty;
        if (_lastKeepScreenOn == desired) return;
        final revision = _keepScreenOnRevision;
        _lastKeepScreenOn = desired;
        ensureInitialized();
        try {
          await channel.invokeMethod<void>('setKeepScreenOn', desired);
          if (token != _keepScreenOnSyncToken) return;
          _keepScreenOnDirty = false;
        } catch (_) {
          if (token != _keepScreenOnSyncToken) return;
          // Clear cached platform state so subsequent calls or resync retry.
          _lastKeepScreenOn = null;
          _keepScreenOnDirty = true;
          if (_keepScreenOnRevision == revision) {
            return;
          }
          continue;
        }
        // Re-evaluate desired state after await in case owners changed while
        // the platform call was in flight.
        if (_keepScreenOnRevision == revision &&
            _lastKeepScreenOn == _keepScreenOnOwners.isNotEmpty) {
          return;
        }
      }
    } finally {
      if (token == _keepScreenOnSyncToken) {
        _keepScreenOnSync = null;
      }
    }
  }

  @visibleForTesting
  static bool get isKeepScreenOn => _keepScreenOnOwners.isNotEmpty;

  @visibleForTesting
  static String? get nowPlayingOwnerForTest => _nowPlayingOwner;

  @visibleForTesting
  static String? get autoPipOwnerForTest => _autoPipOwner;

  @visibleForTesting
  static void resetKeepScreenOnForTest() {
    _keepScreenOnOwners.clear();
    _lastKeepScreenOn = null;
    _keepScreenOnRevision = 0;
    _keepScreenOnSyncToken++;
    _keepScreenOnSync = null;
    _keepScreenOnDirty = false;
    _nowPlayingOwner = null;
    _autoPipOwner = null;
    _orientationSensorOwners.clear();
    _orientationRevision++;
    _fullscreenOrientationOwner = null;
    physicalOrientation.value = null;
  }

  static bool _initialized = false;

  static void ensureInitialized() {
    if (_initialized) return;
    try {
      channel.setMethodCallHandler(_handlePlatformCall);
      _initialized = true;
    } catch (_) {
      // Binding unavailable during startup or shutdown. Retry on next use.
    }
  }

  static Future<dynamic> _handlePlatformCall(MethodCall call) async {
    switch (call.method) {
      case 'onPipChanged':
        final active = call.arguments == true;
        isInPictureInPicture.value = active;
        return null;
      case 'onRemoteCommand':
        final args = call.arguments;
        final actionName = args is Map ? args['action'] : args;
        final position = args is Map ? args['positionMs'] : null;
        final pos =
            position is num && position.isFinite ? position.toInt() : null;
        final playing = args is Map ? args['isPlaying'] : null;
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
            isPlaying: playing is bool ? playing : null,
          ));
        }
        return null;
      case 'onPhysicalOrientationChanged':
        final args = call.arguments;
        final name = args is Map ? args['orientation'] : args;
        final orientation = switch (name) {
          'portrait' => PhysicalDeviceOrientation.portrait,
          'landscape' => PhysicalDeviceOrientation.landscape,
          'landscapeReverse' => PhysicalDeviceOrientation.landscapeReverse,
          _ => null,
        };
        if (orientation != null) {
          final locked = args is Map ? args['systemRotationLocked'] : null;
          final event = PhysicalOrientationEvent(
            orientation,
            systemRotationLocked: locked is bool ? locked : null,
          );
          physicalOrientation.value = event;
          _physicalOrientations.add(event);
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
    String? owner,
  }) async {
    if (owner != null) {
      _nowPlayingOwner = owner;
    }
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

  static Future<void> clearNowPlaying({String? owner}) async {
    if (owner != null) {
      if (_nowPlayingOwner != null && _nowPlayingOwner != owner) return;
      if (_autoPipOwner != null && _autoPipOwner != owner) return;
      if (_nowPlayingOwner == owner) _nowPlayingOwner = null;
      if (_autoPipOwner == owner) _autoPipOwner = null;
    } else {
      _nowPlayingOwner = null;
      _autoPipOwner = null;
    }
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
    String? owner,
  }) async {
    if (owner != null) {
      if (enabled) {
        _autoPipOwner = owner;
      } else {
        if (_autoPipOwner != null && _autoPipOwner != owner) return;
        if (_nowPlayingOwner != null && _nowPlayingOwner != owner) return;
        if (_autoPipOwner == owner) _autoPipOwner = null;
      }
    } else if (!enabled) {
      _autoPipOwner = null;
    }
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
