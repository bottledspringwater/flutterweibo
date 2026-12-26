import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../../l10n/app_localizations.dart';
import '../feed_data.dart';
import '../media_system_control.dart';
import '../video_playback_settings.dart';
import '../video_viewer.dart';
import '../weibo_live_api.dart' show localizeWeiboMediaTitle;
import 'floating_video_recovery.dart';
import 'floating_video_session.dart';

/// Coordinates the in-app floating video player, system PiP transitions, and
/// lock-screen / notification background playback controls.
class FloatingVideoManager extends ChangeNotifier with WidgetsBindingObserver {
  FloatingVideoManager._() {
    WidgetsBinding.instance.addObserver(this);
    MediaSystemControl.ensureInitialized();
    _remoteSub = MediaSystemControl.remoteCommands.listen(_onRemoteCommand);
    MediaSystemControl.isInPictureInPicture.addListener(_onPipStateChanged);
    VideoPlaybackSettings.loopVideo.addListener(_syncLooping);
    VideoPlaybackSettings.backgroundExitBehavior
        .addListener(_onBackgroundSettingChanged);
  }

  void _onBackgroundSettingChanged() {
    syncAutoPip();
    syncNowPlaying(force: true);
  }

  void _guardPlayer(
    FloatingVideoSession target,
    Future<void> Function(VideoPlayerController controller) action,
  ) {
    unawaited(() async {
      if (!identical(_session, target)) return;
      try {
        await action(target.controller);
      } catch (_) {}
    }());
  }

  void _syncLooping() {
    final s = _session;
    if (s == null || !s.controller.value.isInitialized || s.video.isLive) {
      return;
    }
    _guardPlayer(s, (c) => c.setLooping(VideoPlaybackSettings.loopVideo.value));
  }

  static const _mediaOwnerId = 'floating';
  static final FloatingVideoManager instance = FloatingVideoManager._();

  FloatingVideoSession? _session;
  StreamSubscription<MediaRemoteCommand>? _remoteSub;
  DateTime _lastNowPlayingSync = DateTime.fromMillisecondsSinceEpoch(0);
  bool _lastSyncedPlaying = false;
  bool _pausedForNativePip = false;
  bool foreground =
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
          AppLifecycleState.resumed;
  bool _collapsed = false;
  bool _wasInPip = false;
  bool recoveringError = false;
  int recoveryGeneration = 0;
  int _hostCount = 0;
  AppLocalizations _localizations = lookupAppLocalizations(const Locale('zh'));

  void updateLocalizations(AppLocalizations strings) {
    if (_localizations.localeName == strings.localeName) return;
    _localizations = strings;
    syncNowPlaying(force: true);
  }

  /// Fires listeners; exposed for the same-package recovery extension.
  void notifyChanged() => notifyListeners();

  FloatingVideoSession? get session => _session;
  bool get isActive => _session != null;
  bool get hasHost => _hostCount > 0;

  void registerHost() => _hostCount++;

  void unregisterHost() {
    if (_hostCount > 0) _hostCount--;
  }

  void setCollapsed(bool collapsed) {
    if (_collapsed == collapsed) return;
    _collapsed = collapsed;
    syncKeepScreenOn();
  }

  void syncKeepScreenOn({bool? force}) {
    final session = _session;
    final value = session?.controller.value;
    final inPip = MediaSystemControl.isInPictureInPicture.value;
    final visible = session != null &&
        !session.audioOnly &&
        (inPip || (foreground && !_collapsed));
    final enabled = force ??
        (visible &&
            value != null &&
            value.isInitialized &&
            !value.hasError &&
            value.isPlaying);
    unawaited(MediaSystemControl.setKeepScreenOnFor(_mediaOwnerId, enabled));
  }

  void onPermanentPlaybackError() {
    _lastSyncedPlaying = false;
    syncKeepScreenOn(force: false);
    unawaited(MediaSystemControl.setAutoPip(
      enabled: false,
      owner: _mediaOwnerId,
    ));
    unawaited(MediaSystemControl.clearNowPlaying(owner: _mediaOwnerId));
  }

