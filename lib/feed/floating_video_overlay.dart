import 'dart:async';
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../diagnostics/diagnostic_log.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/media_cache.dart';
import '../ui/app_ui.dart';
import 'feed_data.dart';
import 'media_system_control.dart';
import 'media_viewer_surface.dart';
import 'video_playback_settings.dart';
import 'video_viewer.dart';

/// Holds a live [VideoPlayerController] handed off between fullscreen
/// [MediaVideoPlayback] and the in-app floating mini-player without rebuffering.
class FloatingVideoSession {
  FloatingVideoSession({
    required this.video,
    required this.controller,
    this.localLease,
    this.refresh,
    this.onOpenWebFallback,
    this.speed = 1.0,
    this.muted = false,
    this.audioOnly = false,
    this.mediaOwner,
    this.mediaGeneration,
    this.candidateIndex = 0,
    this.runtimeRecoveries = 0,
    this.lastPosition = Duration.zero,
  });

  PostVideo video;
  VideoPlayerController controller;
  MediaFileLease? localLease;
  final Future<PostVideo?> Function()? refresh;
  final Future<void> Function(BuildContext)? onOpenWebFallback;
  double speed;
  bool muted;
  bool audioOnly;
  final String? mediaOwner;
  final int? mediaGeneration;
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
    VideoPlaybackSettings.backgroundPlayback.addListener(_syncNowPlaying);
    VideoPlaybackSettings.autoPipOnBackground.addListener(_syncAutoPip);
  }

  void _syncLooping() {
    final s = _session;
    if (s == null || !s.controller.value.isInitialized || s.video.isLive) {
      return;
    }
    unawaited(
        s.controller.setLooping(VideoPlaybackSettings.loopVideo.value));
  }

  static final FloatingVideoManager instance = FloatingVideoManager._();

  FloatingVideoSession? _session;
  StreamSubscription<MediaRemoteCommand>? _remoteSub;
  DateTime _lastNowPlayingSync = DateTime.fromMillisecondsSinceEpoch(0);
  bool _lastSyncedPlaying = false;
  bool _pausedForNativePip = false;
  bool _recoveringError = false;
  int _recoveryGeneration = 0;

  FloatingVideoSession? get session => _session;
  bool get isActive => _session != null;

  void minimize(FloatingVideoSession next) {
    final prev = _session;
    if (prev != null && !identical(prev, next)) {
      _detachSession(prev, disposeController: true);
    }
    _session = next;
    _pausedForNativePip = false;
    _recoveringError = false;
    _recoveryGeneration++;
    if (next.controller.value.isInitialized && !next.video.isLive) {
      next.lastPosition = next.controller.value.position;
    }
    next.controller.addListener(_onControllerTick);
    _syncAutoPip();
    _syncNowPlaying(force: true);
    notifyListeners();
  }

  /// Transfers ownership back to a fullscreen [VideoViewer] without disposing
  /// the underlying controller or file lease.
  FloatingVideoSession? takeSession() {
    final current = _session;
    if (current == null) return null;
    _session = null;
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
    _recoveringError = false;
    _recoveryGeneration++;
    _detachSession(current, disposeController: true);
    unawaited(MediaSystemControl.setAutoPip(enabled: false));
    unawaited(MediaSystemControl.clearNowPlaying());
    notifyListeners();
  }

  void _detachSession(FloatingVideoSession s, {required bool disposeController}) {
    s.controller.removeListener(_onControllerTick);
    if (disposeController) {
      unawaited(_disposeSession(s));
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
    _syncNowPlaying(force: true);
    notifyListeners();
  }

  Future<void> toggleMute() async {
    final s = _session;
    if (s == null) return;
    s.muted = !s.muted;
    try {
      await s.controller.setVolume(s.muted ? 0.0 : 1.0);
    } catch (_) {}
    unawaited(MediaSystemControl.setAudioMixWithOthers(s.muted));
    if (s.muted) {
      unawaited(MediaSystemControl.clearNowPlaying());
    } else {
      _syncNowPlaying(force: true);
    }
    notifyListeners();
  }

  Future<void> toggleAudioOnly() async {
    final s = _session;
    if (s == null) return;
    s.audioOnly = !s.audioOnly;
    if (s.audioOnly && s.muted) {
      s.muted = false;
      try {
        await s.controller.setVolume(1.0);
      } catch (_) {}
      unawaited(MediaSystemControl.setAudioMixWithOthers(false));
    }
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
    final s = _session;
    if (s == null) return;
    final value = s.controller.value;
    if (value.hasError) {
      if (_recoveringError) return;
      _recoveringError = true;
      final candidates = s.video.effectiveStreamCandidates
          .map(webUrl)
          .whereType<String>()
          .toList();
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
      if (s.localLease == null && s.runtimeRecoveries < 1) {
        unawaited(_recoverFloatingSession(s, _recoveryGeneration));
      } else {
        _recoveringError = false;
      }
      return;
    }
    if (value.isInitialized && !s.video.isLive) {
      s.lastPosition = value.position;
    }
    final playing = value.isPlaying;
    final now = DateTime.now();
    if (playing != _lastSyncedPlaying ||
        now.difference(_lastNowPlayingSync).inMilliseconds >= 1000) {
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
    var candidates = nextVideo.effectiveStreamCandidates
        .map(webUrl)
        .whereType<String>()
        .toList();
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
          candidates = nextVideo.effectiveStreamCandidates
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
    if (nextUrl == null) {
      _recoveringError = false;
      notifyListeners();
      return;
    }

    final options = VideoPlayerOptions(
      mixWithOthers: s.muted,
      allowBackgroundPlayback: true,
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
          final target =
              dur > Duration.zero && resumePosition > dur ? dur : resumePosition;
          await replacement.seekTo(target);
        }
      }
      await replacement.setVolume(s.muted ? 0.0 : 1.0);
      await replacement.play();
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
      _recoveringError = false;
      _syncAutoPip();
      _syncNowPlaying(force: true);
      notifyListeners();
      unawaited(old.dispose().catchError((Object _) {}));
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
        notifyListeners();
      }
    }
  }

  void _syncAutoPip() {
    final s = _session;
    if (s == null) return;
    final size = s.controller.value.size;
    unawaited(MediaSystemControl.setAutoPip(
      enabled: !s.audioOnly && VideoPlaybackSettings.autoPipOnBackground.value,
      aspectWidth: size.width > 0 ? size.width.round() : 16,
      aspectHeight: size.height > 0 ? size.height.round() : 9,
      isLive: s.video.isLive,
    ));
  }

  void _syncNowPlaying({bool force = false}) {
    final s = _session;
    if (s == null || s.muted) return;
    final value = s.controller.value;
    if (!value.isInitialized) return;
    _lastNowPlayingSync = DateTime.now();
    _lastSyncedPlaying = value.isPlaying;
    unawaited(MediaSystemControl.updateNowPlaying(
      title: s.video.title.isNotEmpty ? s.video.title : 'FlutterWeibo',
      isPlaying: value.isPlaying,
      position: value.position,
      duration: value.duration,
      speed: s.video.isLive ? 1.0 : s.speed,
      backgroundAllowed:
          VideoPlaybackSettings.backgroundPlayback.value || s.audioOnly,
      isLive: s.video.isLive,
    ));
  }

  void _onPipStateChanged() {
    notifyListeners();
  }

  void _onRemoteCommand(MediaRemoteCommand command) {
    final s = _session;
    if (s == null) return;
    switch (command.action) {
      case MediaRemoteAction.play:
        unawaited(s.controller.play());
      case MediaRemoteAction.pause:
        unawaited(s.controller.pause());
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
              unawaited(s.controller.seekTo(Duration(milliseconds: ms)));
            }
          }
          if (command.isPlaying == true) {
            unawaited(s.controller.play());
          }
        }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final s = _session;
    if (s == null) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      final keepPlaying = VideoPlaybackSettings.backgroundPlayback.value ||
          s.audioOnly ||
          MediaSystemControl.isInPictureInPicture.value ||
          (!s.audioOnly && VideoPlaybackSettings.autoPipOnBackground.value);
      if (!keepPlaying && s.controller.value.isPlaying) {
        unawaited(s.controller.pause());
      }
    }
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    MediaSystemControl.isInPictureInPicture.removeListener(_onPipStateChanged);
    VideoPlaybackSettings.loopVideo.removeListener(_syncLooping);
    VideoPlaybackSettings.backgroundPlayback.removeListener(_syncNowPlaying);
    VideoPlaybackSettings.autoPipOnBackground.removeListener(_syncAutoPip);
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
  static const double _cardWidth = 204;
  static const double _edgeMargin = 12;

  Offset? _position;
  bool _showControls = true;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    FloatingVideoManager.instance.addListener(_changed);
    MediaSystemControl.isInPictureInPicture.addListener(_changed);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    FloatingVideoManager.instance.removeListener(_changed);
    MediaSystemControl.isInPictureInPicture.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _showControls) setState(() => _showControls = false);
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHide();
  }

  void _expandFullscreen() {
    final nav = widget.navigatorKey.currentState;
    final session = FloatingVideoManager.instance.takeSession();
    if (session == null || nav == null) return;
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

  Future<void> _enterPip() async {
    final ok = await FloatingVideoManager.instance.enterSystemPip();
    if (!ok && mounted) {
      final ctx = widget.navigatorKey.currentContext ?? context;
      final strings = AppLocalizations.of(ctx) ??
          lookupAppLocalizations(Localizations.localeOf(ctx));
      showAppToast(ctx, strings.videoPipUnavailable);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = FloatingVideoManager.instance.session;
    Widget? overlay;
    if (session != null) {
      if (MediaSystemControl.isInPictureInPicture.value && Platform.isAndroid) {
        // When Android is in system PiP while the mini-player owns playback,
        // cover the viewport edge-to-edge while keeping widget.child mounted
        // underneath so InheritedWidget dependents never tear down mid-transition.
        overlay = Positioned.fill(
          key: const ValueKey('floating-video-pip-overlay'),
          child: Material(
            color: Colors.black,
            child: Center(
              child: ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: session.controller,
                builder: (_, value, __) => AspectRatio(
                  aspectRatio:
                      value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                  child: VideoPlayer(session.controller),
                ),
              ),
            ),
          ),
        );
      } else {
        final media = MediaQuery.of(context);
        final size = media.size;
        final pad = media.padding;
        final aspect = session.controller.value.aspectRatio > 0
            ? session.controller.value.aspectRatio
            : 16 / 9;
        final cardWidth = session.audioOnly ? 228.0 : _cardWidth;
        final cardHeight = session.audioOnly
            ? 58.0
            : (_cardWidth / aspect).clamp(116.0, 220.0);

        final minX = _edgeMargin;
        final maxX =
            (size.width - cardWidth - _edgeMargin).clamp(minX, double.infinity);
        final minY = pad.top + 56;
        final maxY = (size.height - pad.bottom - cardHeight - 76)
            .clamp(minY, double.infinity);

        final pos = Offset(
          (_position?.dx ?? maxX).clamp(minX, maxX),
          (_position?.dy ?? maxY).clamp(minY, maxY),
        );

        final strings = AppLocalizations.of(context) ??
            lookupAppLocalizations(Localizations.localeOf(context));

        if (session.audioOnly) {
          overlay = Positioned(
            left: pos.dx,
            top: pos.dy,
            width: cardWidth,
            height: cardHeight,
            child: GestureDetector(
              key: const ValueKey('floating-video-window'),
              onTap: _expandFullscreen,
              onPanUpdate: (details) {
                setState(() {
                  _position = Offset(
                    (pos.dx + details.delta.dx).clamp(minX, maxX),
                    (pos.dy + details.delta.dy).clamp(minY, maxY),
                  );
                });
              },
              onPanEnd: (_) {
                final snapLeft = pos.dx + cardWidth / 2 < size.width / 2;
                setState(() {
                  _position = Offset(snapLeft ? minX : maxX, pos.dy);
                });
              },
              child: Material(
                color: Colors.transparent,
                child: DecoratedBox(
                  key: const ValueKey('floating-audio-pill'),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .88),
                    borderRadius: BorderRadius.circular(29),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .22),
                      width: .8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .42),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ValueListenableBuilder<VideoPlayerValue>(
                    valueListenable: session.controller,
                    builder: (context, value, _) => Stack(
                      children: [
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.headphones_rounded,
                                  color: session.video.isLive
                                      ? Colors.redAccent
                                      : Colors.white,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    session.video.title.isNotEmpty
                                        ? session.video.title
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
                                _MiniIconButton(
                                  tooltip: ui(
                                    context,
                                    value.isPlaying ? Copy.pause : Copy.play,
                                  ),
                                  icon: value.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  onPressed: () => unawaited(
                                    FloatingVideoManager.instance
                                        .togglePlayPause(),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                _MiniIconButton(
                                  tooltip: strings.videoShowVideo,
                                  icon: Icons.videocam_outlined,
                                  onPressed: () => unawaited(
                                    FloatingVideoManager.instance
                                        .toggleAudioOnly(),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                _MiniIconButton(
                                  tooltip: strings.videoCloseFloating,
                                  icon: Icons.close_rounded,
                                  onPressed:
                                      FloatingVideoManager.instance.close,
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Keep the native player attached silently inside the tree.
                        const SizedBox.square(dimension: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        } else {
          overlay = Positioned(
            left: pos.dx,
            top: pos.dy,
            width: cardWidth,
            height: cardHeight,
            child: GestureDetector(
            key: const ValueKey('floating-video-window'),
            onTap: _toggleControls,
            onPanUpdate: (details) {
              setState(() {
                _position = Offset(
                  (pos.dx + details.delta.dx).clamp(minX, maxX),
                  (pos.dy + details.delta.dy).clamp(minY, maxY),
                );
              });
            },
            onPanEnd: (_) {
              final snapLeft = pos.dx + cardWidth / 2 < size.width / 2;
              setState(() {
                _position = Offset(snapLeft ? minX : maxX, pos.dy);
              });
            },
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.white.withValues(alpha: .22),
                  width: .8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .42),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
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
                          child: VideoPlayer(session.controller),
                        ),
                      ),
                      if (session.video.isLive)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withValues(alpha: .88),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                child: Text(
                                  strings.liveStatusLive,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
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
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    _MiniIconButton(
                                      tooltip: strings.videoCloseFloating,
                                      icon: Icons.close_rounded,
                                      onPressed: FloatingVideoManager
                                          .instance.close,
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _MiniIconButton(
                                          tooltip: strings.videoAudioOnly,
                                          icon: Icons.headphones_rounded,
                                          onPressed: () => unawaited(
                                            FloatingVideoManager.instance
                                                .toggleAudioOnly(),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        _MiniIconButton(
                                          tooltip:
                                              strings.videoFloatingExternal,
                                          icon:
                                              Icons.picture_in_picture_rounded,
                                          onPressed: _enterPip,
                                        ),
                                        const SizedBox(width: 4),
                                        _MiniIconButton(
                                          tooltip:
                                              strings.videoExpandFullscreen,
                                          icon: Icons.open_in_full_rounded,
                                          onPressed: _expandFullscreen,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Positioned(
                                bottom: 8,
                                left: 6,
                                right: 6,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    _MiniIconButton(
                                      tooltip: ui(
                                        context,
                                        value.isPlaying
                                            ? Copy.pause
                                            : Copy.play,
                                      ),
                                      icon: value.isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      onPressed: () {
                                        _scheduleHide();
                                        unawaited(FloatingVideoManager.instance
                                            .togglePlayPause());
                                      },
                                    ),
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
                            valueColor: const AlwaysStoppedAnimation<Color>(
                                Colors.white),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        }
      }
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (overlay != null) overlay,
      ],
    );
  }
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({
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
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .52),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: Colors.white, size: 16),
          ),
        ),
      );
}
