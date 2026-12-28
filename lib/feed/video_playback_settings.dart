import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';
import 'models/post_video_tracks.dart';

/// Behavior when leaving a playing video/live stream to the OS background or
/// returning to the previous in-app page.
enum VideoExitBehavior { off, floatingWindow, audioOnly }

@immutable
class FloatingOverlayPosition {
  const FloatingOverlayPosition({
    this.dockedLeft = true,
    this.verticalFraction = 1.0,
  });

  static const FloatingOverlayPosition defaultPosition =
      FloatingOverlayPosition();

  final bool dockedLeft;
  final double verticalFraction;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FloatingOverlayPosition &&
          dockedLeft == other.dockedLeft &&
          verticalFraction == other.verticalFraction;

  @override
  int get hashCode => Object.hash(dockedLeft, verticalFraction);
}

/// Persisted preferences for video and Live Photo playback behavior.
abstract final class VideoPlaybackSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );

  static const _autoPlayVideoKey = 'weibo.media.auto_play_video';
  static const _muteVideoKey = 'weibo.media.mute_video';
  static const _muteLiveStreamKey = 'weibo.media.mute_live_stream';
  static const _muteLivePhotoKey = 'weibo.media.mute_live_photo';
  static const _preferredQualityKey = 'weibo.media.preferred_quality';
  static final _validQualityId = RegExp(r'^[a-z0-9_-]{1,32}$');
  static const _subtitleModeKey = 'weibo.media.subtitle_mode';
  static const _loopVideoKey = 'weibo.media.loop_video';
  static const _gesturesEnabledKey = 'weibo.media.gestures_enabled';
  static const _backgroundPlaybackKey = 'weibo.media.background_playback';
  static const _autoPipKey = 'weibo.media.auto_pip';
  static const _backgroundExitBehaviorKey =
      'weibo.media.background_exit_behavior';
  static const _pageExitBehaviorKey = 'weibo.media.page_exit_behavior';
  static const _floatingPositionKey = 'weibo.media.floating_position';

  static final _autoPlayVideo = ValueNotifier<bool>(true);
  static final _muteVideo = ValueNotifier<bool>(false);
  static final _muteLiveStream = ValueNotifier<bool>(false);
  static final _muteLivePhoto = ValueNotifier<bool>(false);
  static final _preferredQuality = ValueNotifier<String?>(null);
  static final _subtitleMode =
      ValueNotifier<VideoSubtitleMode>(VideoSubtitleMode.off);
  static final _loopVideo = ValueNotifier<bool>(false);
  static final _gesturesEnabled = ValueNotifier<bool>(true);
  static final _backgroundExitBehavior =
      ValueNotifier<VideoExitBehavior>(VideoExitBehavior.off);
  static final _pageExitBehavior =
      ValueNotifier<VideoExitBehavior>(VideoExitBehavior.off);
  static final _floatingPosition = ValueNotifier<FloatingOverlayPosition>(
    FloatingOverlayPosition.defaultPosition,
  );
  static final _backgroundPlayback = ValueNotifier<bool>(false);
  static final _autoPipOnBackground = ValueNotifier<bool>(false);
  static int _quickMuteStreak = 0;
  static bool _showedMuteVideoHint = false;

  static ValueListenable<bool> get autoPlayVideo => _autoPlayVideo;
  static ValueListenable<bool> get muteVideo => _muteVideo;
  static ValueListenable<bool> get muteLiveStream => _muteLiveStream;
  static ValueListenable<bool> get muteLivePhoto => _muteLivePhoto;

  static bool initialMutedFor({required bool isLive}) =>
      isLive ? _muteLiveStream.value : _muteVideo.value;
  static ValueListenable<String?> get preferredQuality => _preferredQuality;
  static ValueListenable<VideoSubtitleMode> get subtitleMode => _subtitleMode;
  static ValueListenable<bool> get loopVideo => _loopVideo;
  static ValueListenable<bool> get gesturesEnabled => _gesturesEnabled;
  static ValueListenable<VideoExitBehavior> get backgroundExitBehavior =>
      _backgroundExitBehavior;
  static ValueListenable<VideoExitBehavior> get pageExitBehavior =>
      _pageExitBehavior;
  static ValueListenable<FloatingOverlayPosition> get floatingPosition =>
      _floatingPosition;
  static ValueListenable<bool> get backgroundPlayback => _backgroundPlayback;
  static ValueListenable<bool> get autoPipOnBackground => _autoPipOnBackground;
  static bool get showedMuteVideoHint => _showedMuteVideoHint;

  static VideoExitBehavior? _parseExitBehavior(String? raw) => switch (raw) {
        'off' => VideoExitBehavior.off,
        'floatingWindow' => VideoExitBehavior.floatingWindow,
        'audioOnly' => VideoExitBehavior.audioOnly,
        _ => null,
      };

  static String _serializeFloatingPosition(FloatingOverlayPosition pos) =>
      '${pos.dockedLeft ? 'left' : 'right'}:${pos.verticalFraction.clamp(0.0, 1.0).toStringAsFixed(4)}';

  static FloatingOverlayPosition _parseFloatingPosition(String? raw) {
    final parts = raw?.split(':');
    if (parts == null ||
        parts.length != 2 ||
        (parts.first != 'left' && parts.first != 'right')) {
      return FloatingOverlayPosition.defaultPosition;
    }
    final fraction = double.tryParse(parts.last);
    if (fraction == null || !fraction.isFinite) {
      return FloatingOverlayPosition.defaultPosition;
    }
    return FloatingOverlayPosition(
      dockedLeft: parts.first == 'left',
      verticalFraction: fraction.clamp(0.0, 1.0),
    );
  }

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
      readBool(_muteLiveStreamKey, fallback: false),
    ]);
    final layoutRaw = await Future.wait([
      readRaw(_backgroundExitBehaviorKey),
      readRaw(_pageExitBehaviorKey),
      readRaw(_floatingPositionKey),
      readRaw(_subtitleModeKey),
      readRaw(_preferredQualityKey),
    ]);
    _muteVideo.value = boolValues[0];
    _muteLivePhoto.value = boolValues[1];
    _loopVideo.value = boolValues[2];
    _gesturesEnabled.value = boolValues[3];
    _autoPlayVideo.value = boolValues[6];
    _muteLiveStream.value = boolValues[7];

    final legacyBg = boolValues[4];
    final legacyPip = boolValues[5];
    final bgBehavior = _parseExitBehavior(layoutRaw[0]) ??
        (legacyPip
            ? VideoExitBehavior.floatingWindow
            : legacyBg
                ? VideoExitBehavior.audioOnly
                : VideoExitBehavior.off);
    _applyBackgroundExitBehavior(bgBehavior);
    _pageExitBehavior.value =
        _parseExitBehavior(layoutRaw[1]) ?? VideoExitBehavior.off;
    _floatingPosition.value = _parseFloatingPosition(layoutRaw[2]);
    _preferredQuality.value = _normalizePreferredQuality(layoutRaw[4]);
    _subtitleMode.value = switch (layoutRaw[3]) {
      'primary' => VideoSubtitleMode.primary,
      'translated' => VideoSubtitleMode.translated,
      _ => VideoSubtitleMode.off,
    };
  }

  static String? _normalizePreferredQuality(String? raw) {
    final id = raw?.trim().toLowerCase();
    if (id == null || id == 'auto' || !_validQualityId.hasMatch(id)) {
      return null;
    }
    return id;
  }

  static Future<void> setPreferredQuality(String? value) async {
    final normalized = _normalizePreferredQuality(value);
    _preferredQuality.value = normalized;
    await AppPreferencesStore.instance
        .write(_preferredQualityKey, normalized ?? '', legacy: _storage);
  }

  static Future<void> setSubtitleMode(VideoSubtitleMode value) async {
    _subtitleMode.value = value;
    await AppPreferencesStore.instance
        .write(_subtitleModeKey, value.name, legacy: _storage);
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

  static Future<void> setMuteLiveStream(bool value) async {
    await AppPreferencesStore.instance
        .write(_muteLiveStreamKey, '$value', legacy: _storage);
    _muteLiveStream.value = value;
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

  static Future<void> setFloatingPosition(FloatingOverlayPosition value) async {
    final position = FloatingOverlayPosition(
      dockedLeft: value.dockedLeft,
      verticalFraction: value.verticalFraction.isFinite
          ? value.verticalFraction.clamp(0.0, 1.0)
          : 1.0,
    );
    _floatingPosition.value = position;
    await AppPreferencesStore.instance.write(
      _floatingPositionKey,
      _serializeFloatingPosition(position),
      legacy: _storage,
    );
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
    bool muteLiveStream = false,
    bool muteLivePhoto = false,
    String? preferredQuality,
    VideoSubtitleMode subtitleMode = VideoSubtitleMode.off,
    bool loopVideo = false,
    bool gesturesEnabled = true,
    VideoExitBehavior? backgroundExitBehavior,
    VideoExitBehavior pageExitBehavior = VideoExitBehavior.off,
    FloatingOverlayPosition floatingPosition =
        FloatingOverlayPosition.defaultPosition,
    bool backgroundPlayback = false,
    bool autoPipOnBackground = false,
  }) {
    _autoPlayVideo.value = autoPlayVideo;
    _muteVideo.value = muteVideo;
    _muteLiveStream.value = muteLiveStream;
    _muteLivePhoto.value = muteLivePhoto;
    _preferredQuality.value = _normalizePreferredQuality(preferredQuality);
    _subtitleMode.value = subtitleMode;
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
    _floatingPosition.value = floatingPosition;
    _quickMuteStreak = 0;
    _showedMuteVideoHint = false;
  }
}
