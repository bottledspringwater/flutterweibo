import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Persisted preferences for video and Live Photo playback behavior.
abstract final class VideoPlaybackSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );

  static const _muteVideoKey = 'weibo.media.mute_video';
  static const _muteLivePhotoKey = 'weibo.media.mute_live_photo';
  static const _loopVideoKey = 'weibo.media.loop_video';
  static const _gesturesEnabledKey = 'weibo.media.gestures_enabled';
  static const _backgroundPlaybackKey = 'weibo.media.background_playback';
  static const _autoPipKey = 'weibo.media.auto_pip';

  static final _muteVideo = ValueNotifier<bool>(false);
  static final _muteLivePhoto = ValueNotifier<bool>(false);
  static final _loopVideo = ValueNotifier<bool>(false);
  static final _gesturesEnabled = ValueNotifier<bool>(true);
  static final _backgroundPlayback = ValueNotifier<bool>(false);
  static final _autoPipOnBackground = ValueNotifier<bool>(false);

  static ValueListenable<bool> get muteVideo => _muteVideo;
  static ValueListenable<bool> get muteLivePhoto => _muteLivePhoto;
  static ValueListenable<bool> get loopVideo => _loopVideo;
  static ValueListenable<bool> get gesturesEnabled => _gesturesEnabled;
  static ValueListenable<bool> get backgroundPlayback => _backgroundPlayback;
  static ValueListenable<bool> get autoPipOnBackground => _autoPipOnBackground;

  static Future<void> load() async {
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
    ]);
    _muteVideo.value = values[0];
    _muteLivePhoto.value = values[1];
    _loopVideo.value = values[2];
    _gesturesEnabled.value = values[3];
    _backgroundPlayback.value = values[4];
    _autoPipOnBackground.value = values[5];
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
    bool muteVideo = false,
    bool muteLivePhoto = false,
    bool loopVideo = false,
    bool gesturesEnabled = true,
    bool backgroundPlayback = false,
    bool autoPipOnBackground = false,
  }) {
    _muteVideo.value = muteVideo;
    _muteLivePhoto.value = muteLivePhoto;
    _loopVideo.value = loopVideo;
    _gesturesEnabled.value = gesturesEnabled;
    _backgroundPlayback.value = backgroundPlayback;
    _autoPipOnBackground.value = autoPipOnBackground;
  }
}
