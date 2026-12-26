import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    show VideoPlayerPlatform;

import '../diagnostics/diagnostic_log.dart';
import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/media_cache.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import '../ui/app_ui.dart';
import 'live_stream_badge.dart';
import 'feed_data.dart';
import 'media_system_control.dart';
import 'media_viewer_surface.dart';
import 'video_playback_settings.dart';
import 'video_viewer.dart';
import 'weibo_live_api.dart' show localizeWeiboMediaTitle;

/// Update the plugin default as well as the existing native players.
Future<void> syncVideoAudioMix(bool mix, bool Function() current) async {
  try {
    await VideoPlayerPlatform.instance.setMixWithOthers(mix);
  } catch (_) {
    // Some platforms only implement the app's media channel.
  }
  if (current()) await MediaSystemControl.setAudioMixWithOthers(mix);
}

/// Holds a live [VideoPlayerController] handed off between fullscreen
/// [MediaVideoPlayback] and the in-app floating mini-player without rebuffering.
class FloatingVideoSession {
  FloatingVideoSession({
    required this.video,
    required this.controller,
    this.localLease,
    this.localSource,
    this.onSaveLocal,
    this.refresh,
    this.onOpenWebFallback,
    this.speed = 1.0,
    this.muted = false,
    this.audioOnly = false,
    this.mediaOwner,
    this.mediaGeneration,
    this.qualityId,
    this.subtitleMode = VideoSubtitleMode.off,
    this.candidateIndex = 0,
    this.runtimeRecoveries = 0,
    this.lastPosition = Duration.zero,
  });

