import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../l10n/app_localizations.dart';
import '../../reading/reading_history.dart';
import '../../reading/reading_store.dart';
import '../media_system_control.dart';
import '../media_viewer_surface.dart';
import '../video_playback_settings.dart';
import '../video_viewer.dart';
import 'floating_video_manager.dart';
import 'floating_video_session.dart';
import 'floating_video_widgets.dart';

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
          ? FloatingCollapsedHandle(
              session: session,
              dockedLeft: saved.dockedLeft,
            )
          : session.audioOnly
              ? FloatingAudioPill(
                  session: session,
                  strings: strings,
                  dockedLeft: saved.dockedLeft,
                  onCollapse: _collapse,
                )
              : RepaintBoundary(
                  child: FloatingVideoWindow(
                    session: session,
                    strings: strings,
                    dockedLeft: saved.dockedLeft,
                    showControls: _showControls,
                    surfaceKey: _videoSurfaceKey,
                    onCollapse: _collapse,
                    onInteract: _scheduleHide,
                  ),
                ),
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
