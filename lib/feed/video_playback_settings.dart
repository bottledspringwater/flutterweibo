import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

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

  static final _autoPlayVideo = ValueNotifier<bool>(true);
  static final _muteVideo = ValueNotifier<bool>(false);
  static final _muteLivePhoto = ValueNotifier<bool>(false);
  static final _loopVideo = ValueNotifier<bool>(false);
  static final _gesturesEnabled = ValueNotifier<bool>(true);
  static final _backgroundPlayback = ValueNotifier<bool>(false);
  static final _autoPipOnBackground = ValueNotifier<bool>(false);
  static int _quickMuteStreak = 0;
  static bool _showedMuteVideoHint = false;

  static ValueListenable<bool> get autoPlayVideo => _autoPlayVideo;
  static ValueListenable<bool> get muteVideo => _muteVideo;
  static ValueListenable<bool> get muteLivePhoto => _muteLivePhoto;
  static ValueListenable<bool> get loopVideo => _loopVideo;
  static ValueListenable<bool> get gesturesEnabled => _gesturesEnabled;
  static ValueListenable<bool> get backgroundPlayback => _backgroundPlayback;
  static ValueListenable<bool> get autoPipOnBackground => _autoPipOnBackground;
  static bool get showedMuteVideoHint => _showedMuteVideoHint;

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
    Future<bool> readBool(String key, {required bool fallback}) async {
      try {
        final raw =
            await AppPreferencesStore.instance.read(key, legacy: _storage);
        if (raw == null) return fallback;
        return raw == 'true';
      } catch (_) {
        return fallback;
      }
    }

    final values = await Future.wait([
      readBool(_muteVideoKey, fallback: false),
      readBool(_muteLivePhotoKey, fallback: false),
      readBool(_loopVideoKey, fallback: false),
      readBool(_gesturesEnabledKey, fallback: true),
      readBool(_backgroundPlaybackKey, fallback: false),
      readBool(_autoPipKey, fallback: false),
      readBool(_autoPlayVideoKey, fallback: true),
    ]);
    _muteVideo.value = values[0];
    _muteLivePhoto.value = values[1];
    _loopVideo.value = values[2];
    _gesturesEnabled.value = values[3];
    _backgroundPlayback.value = values[4];
    _autoPipOnBackground.value = values[5];
    _autoPlayVideo.value = values[6];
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

  static Future<void> setBackgroundPlayback(bool value) async {
    await AppPreferencesStore.instance
        .write(_backgroundPlaybackKey, '$value', legacy: _storage);
    _backgroundPlayback.value = value;
  }

  static Future<void> setAutoPipOnBackground(bool value) async {
    await AppPreferencesStore.instance
        .write(_autoPipKey, '$value', legacy: _storage);
    _autoPipOnBackground.value = value;
  }

  @visibleForTesting
  static void resetForTest({
    bool autoPlayVideo = true,
    bool muteVideo = false,
    bool muteLivePhoto = false,
    bool loopVideo = false,
    bool gesturesEnabled = true,
    bool backgroundPlayback = false,
    bool autoPipOnBackground = false,
  }) {
    _autoPlayVideo.value = autoPlayVideo;
    _muteVideo.value = muteVideo;
    _muteLivePhoto.value = muteLivePhoto;
    _loopVideo.value = loopVideo;
    _gesturesEnabled.value = gesturesEnabled;
    _backgroundPlayback.value = backgroundPlayback;
    _autoPipOnBackground.value = autoPipOnBackground;
    _quickMuteStreak = 0;
    _showedMuteVideoHint = false;
  }
}