  PostVideo video;
  VideoPlayerController controller;
  MediaFileLease? localLease;
  final Future<MediaFileLease?> Function(bool Function())? localSource;
  final Future<void> Function(BuildContext)? onSaveLocal;
  final Future<PostVideo?> Function()? refresh;
  final Future<void> Function(BuildContext)? onOpenWebFallback;
  double speed;
  bool muted;
  bool audioOnly;
  final String? mediaOwner;
  final int? mediaGeneration;
  String? qualityId;
  final VideoSubtitleMode subtitleMode;
  List<String> candidatesFor(PostVideo source) =>
      source.qualities.where((q) => q.id == qualityId).firstOrNull?.urls ??
      source.effectiveStreamCandidates;
  int candidateIndex;
  int runtimeRecoveries;
  Duration lastPosition;
}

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
    _syncAutoPip();
    _syncNowPlaying(force: true);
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
  bool _foreground =
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
          AppLifecycleState.resumed;
  bool _collapsed = false;
  bool _wasInPip = false;
  bool _recoveringError = false;
  int _recoveryGeneration = 0;
  int _hostCount = 0;
  AppLocalizations _localizations = lookupAppLocalizations(const Locale('zh'));

  void updateLocalizations(AppLocalizations strings) {
    if (_localizations.localeName == strings.localeName) return;
    _localizations = strings;
    _syncNowPlaying(force: true);
  }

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
    _syncKeepScreenOn();
  }

  void _syncKeepScreenOn({bool? force}) {
    final session = _session;
    final value = session?.controller.value;
    final inPip = MediaSystemControl.isInPictureInPicture.value;
    final visible = session != null &&
        !session.audioOnly &&
        (inPip || (_foreground && !_collapsed));
    final enabled = force ??
        (visible &&
            value != null &&
            value.isInitialized &&
            !value.hasError &&
            value.isPlaying);
    unawaited(MediaSystemControl.setKeepScreenOnFor(_mediaOwnerId, enabled));
  }

  void _onPermanentPlaybackError() {
    _lastSyncedPlaying = false;
    _syncKeepScreenOn(force: false);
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
    _recoveringError = false;
    _recoveryGeneration++;
    _lastNowPlayingSync = DateTime.fromMillisecondsSinceEpoch(0);
    _lastSyncedPlaying = next.controller.value.isInitialized &&
        !next.controller.value.hasError &&
        next.controller.value.isPlaying;
    if (next.controller.value.isInitialized && !next.video.isLive) {
      next.lastPosition = next.controller.value.position;
    }
    next.controller.removeListener(_onControllerTick);
    next.controller.addListener(_onControllerTick);
    _syncKeepScreenOn();
    if (next.muted) {
      unawaited(MediaSystemControl.clearNowPlaying(owner: _mediaOwnerId));
    }
    _syncAutoPip();
    _syncNowPlaying(force: true);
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
    _syncKeepScreenOn(force: false);
    _recoveringError = false;
    _recoveryGeneration++;
    current.controller.removeListener(_onControllerTick);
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
    _syncKeepScreenOn(force: false);
    _recoveringError = false;
    _recoveryGeneration++;
    unawaited(MediaSystemControl.setAutoPip(
      enabled: false,
      owner: _mediaOwnerId,
    ));
    unawaited(MediaSystemControl.clearNowPlaying(owner: _mediaOwnerId));
    notifyListeners();
    _detachSession(current);
  }

  void _detachSession(FloatingVideoSession s) {
    s.controller.removeListener(_onControllerTick);
    if (s.controller.value.isPlaying) {
      unawaited(
          Future<void>.microtask(s.controller.pause).catchError((Object _) {}));
    }
    _disposeAfterOverlayUpdate(() => _disposeSession(s));
  }

  void _disposeAfterOverlayUpdate(Future<void> Function() dispose) {
    final binding = WidgetsBinding.instance;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (!hasHost && phase != SchedulerPhase.persistentCallbacks) {
      unawaited(dispose());
      return;
    }
    void releaseAfterFrame() {
      binding.addPostFrameCallback((_) => unawaited(dispose()));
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

  Future<void> togglePlayPause() async {
    final s = _session;
    if (s == null) return;
    try {
      if (s.controller.value.isPlaying) {
        await s.controller.pause();
      } else {
        if (s.controller.value.position >= s.controller.value.duration &&
            s.controller.value.duration > Duration.zero) {
          await s.controller.seekTo(Duration.zero);
        }
        await s.controller.play();
      }
    } catch (_) {}
    _syncKeepScreenOn();
    _syncNowPlaying(force: true);
    notifyListeners();
  }

  Future<void> toggleMute() async {
    final s = _session;
    if (s == null) return;
    final muted = s.muted = !s.muted;
    bool current() => identical(_session, s) && s.muted == muted;
    if (muted) {
      try {
        await s.controller.setVolume(0.0);
      } catch (_) {}
      if (!current()) return;
    }
    await syncVideoAudioMix(muted, current);
    if (!current()) return;
    if (muted) {
      unawaited(MediaSystemControl.clearNowPlaying(owner: _mediaOwnerId));
      if (VideoPlaybackSettings.backgroundExitBehavior.value ==
          VideoExitBehavior.floatingWindow) {
        _syncAutoPip();
      }
    } else {
      try {
        await s.controller.setVolume(1.0);
      } catch (_) {}
      if (!current()) return;
      _syncNowPlaying(force: true);
    }
    notifyListeners();
  }

  Future<void> toggleAudioOnly() async {
    final s = _session;
    if (s == null) return;
    if (!s.audioOnly && s.muted) {
      if (s.controller.value.isPlaying) {
        try {
          await s.controller.pause();
        } catch (_) {}
      }
      _syncKeepScreenOn();
      _syncAutoPip();
      notifyListeners();
      return;
    }
    s.audioOnly = !s.audioOnly;
    _syncKeepScreenOn();
    _syncAutoPip();
    _syncNowPlaying(force: true);
    notifyListeners();
  }

  Future<void> seekRelative(Duration delta) async {
    final s = _session;
    if (s == null || s.video.isLive) return;
    final value = s.controller.value;
    if (!value.isInitialized) return;
    final micros = (value.position + delta)
        .inMicroseconds
        .clamp(0, value.duration.inMicroseconds);
    try {
      await s.controller.seekTo(Duration(microseconds: micros));
    } catch (_) {}
    _syncNowPlaying(force: true);
  }

  Future<bool> enterSystemPip() async {
    final s = _session;
    if (s == null) return false;
    final value = s.controller.value;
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
    if (ok && Platform.isIOS && wasPlaying) {
      _pausedForNativePip = true;
      unawaited(s.controller.pause());
    }
    return ok;
  }

  void _onControllerTick() {
    _syncKeepScreenOn();
    final s = _session;
    if (s == null) return;
    final value = s.controller.value;
    if (value.hasError) {
      if (_recoveringError) return;
      _recoveringError = true;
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
        unawaited(_recoverFloatingSession(s, _recoveryGeneration));
      } else {
        _recoveringError = false;
        _onPermanentPlaybackError();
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
      _syncAutoPip();
      _syncNowPlaying(force: true);
    } else if (now.difference(_lastNowPlayingSync).inMilliseconds >= 1000) {
      _syncNowPlaying(force: true);
    }
  }

  Future<void> _recoverFloatingSession(
    FloatingVideoSession s,
    int generation,
  ) async {
    s.runtimeRecoveries++;
    final resumePosition = s.video.isLive
        ? null
        : (s.lastPosition > Duration.zero
            ? s.lastPosition
            : s.controller.value.position);
    var nextVideo = s.video;
    var candidates =
        s.candidatesFor(nextVideo).map(webUrl).whereType<String>().toList();
    var nextIndex = s.candidateIndex + 1;
    String? nextUrl =
        nextIndex < candidates.length ? candidates[nextIndex] : null;
    if (nextUrl == null && s.refresh != null) {
      try {
        final fresh = await s.refresh!();
        if (!identical(_session, s) || generation != _recoveryGeneration) {
          return;
        }
        if (fresh != null &&
            fresh.effectiveStreamCandidates.any((u) => webUrl(u) != null)) {
          nextVideo = fresh.withFallback(s.video);
          candidates = s
              .candidatesFor(nextVideo)
              .map(webUrl)
              .whereType<String>()
              .toList();
          nextIndex = 0;
          nextUrl = candidates.firstOrNull;
        }
      } catch (_) {
        if (!identical(_session, s) || generation != _recoveryGeneration) {
          return;
        }
      }
    }
    if (nextUrl == null && s.qualityId != null) {
      s.qualityId = null;
      nextIndex = 0;
      nextUrl = nextVideo.effectiveStreamCandidates
          .map(webUrl)
          .whereType<String>()
          .firstOrNull;
    }
    if (nextUrl == null) {
      _recoveringError = false;
      _onPermanentPlaybackError();
      notifyListeners();
      return;
    }

    final options = VideoPlayerOptions(
      mixWithOthers: s.muted,
      allowBackgroundPlayback: true,
      preventsDisplaySleepDuringVideoPlayback: false,
    );
    final replacement = VideoPlayerController.networkUrl(
      Uri.parse(nextUrl),
      httpHeaders: videoHttpHeaders(isLive: nextVideo.isLive),
      formatHint: isHlsUrl(nextUrl) ? VideoFormat.hls : null,
      videoPlayerOptions: options,
    );
    try {
      await replacement.initialize().timeout(const Duration(seconds: 20));
      if (!identical(_session, s) || generation != _recoveryGeneration) {
        unawaited(replacement.dispose().catchError((Object _) {}));
        return;
      }
      if (!nextVideo.isLive) {
        await replacement.setLooping(VideoPlaybackSettings.loopVideo.value);
        await replacement.setPlaybackSpeed(s.speed);
        if (resumePosition != null && resumePosition > Duration.zero) {
          final dur = replacement.value.duration;
          final target = dur > Duration.zero && resumePosition > dur
              ? dur
              : resumePosition;
          await replacement.seekTo(target);
        }
      }
      await replacement.setVolume(s.muted ? 0.0 : 1.0);
      if (s.muted &&
          identical(_session, s) &&
          generation == _recoveryGeneration) {
        await MediaSystemControl.setAudioMixWithOthers(true);
      }
      if (identical(_session, s) &&
          generation == _recoveryGeneration &&
          (_foreground || _allowsBackgroundPlayback)) {
        await replacement.play();
        if (!_foreground && !_allowsBackgroundPlayback) {
          await replacement.pause();
        }
      }
      if (!identical(_session, s) || generation != _recoveryGeneration) {
        unawaited(replacement.dispose().catchError((Object _) {}));
        return;
      }
      final old = s.controller;
      old.removeListener(_onControllerTick);
      s.video = nextVideo;
      s.controller = replacement;
      s.candidateIndex = nextIndex;
      replacement.addListener(_onControllerTick);
      _syncKeepScreenOn();
      _recoveringError = false;
      _syncAutoPip();
      _syncNowPlaying(force: true);
      notifyListeners();
      _disposeAfterOverlayUpdate(() => old.dispose().catchError((Object _) {}));
    } catch (error) {
      unawaited(replacement.dispose().catchError((Object _) {}));
      if (identical(_session, s) && generation == _recoveryGeneration) {
        _recoveringError = false;
        final classified = classifyPlaybackFailure(error, url: nextUrl);
        DiagnosticLog.app.record(
          DiagnosticEvent.videoPlayback,
          error is TimeoutException
              ? DiagnosticOutcome.timedOut
              : DiagnosticOutcome.failed,
          target: nextVideo.isLive
              ? DiagnosticTarget.liveStream
              : DiagnosticTarget.video,
          stage: DiagnosticStage.runtime,
          reason: classified.reason,
          errorType:
              DiagnosticLog.sanitizeErrorType(error.runtimeType.toString()),
          http: classified.http,
          path: nextUrl,
        );
        _onPermanentPlaybackError();
        notifyListeners();
      }
    }
  }

  void _syncAutoPip() {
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

  void _syncNowPlaying({bool force = false}) {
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
        !_foreground &&
        s != null &&
        VideoPlaybackSettings.backgroundExitBehavior.value ==
            VideoExitBehavior.floatingWindow &&
        s.controller.value.isPlaying) {
      _guardPlayer(s, (c) => c.pause());
    }
    _wasInPip = inPip;
    _syncKeepScreenOn();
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

  bool get _allowsBackgroundPlayback {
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
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(MediaSystemControl.resyncKeepScreenOn());
    }
    _syncKeepScreenOn();
    final s = _session;
    if (s == null) return;
    if (!_foreground &&
        !_allowsBackgroundPlayback &&
        s.controller.value.isPlaying) {
      _guardPlayer(s, (c) => c.pause());
    }
  }

  @override
  void dispose() {
    close();
    _syncKeepScreenOn(force: false);
    _remoteSub?.cancel();
    MediaSystemControl.isInPictureInPicture.removeListener(_onPipStateChanged);
    VideoPlaybackSettings.loopVideo.removeListener(_syncLooping);
    VideoPlaybackSettings.backgroundExitBehavior
        .removeListener(_onBackgroundSettingChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

/// Root overlay host that renders the draggable in-app floating video window
/// (or full-surface system PiP canvas when Android enters PiP from the mini-player).
class FloatingVideoHost extends StatefulWidget {
  const FloatingVideoHost({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<FloatingVideoHost> createState() => _FloatingVideoHostState();
}

class _FloatingVideoHostState extends State<FloatingVideoHost> {
  static const _cardWidth = 204.0;
  static const _audioWidth = 228.0;
  static const _audioHeight = 58.0;
  static const _collapsedWidth = 42.0;
  static const _collapsedHeight = 48.0;
  static const _edgeMargin = 12.0;

  final _videoSurfaceKey = GlobalKey();
  Offset? _dragOffset;
  bool _collapsed = false;
  FloatingVideoSession? _lastSession;
  bool _showControls = true;
  bool _changeScheduled = false;
  Timer? _hideTimer;
  ReadingStore? _mediaStore;

  @override
  void initState() {
    super.initState();
    FloatingVideoManager.instance.registerHost();
    FloatingVideoManager.instance.addListener(_changed);
    _lastSession = FloatingVideoManager.instance.session;
    FloatingVideoManager.instance.setCollapsed(false);
    MediaSystemControl.isInPictureInPicture.addListener(_changed);
    VideoPlaybackSettings.floatingPosition.addListener(_changed);
    _scheduleHideIfVideo();
  }

  void _scheduleHideIfVideo() {
    final session = FloatingVideoManager.instance.session;
    if (session != null && !session.audioOnly) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    FloatingVideoManager.instance.updateLocalizations(strings);
    final store = ReadingScope.of(context);
    if (_mediaStore != store) {
      _mediaStore?.owner.removeListener(_closeStaleSession);
      _mediaStore?.cacheRevision.removeListener(_closeStaleSession);
      _mediaStore = store;
      store?.owner.addListener(_closeStaleSession);
      store?.cacheRevision.addListener(_closeStaleSession);
    }
    _closeStaleSession();
  }

  bool _closeStaleSession() {
    final manager = FloatingVideoManager.instance;
    final session = manager.session;
    if (session == null ||
        (session.mediaOwner == _mediaStore?.owner.value &&
            session.mediaGeneration == _mediaStore?.generation)) {
      return false;
    }
    manager.close();
    return true;
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _mediaStore?.owner.removeListener(_closeStaleSession);
    _mediaStore?.cacheRevision.removeListener(_closeStaleSession);
    FloatingVideoManager.instance.unregisterHost();
    FloatingVideoManager.instance.removeListener(_changed);
    MediaSystemControl.isInPictureInPicture.removeListener(_changed);
    VideoPlaybackSettings.floatingPosition.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted || _closeStaleSession()) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_changeScheduled) return;
      _changeScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _changeScheduled = false;
        _changed();
      });
      return;
    }
    setState(() {
      final session = FloatingVideoManager.instance.session;
      if (!identical(session, _lastSession)) {
        _lastSession = session;
        _collapsed = false;
        FloatingVideoManager.instance.setCollapsed(false);
        _dragOffset = null;
        _showControls = true;
        _scheduleHideIfVideo();
      }
    });
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _showControls) setState(() => _showControls = false);
    });
  }

  void _collapse() {
    _hideTimer?.cancel();
    FloatingVideoManager.instance.setCollapsed(true);
    setState(() => _collapsed = true);
  }

  void _unfold() {
    FloatingVideoManager.instance.setCollapsed(false);
    setState(() {
      _collapsed = false;
      _showControls = true;
    });
    _scheduleHideIfVideo();
  }

  void _onVideoTap() {
    if (_showControls) {
      _expandFullscreen();
    } else {
      setState(() => _showControls = true);
      _scheduleHide();
    }
  }

  void _expandFullscreen() {
    final nav = widget.navigatorKey.currentState;
    if (nav == null || _closeStaleSession()) return;
    final session = FloatingVideoManager.instance.takeSession();
    if (session == null) return;
    nav.push<void>(
      MediaViewerRoute<void>(
        builder: (_) => VideoViewer(
          video: session.video,
          refresh: session.refresh,
          onOpenWebFallback: session.onOpenWebFallback,
          initialSession: session,
        ),
      ),
    );
  }

  BoxDecoration _decoration(
    BorderRadius borderRadius, {
    bool translucent = true,
  }) =>
      BoxDecoration(
        color: translucent ? Colors.black.withValues(alpha: .88) : Colors.black,
        borderRadius: borderRadius,
        border: Border.all(
          color: Colors.white.withValues(alpha: .22),
          width: .8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .42),
            blurRadius: translucent ? 16 : 18,
            offset: const Offset(0, 6),
          ),
        ],
      );

  Widget _dragTarget({
    required Rect bounds,
    required Size screenSize,
    required Size activeSize,
    required Offset pos,
    required String label,
    required VoidCallback onTap,
    required Widget child,
  }) {
    void finishDrag() {
      final endPos = _dragOffset ?? pos;
      final snapLeft = endPos.dx + activeSize.width / 2 < screenSize.width / 2;
      final verticalFraction = bounds.height > 0
          ? ((endPos.dy - bounds.top) / bounds.height).clamp(0.0, 1.0)
          : 1.0;
      setState(() => _dragOffset = null);
      unawaited(VideoPlaybackSettings.setFloatingPosition(
        FloatingOverlayPosition(
          dockedLeft: snapLeft,
          verticalFraction: verticalFraction,
        ),
      ));
    }

    return Positioned(
      left: pos.dx,
      top: pos.dy,
      width: activeSize.width,
      height: activeSize.height,
      child: Semantics(
        label: label,
        button: true,
        explicitChildNodes: true,
        child: GestureDetector(
          key: _collapsed
              ? const ValueKey('floating-collapsed-handle')
              : const ValueKey('floating-video-window'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onPanStart: (_) => _dragOffset = pos,
          onPanUpdate: (details) {
            final next = (_dragOffset ?? pos) + details.delta;
            setState(() {
              _dragOffset = Offset(
                next.dx.clamp(bounds.left, bounds.right),
                next.dy.clamp(bounds.top, bounds.bottom),
              );
            });
          },
          onPanEnd: (_) => finishDrag(),
          onPanCancel: finishDrag,
          child: child,
        ),
      ),
    );
  }

  Widget _collapseButton(AppLocalizations strings, bool dockedLeft) =>
      _MiniIconButton(
        key: const ValueKey('floating-collapse-button'),
        tooltip: strings.videoCollapseFloating,
        icon: dockedLeft
            ? Icons.chevron_left_rounded
            : Icons.chevron_right_rounded,
        onPressed: _collapse,
      );

  Widget _playPauseButton(
    BuildContext context,
    VideoPlayerValue value, {
    VoidCallback? onPress,
  }) =>
      _MiniIconButton(
        tooltip: ui(context, value.isPlaying ? Copy.pause : Copy.play),
        icon: value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
        onPressed: () {
          onPress?.call();
          unawaited(FloatingVideoManager.instance.togglePlayPause());
        },
      );

  Widget _collapsedHandle(FloatingVideoSession session, bool dockedLeft) {
    const radius = Radius.circular(24);
    return DecoratedBox(
      decoration: _decoration(
        dockedLeft
            ? const BorderRadius.horizontal(right: radius)
            : const BorderRadius.horizontal(left: radius),
      ),
      child: ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: session.controller,
        builder: (context, value, _) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (session.audioOnly)
              Icon(
                Icons.headphones_rounded,
                size: 14,
                color: session.video.isLive ? Colors.redAccent : Colors.white,
              )
            else if (session.video.isLive)
              const SizedBox.square(
                dimension: 7,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.redAccent,
                    shape: BoxShape.circle,
                  ),
                ),
              )
            else
              Icon(
                value.isPlaying
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
                size: 14,
                color: Colors.white,
              ),
            Icon(
              dockedLeft
                  ? Icons.chevron_right_rounded
                  : Icons.chevron_left_rounded,
              size: 16,
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }

  Widget _audioPill(
    FloatingVideoSession session,
    AppLocalizations strings,
    bool dockedLeft,
  ) {
    final localizedTitle =
        localizeWeiboMediaTitle(session.video.title, strings);
    return Material(
      color: Colors.transparent,
      child: DecoratedBox(
        key: const ValueKey('floating-audio-pill'),
        decoration: _decoration(BorderRadius.circular(29)),
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: session.controller,
          builder: (context, value, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                _collapseButton(strings, dockedLeft),
                const SizedBox(width: 6),
                Icon(
                  Icons.headphones_rounded,
                  color: session.video.isLive ? Colors.redAccent : Colors.white,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SafeEmojiText(
                    localizedTitle.isNotEmpty
                        ? localizedTitle
                        : strings.videoAudioOnly,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _playPauseButton(context, value),
                const SizedBox(width: 4),
                _MiniIconButton(
                  tooltip: strings.videoCloseFloating,
                  icon: Icons.close_rounded,
                  onPressed: FloatingVideoManager.instance.close,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _videoWindow(
    FloatingVideoSession session,
    AppLocalizations strings,
    bool dockedLeft,
  ) =>
      DecoratedBox(
        decoration: _decoration(
          BorderRadius.circular(14),
          translucent: false,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13.2),
          child: ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: session.controller,
            builder: (context, value, _) => Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: AspectRatio(
                    aspectRatio:
                        value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                    child:
                        VideoPlayer(session.controller, key: _videoSurfaceKey),
                  ),
                ),
                if (session.video.isLive && !_showControls)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: IgnorePointer(
                      child: LiveStreamBadge(
                          label: strings.liveStatusLive, compact: true),
                    ),
                  ),
                if (_showControls)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: .65),
                          Colors.transparent,
                          Colors.black.withValues(alpha: .72),
                        ],
                        stops: const [0, .48, 1],
                      ),
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          top: 6,
                          left: 6,
                          right: 6,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _collapseButton(strings, dockedLeft),
                              _MiniIconButton(
                                tooltip: strings.videoCloseFloating,
                                icon: Icons.close_rounded,
                                onPressed: FloatingVideoManager.instance.close,
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          bottom: 8,
                          left: 6,
                          right: 6,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _playPauseButton(context, value,
                                  onPress: _scheduleHide),
                              _MiniIconButton(
                                tooltip: session.muted
                                    ? strings.videoUnmute
                                    : strings.videoMute,
                                icon: session.muted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                onPressed: () {
                                  _scheduleHide();
                                  unawaited(FloatingVideoManager.instance
                                      .toggleMute());
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!session.video.isLive)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      minHeight: 2.5,
                      value: value.duration.inMilliseconds > 0
                          ? (value.position.inMilliseconds /
                                  value.duration.inMilliseconds)
                              .clamp(0.0, 1.0)
                          : null,
                      backgroundColor: Colors.white24,
                      valueColor:
                          const AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );

  Widget _floatingOverlay(BuildContext context, FloatingVideoSession session) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final pad = media.padding;
    final saved = VideoPlaybackSettings.floatingPosition.value;
    final playerAspect = session.controller.value.aspectRatio;
    final aspect = playerAspect > 0 ? playerAspect : 16 / 9;
    final activeWidth = _collapsed
        ? _collapsedWidth
        : (session.audioOnly ? _audioWidth : _cardWidth);
    final activeHeight = _collapsed
        ? _collapsedHeight
        : (session.audioOnly
            ? _audioHeight
            : (_cardWidth / aspect).clamp(116.0, 220.0));
    final minX = _collapsed ? 0.0 : _edgeMargin;
    final maxX = (size.width - activeWidth - minX).clamp(minX, double.infinity);
    final minY = pad.top + 56;
    final maxY = (size.height - pad.bottom - activeHeight - 76)
        .clamp(minY, double.infinity);
    final dockedX = saved.dockedLeft ? minX : maxX;
    final dockedY =
        (minY + (maxY - minY) * saved.verticalFraction).clamp(minY, maxY);
    final dragOffset = _dragOffset;
    final pos = dragOffset == null
        ? Offset(dockedX, dockedY)
        : Offset(
            dragOffset.dx.clamp(minX, maxX), dragOffset.dy.clamp(minY, maxY));
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));

    return _dragTarget(
      bounds: Rect.fromLTRB(minX, minY, maxX, maxY),
      screenSize: size,
      activeSize: Size(activeWidth, activeHeight),
      pos: pos,
      label: _collapsed
          ? strings.videoUnfoldFloating
          : strings.videoExpandFullscreen,
      onTap: _collapsed
          ? _unfold
          : (session.audioOnly ? _expandFullscreen : _onVideoTap),
      child: _collapsed
          ? _collapsedHandle(session, saved.dockedLeft)
          : session.audioOnly
              ? _audioPill(session, strings, saved.dockedLeft)
              : _videoWindow(session, strings, saved.dockedLeft),
    );
  }

  Widget _systemPipOverlay(FloatingVideoSession session) => Positioned.fill(
        key: const ValueKey('floating-video-pip-overlay'),
        child: Material(
          color: Colors.black,
          child: Center(
            child: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: session.controller,
              builder: (_, value, __) => AspectRatio(
                aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                child: VideoPlayer(session.controller),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final session = FloatingVideoManager.instance.session;
    final systemPip =
        MediaSystemControl.isInPictureInPicture.value && Platform.isAndroid;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (session != null)
          if (systemPip)
            _systemPipOverlay(session)
          else ...[
            _floatingOverlay(context, session),
            if (_collapsed && !session.audioOnly)
              Positioned(
                left: 0,
                top: 0,
                child: Offstage(
                  offstage: true,
                  child: SizedBox(
                    width: 1,
                    height: 1,
                    child:
                        VideoPlayer(session.controller, key: _videoSurfaceKey),
                  ),
                ),
              ),
          ],
      ],
    );
  }
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        label: tooltip,
        button: true,
        child: AppPressable(
          borderRadius: BorderRadius.circular(999),
          haptic: true,
          onPressed: onPressed,
          child: SizedBox.square(
              dimension: 40,
              child: Center(
                  child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .52),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: Colors.white, size: 16),
              ))),
        ),
      );
}