  void minimize(FloatingVideoSession next) {
    final prev = _session;
    _session = next;
    if (!identical(prev, next)) _collapsed = false;
    _pausedForNativePip = false;
    recoveringError = false;
    recoveryGeneration++;
    _lastNowPlayingSync = DateTime.fromMillisecondsSinceEpoch(0);
    _lastSyncedPlaying = next.controller.value.isInitialized &&
        !next.controller.value.hasError &&
        next.controller.value.isPlaying;
    if (next.controller.value.isInitialized && !next.video.isLive) {
      next.lastPosition = next.controller.value.position;
    }
    next.controller.removeListener(onControllerTick);
    next.controller.addListener(onControllerTick);
    syncKeepScreenOn();
    if (next.muted) {
      unawaited(MediaSystemControl.clearNowPlaying(owner: _mediaOwnerId));
    }
    syncAutoPip();
    syncNowPlaying(force: true);
    notifyListeners();
    if (prev != null && !identical(prev, next)) {
      _detachSession(prev);
    }
  }

  /// Transfers ownership back to a fullscreen [VideoViewer] without disposing
  /// the underlying controller or file lease.
  FloatingVideoSession? takeSession() {
    final current = _session;
    if (current == null) return null;
    _session = null;
    _collapsed = false;
    _pausedForNativePip = false;
    _lastSyncedPlaying = false;
    syncKeepScreenOn(force: false);
    recoveringError = false;
    recoveryGeneration++;
    current.controller.removeListener(onControllerTick);
    notifyListeners();
    return current;
  }

  void close() {
    final current = _session;
    if (current == null) return;
    _session = null;
    _collapsed = false;
    _pausedForNativePip = false;
    _lastSyncedPlaying = false;
    syncKeepScreenOn(force: false);
    recoveringError = false;
    recoveryGeneration++;
    unawaited(MediaSystemControl.setAutoPip(
      enabled: false,
      owner: _mediaOwnerId,
    ));
    unawaited(MediaSystemControl.clearNowPlaying(owner: _mediaOwnerId));
    notifyListeners();
    _detachSession(current);
  }

  void _detachSession(FloatingVideoSession s) {
    s.controller.removeListener(onControllerTick);
    if (s.controller.value.isPlaying) {
      unawaited(
          Future<void>.microtask(s.controller.pause).catchError((Object _) {}));
    }
    disposeAfterOverlayUpdate(() => _disposeSession(s));
  }

