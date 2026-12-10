import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Behavior when leaving a playing video/live stream to the OS background or
/// returning to the previous in-app page.
enum VideoExitBehavior { off, floatingWindow, audioOnly }

/// Persisted preferences for video and Live Photo playback behavior.
abstract final class VideoPlaybackSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );

  static const _autoPlayVideoKey = 'weibo.media.auto_play_video';
  static const _muteVideoKey = 'weibo.media.mute_video';
  static const _muteLivePhotoKey = 'weibo.media.mute_live_photo';
  static const _loopVideoKey = 'weibo.media.loop_video';
  static const _gesturesEnabledKey = 'weibo.media.gestures_enabled';
  static const _backgroundPlaybackKey = 'weibo.media.background_playback';
  static const _autoPipKey = 'weibo.media.auto_pip';
  static const _backgroundExitBehaviorKey =
      'weibo.media.background_exit_behavior';
  static const _pageExitBehaviorKey = 'weibo.media.page_exit_behavior';

  static final _autoPlayVideo = ValueNotifier<bool>(true);
  static final _muteVideo = ValueNotifier<bool>(false);
  static final _muteLivePhoto = ValueNotifier<bool>(false);
  static final _loopVideo = ValueNotifier<bool>(false);
  static final _gesturesEnabled = ValueNotifier<bool>(true);
  static final _backgroundExitBehavior =
      ValueNotifier<VideoExitBehavior>(VideoExitBehavior.off);
  static final _pageExitBehavior =
      ValueNotifier<VideoExitBehavior>(VideoExitBehavior.off);
  static final _backgroundPlayback = ValueNotifier<bool>(false);
  static final _autoPipOnBackground = ValueNotifier<bool>(false);
  static int _quickMuteStreak = 0;
  static bool _showedMuteVideoHint = false;

  static ValueListenable<bool> get autoPlayVideo => _autoPlayVideo;
  static ValueListenable<bool> get muteVideo => _muteVideo;
  static ValueListenable<bool> get muteLivePhoto => _muteLivePhoto;
  static ValueListenable<bool> get loopVideo => _loopVideo;
  static ValueListenable<bool> get gesturesEnabled => _gesturesEnabled;
  static ValueListenable<VideoExitBehavior> get backgroundExitBehavior =>
      _backgroundExitBehavior;
  static ValueListenable<VideoExitBehavior> get pageExitBehavior =>
      _pageExitBehavior;
  static ValueListenable<bool> get backgroundPlayback => _backgroundPlayback;
  static ValueListenable<bool> get autoPipOnBackground => _autoPipOnBackground;
  static bool get showedMuteVideoHint => _showedMuteVideoHint;

  static VideoExitBehavior? _parseExitBehavior(String? raw) => switch (raw) {
        'off' => VideoExitBehavior.off,
        'floatingWindow' => VideoExitBehavior.floatingWindow,
        'audioOnly' => VideoExitBehavior.audioOnly,
        _ => null,
      };

  static void _applyBackgroundExitBehavior(VideoExitBehavior value) {
    _backgroundExitBehavior.value = value;
    _backgroundPlayback.value = value == VideoExitBehavior.audioOnly;
    _autoPipOnBackground.value = value == VideoExitBehavior.floatingWindow;
  }

  /// Records a quick manual mute after playback starts and returns true once
  /// when two consecutive videos are muted quickly while default mute is off.
  static bool recordQuickVideoMute() {
    if (_muteVideo.value || _showedMuteVideoHint) return false;
    _quickMuteStreak++;
    if (_quickMuteStreak < 2) return false;
    _showedMuteVideoHint = true;
    return true;
  }

  static void resetQuickMuteStreak() {
    _quickMuteStreak = 0;
  }

  static Future<void> load() async {
    _quickMuteStreak = 0;
    _showedMuteVideoHint = false;
    Future<String?> readRaw(String key) async {
      try {
        return await AppPreferencesStore.instance.read(key, legacy: _storage);
      } catch (_) {
        return null;
      }
    }

    Future<bool> readBool(String key, {required bool fallback}) async {
      final raw = await readRaw(key);
      if (raw == null) return fallback;
      return raw == 'true';
    }

    final boolValues = await Future.wait([
      readBool(_muteVideoKey, fallback: false),
      readBool(_muteLivePhotoKey, fallback: false),
      readBool(_loopVideoKey, fallback: false),
      readBool(_gesturesEnabledKey, fallback: true),
      readBool(_backgroundPlaybackKey, fallback: false),
      readBool(_autoPipKey, fallback: false),
      readBool(_autoPlayVideoKey, fallback: true),
    ]);
    final exitRaw = await Future.wait([
      readRaw(_backgroundExitBehaviorKey),
      readRaw(_pageExitBehaviorKey),
    ]);
    _muteVideo.value = boolValues[0];
    _muteLivePhoto.value = boolValues[1];
    _loopVideo.value = boolValues[2];
    _gesturesEnabled.value = boolValues[3];
    _autoPlayVideo.value = boolValues[6];

    final legacyBg = boolValues[4];
    final legacyPip = boolValues[5];
    final bgBehavior = _parseExitBehavior(exitRaw[0]) ??
        (legacyPip
            ? VideoExitBehavior.floatingWindow
            : legacyBg
                ? VideoExitBehavior.audioOnly
                : VideoExitBehavior.off);
    _applyBackgroundExitBehavior(bgBehavior);
    _pageExitBehavior.value =
        _parseExitBehavior(exitRaw[1]) ?? VideoExitBehavior.off;
  }

  static Future<void> setAutoPlayVideo(bool value) async {
    await AppPreferencesStore.instance
        .write(_autoPlayVideoKey, '$value', legacy: _storage);
    _autoPlayVideo.value = value;
  }

  static Future<void> setMuteVideo(bool value) async {
    await AppPreferencesStore.instance
        .write(_muteVideoKey, '$value', legacy: _storage);
    _muteVideo.value = value;
  }

  static Future<void> setMuteLivePhoto(bool value) async {
    await AppPreferencesStore.instance
        .write(_muteLivePhotoKey, '$value', legacy: _storage);
    _muteLivePhoto.value = value;
  }

  static Future<void> setLoopVideo(bool value) async {
    await AppPreferencesStore.instance
        .write(_loopVideoKey, '$value', legacy: _storage);
    _loopVideo.value = value;
  }

  static Future<void> setGesturesEnabled(bool value) async {
    await AppPreferencesStore.instance
        .write(_gesturesEnabledKey, '$value', legacy: _storage);
    _gesturesEnabled.value = value;
  }

  static Future<void> setBackgroundExitBehavior(VideoExitBehavior value) async {
    final bgAudio = value == VideoExitBehavior.audioOnly;
    final bgPip = value == VideoExitBehavior.floatingWindow;
    await Future.wait([
      AppPreferencesStore.instance
          .write(_backgroundExitBehaviorKey, value.name, legacy: _storage),
      AppPreferencesStore.instance
          .write(_backgroundPlaybackKey, '$bgAudio', legacy: _storage),
      AppPreferencesStore.instance
          .write(_autoPipKey, '$bgPip', legacy: _storage),
    ]);
    _applyBackgroundExitBehavior(value);
  }

  static Future<void> setPageExitBehavior(VideoExitBehavior value) async {
    await AppPreferencesStore.instance
        .write(_pageExitBehaviorKey, value.name, legacy: _storage);
    _pageExitBehavior.value = value;
  }

  static Future<void> setBackgroundPlayback(bool value) async {
    if (value) {
      await setBackgroundExitBehavior(VideoExitBehavior.audioOnly);
    } else if (_backgroundExitBehavior.value == VideoExitBehavior.audioOnly) {
      await setBackgroundExitBehavior(VideoExitBehavior.off);
    }
  }

  static Future<void> setAutoPipOnBackground(bool value) async {
    if (value) {
      await setBackgroundExitBehavior(VideoExitBehavior.floatingWindow);
    } else if (_backgroundExitBehavior.value ==
        VideoExitBehavior.floatingWindow) {
      await setBackgroundExitBehavior(VideoExitBehavior.off);
    }
  }

  @visibleForTesting
  static void resetForTest({
    bool autoPlayVideo = true,
    bool muteVideo = false,
    bool muteLivePhoto = false,
    bool loopVideo = false,
    bool gesturesEnabled = true,
    VideoExitBehavior? backgroundExitBehavior,
    VideoExitBehavior pageExitBehavior = VideoExitBehavior.off,
    bool backgroundPlayback = false,
    bool autoPipOnBackground = false,
  }) {
    _autoPlayVideo.value = autoPlayVideo;
    _muteVideo.value = muteVideo;
    _muteLivePhoto.value = muteLivePhoto;
    _loopVideo.value = loopVideo;
    _gesturesEnabled.value = gesturesEnabled;
    final resolvedBg = backgroundExitBehavior ??
        (autoPipOnBackground
            ? VideoExitBehavior.floatingWindow
            : backgroundPlayback
                ? VideoExitBehavior.audioOnly
                : VideoExitBehavior.off);
    _applyBackgroundExitBehavior(resolvedBg);
    _pageExitBehavior.value = pageExitBehavior;
    _quickMuteStreak = 0;
    _showedMuteVideoHint = false;
  }
}