  void disposeAfterOverlayUpdate(Future<void> Function() dispose) {
    void release() {
      unawaited(Future<void>.sync(dispose).catchError((Object _) {}));
    }

    final binding = WidgetsBinding.instance;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (!hasHost && phase != SchedulerPhase.persistentCallbacks) {
      release();
      return;
    }
    void releaseAfterFrame() {
      binding.addPostFrameCallback((_) => release());
      binding.ensureVisualUpdate();
    }

    if (phase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => releaseAfterFrame());
    } else {
      releaseAfterFrame();
    }
  }

  Future<void> _disposeSession(FloatingVideoSession s) async {
    try {
      await s.controller.dispose();
    } catch (_) {
      // Ignore teardown races if the controller was already disposed.
    } finally {
      s.localLease?.release();
    }
  }

  bool Function() _sessionGuard(FloatingVideoSession s) {
    final player = s.controller;
    final generation = recoveryGeneration;
    return () =>
        generation == recoveryGeneration &&
        identical(_session, s) &&
        identical(player, s.controller);
  }

  Future<void> togglePlayPause() async {
    final s = _session;
    if (s == null) return;
    final player = s.controller;
    final valid = _sessionGuard(s);
    try {
      if (player.value.isPlaying) {
        await player.pause();
      } else {
        if (player.value.position >= player.value.duration &&
            player.value.duration > Duration.zero) {
          await player.seekTo(Duration.zero);
        }
        if (!valid()) return;
        await player.play();
      }
    } catch (_) {}
    if (!valid()) return;
    syncKeepScreenOn();
    syncNowPlaying(force: true);
    notifyListeners();
  }

  Future<void> toggleMute() async {
    final s = _session;
    if (s == null) return;
    final player = s.controller;
    final valid = _sessionGuard(s);
    final muted = s.muted = !s.muted;
    bool current() => valid() && s.muted == muted;
    if (muted) {
      try {
        await player.setVolume(0.0);
      } catch (_) {}
      if (!current()) return;
    }
    await syncVideoAudioMix(muted, current);
    if (!current()) return;
    if (muted) {
      unawaited(MediaSystemControl.clearNowPlaying(owner: _mediaOwnerId));
      if (VideoPlaybackSettings.backgroundExitBehavior.value ==
          VideoExitBehavior.floatingWindow) {
        syncAutoPip();
      }
    } else {
      try {
        await player.setVolume(1.0);
      } catch (_) {}
      if (!current()) return;
      syncNowPlaying(force: true);
    }
    notifyListeners();
  }

  Future<void> toggleAudioOnly() async {
    final s = _session;
    if (s == null) return;
    final player = s.controller;
    final valid = _sessionGuard(s);
    if (!s.audioOnly && s.muted) {
      if (player.value.isPlaying) {
        try {
          await player.pause();
        } catch (_) {}
      }
      if (!valid()) return;
      syncKeepScreenOn();
      syncAutoPip();
      notifyListeners();
      return;
    }
    s.audioOnly = !s.audioOnly;
    syncKeepScreenOn();
    syncAutoPip();
    syncNowPlaying(force: true);
    notifyListeners();
  }

  Future<void> seekRelative(Duration delta) async {
    final s = _session;
    if (s == null || s.video.isLive) return;
    final player = s.controller;
    final valid = _sessionGuard(s);
    final value = player.value;
    if (!value.isInitialized) return;
    final micros = (value.position + delta)
        .inMicroseconds
        .clamp(0, value.duration.inMicroseconds);
    try {
      await player.seekTo(Duration(microseconds: micros));
    } catch (_) {}
    if (!valid()) return;
    syncNowPlaying(force: true);
  }

  Future<bool> enterSystemPip() async {
    final s = _session;
    if (s == null) return false;
    final player = s.controller;
    final valid = _sessionGuard(s);
    final value = player.value;
    final size = value.size;
    final aspectW = size.width > 0 ? size.width.round() : 16;
    final aspectH = size.height > 0 ? size.height.round() : 9;
    final streamUrl = webUrl(s.video.streamUrl);
    final filePath = s.localLease?.file.path;
    final wasPlaying = value.isPlaying;
    final ok = await MediaSystemControl.enterPictureInPicture(
      streamUrl: streamUrl,
      filePath: filePath,
      headers: videoHttpHeaders(isLive: s.video.isLive),
      positionMs: value.position.inMilliseconds,
      speed: s.speed,
      muted: s.muted,
      isPlaying: wasPlaying,
      aspectWidth: aspectW,
      aspectHeight: aspectH,
      isLive: s.video.isLive,
    );
    if (!valid()) return false;
    if (ok && Platform.isIOS && wasPlaying) {
      _pausedForNativePip = true;
      _guardPlayer(s, (c) => c.pause());
    }
    return ok;
  }

  void onControllerTick() {
    syncKeepScreenOn();
    final s = _session;
    if (s == null) return;
    final value = s.controller.value;
    if (value.hasError) {
      if (recoveringError) return;
      recoveringError = true;
      final candidates =
          s.candidatesFor(s.video).map(webUrl).whereType<String>().toList();
      final currentUrl =
          candidates.isNotEmpty && s.candidateIndex < candidates.length
              ? candidates[s.candidateIndex]
              : webUrl(s.video.streamUrl);
      final classified = classifyPlaybackFailure(
        null,
        description: value.errorDescription,
        url: currentUrl,
      );
      DiagnosticLog.app.record(
        DiagnosticEvent.videoPlayback,
        DiagnosticOutcome.failed,
        target: s.video.isLive
            ? DiagnosticTarget.liveStream
            : DiagnosticTarget.video,
        stage: DiagnosticStage.runtime,
        reason: classified.reason,
        http: classified.http,
        path: currentUrl,
      );
      if (s.localSource == null &&
          s.localLease == null &&
          s.runtimeRecoveries < 1) {
        final generation = recoveryGeneration;
        unawaited(recoverFloatingSession(s, generation).catchError((Object _) {
          if (generation != recoveryGeneration || !identical(_session, s))
            return;
          recoveringError = false;
          onPermanentPlaybackError();
        }));
      } else {
        recoveringError = false;
        onPermanentPlaybackError();
      }
      return;
    }
    if (value.isInitialized && !s.video.isLive) {
      s.lastPosition = value.position;
    }
    final playing = value.isPlaying;
    final now = DateTime.now();
    if (playing != _lastSyncedPlaying) {
      _lastSyncedPlaying = playing;
      syncAutoPip();
      syncNowPlaying(force: true);
    } else if (now.difference(_lastNowPlayingSync).inMilliseconds >= 1000) {
      syncNowPlaying(force: true);
    }
  }

  void syncAutoPip() {
    final s = _session;
    if (s == null) return;
    final value = s.controller.value;
    if (value.hasError) return;
    final size = value.size;
    unawaited(MediaSystemControl.setAutoPip(
      enabled: VideoPlaybackSettings.backgroundExitBehavior.value ==
          VideoExitBehavior.floatingWindow,
      aspectWidth: size.width > 0 ? size.width.round() : 16,
      aspectHeight: size.height > 0 ? size.height.round() : 9,
      isLive: s.video.isLive,
      isPlaying: value.isPlaying,
      owner: _mediaOwnerId,
    ));
  }

  void syncNowPlaying({bool force = false}) {
    final s = _session;
    if (s == null || s.muted) return;
    final value = s.controller.value;
    if (!value.isInitialized || value.hasError) return;
    _lastNowPlayingSync = DateTime.now();
    _lastSyncedPlaying = value.isPlaying;
    final localizedTitle =
        localizeWeiboMediaTitle(s.video.title, _localizations);
    unawaited(MediaSystemControl.updateNowPlaying(
      title: localizedTitle.isNotEmpty ? localizedTitle : 'FlutterWeibo',
      isPlaying: value.isPlaying,
      position: value.position,
      duration: value.duration,
      speed: s.video.isLive ? 1.0 : s.speed,
      backgroundAllowed: VideoPlaybackSettings.backgroundExitBehavior.value ==
          VideoExitBehavior.audioOnly,
      isLive: s.video.isLive,
      owner: _mediaOwnerId,
    ));
  }

  void _onPipStateChanged() {
    final inPip = MediaSystemControl.isInPictureInPicture.value;
    final s = _session;
    if (_wasInPip &&
        !inPip &&
        !foreground &&
        s != null &&
        VideoPlaybackSettings.backgroundExitBehavior.value ==
            VideoExitBehavior.floatingWindow &&
        s.controller.value.isPlaying) {
      _guardPlayer(s, (c) => c.pause());
    }
    _wasInPip = inPip;
    syncKeepScreenOn();
    notifyListeners();
  }

  void _onRemoteCommand(MediaRemoteCommand command) {
    final s = _session;
    if (s == null) return;
    switch (command.action) {
      case MediaRemoteAction.play:
        _guardPlayer(s, (c) => c.play());
      case MediaRemoteAction.pause:
        _guardPlayer(s, (c) => c.pause());
      case MediaRemoteAction.togglePlayPause:
        unawaited(togglePlayPause());
      case MediaRemoteAction.seekForward:
        if (!s.video.isLive) {
          unawaited(seekRelative(const Duration(seconds: 10)));
        }
      case MediaRemoteAction.seekBackward:
        if (!s.video.isLive) {
          unawaited(seekRelative(const Duration(seconds: -10)));
        }
      case MediaRemoteAction.stop:
        close();
      case MediaRemoteAction.pipRestored:
        if (_pausedForNativePip) {
          _pausedForNativePip = false;
          if (!s.video.isLive) {
            if (command.positionMs case final ms? when ms >= 0) {
              _guardPlayer(s, (c) => c.seekTo(Duration(milliseconds: ms)));
            }
          }
          if (command.isPlaying == true) {
            _guardPlayer(s, (c) => c.play());
          }
        }
    }
  }

  bool get allowsBackgroundPlayback {
    if (MediaSystemControl.isInPictureInPicture.value) return true;
    final s = _session;
    if (s != null && s.audioOnly && s.muted) return false;
    return switch (VideoPlaybackSettings.backgroundExitBehavior.value) {
      VideoExitBehavior.off => false,
      VideoExitBehavior.floatingWindow => true,
      VideoExitBehavior.audioOnly => !(s?.muted ?? false),
    };
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground) {
      unawaited(MediaSystemControl.resyncKeepScreenOn());
    }
    syncKeepScreenOn();
    final s = _session;
    if (s == null) return;
    if (!foreground &&
        !allowsBackgroundPlayback &&
        s.controller.value.isPlaying) {
      _guardPlayer(s, (c) => c.pause());
    }
  }

  @override
  void dispose() {
    close();
    syncKeepScreenOn(force: false);
    unawaited(_remoteSub?.cancel().catchError((Object _) {}));
    _remoteSub = null;
    MediaSystemControl.isInPictureInPicture.removeListener(_onPipStateChanged);
    VideoPlaybackSettings.loopVideo.removeListener(_syncLooping);
    VideoPlaybackSettings.backgroundExitBehavior
        .removeListener(_onBackgroundSettingChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
