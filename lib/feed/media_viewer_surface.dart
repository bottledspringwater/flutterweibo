import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/app_ui.dart';

/// Preserve platform back gestures while allowing a dragged image to reveal its source.
class MediaViewerRoute<T> extends PageRoute<T>
    with MaterialRouteTransitionMixin<T> {
  MediaViewerRoute({required this.builder, super.settings});
  final WidgetBuilder builder;
  @override
  Widget buildContent(BuildContext context) => builder(context);
  @override
  bool get maintainState => true;
  bool dragDismissed = false;
  @override
  bool get opaque => false;
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;
  @override
  DelegatedTransitionBuilder? get delegatedTransition => null;
  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    if (appReduceMotion(context)) return child;
    return dragDismissed
        ? child
        : super.buildTransitions(context, animation, secondaryAnimation, child);
  }
}

class MediaViewerController extends ChangeNotifier {
  bool controlsVisible = true, closing = false;
  bool _dismissEnabled = true;
  double dragOffset = 0;
  void Function(double)? _finish;
  VoidCallback? _stopReturn;
  VoidCallback? _cancel;
  Object? _host;
  final _surfacePointers = <int>{};
  final _controlPointers = <int>{};
  bool _multiplePointers = false;
  int _interactionRevision = 0;

  int get interactionRevision => _interactionRevision;
  bool get hasActiveControlPointers => _controlPointers.isNotEmpty;

  void recordControlPointerDown(int pointer) {
    _controlPointers.add(pointer);
    _interactionRevision++;
    notifyListeners();
  }

  void recordControlPointerEnd(int pointer) {
    _controlPointers.remove(pointer);
    _interactionRevision++;
    notifyListeners();
  }

  void _pointerDown(PointerDownEvent event) {
    if (_surfacePointers.isEmpty) _multiplePointers = false;
    _surfacePointers.add(event.pointer);
    if (_surfacePointers.length > 1 && !_multiplePointers) {
      _multiplePointers = true;
      if (dragOffset > 0) cancelDrag();
      notifyListeners();
    }
  }

  void _pointerEnd(PointerEvent event) {
    _surfacePointers.remove(event.pointer);
    _controlPointers.remove(event.pointer);
    if (_surfacePointers.isEmpty && _multiplePointers) {
      _multiplePointers = false;
      notifyListeners();
    }
  }

  bool get isMultitouchSequence => _multiplePointers;

  bool get showsControls => controlsVisible && dragOffset == 0 && !closing;

  bool _landscapeFullscreen = false;
  VoidCallback? onExitFullscreenRequested;
  bool get isLandscapeFullscreen => _landscapeFullscreen;
  set isLandscapeFullscreen(bool value) {
    if (value == _landscapeFullscreen) return;
    _landscapeFullscreen = value;
    if (value && dragOffset > 0) cancelDrag();
    notifyListeners();
  }

  bool get dismissEnabled =>
      _dismissEnabled && !_landscapeFullscreen && !closing;
  set dismissEnabled(bool value) {
    if (_dismissEnabled == value) return;
    _dismissEnabled = value;
    notifyListeners();
  }

  void toggleControls() {
    if (closing || dragOffset > 0) return;
    controlsVisible = !controlsVisible;
    notifyListeners();
  }

  void showControls() {
    if (closing || controlsVisible) return;
    controlsVisible = true;
    notifyListeners();
  }

  void hideControls() {
    if (closing || dragOffset > 0 || !controlsVisible) return;
    controlsVisible = false;
    notifyListeners();
  }

  void dragTo(double value) {
    if (closing) return;
    _stopReturn?.call();
    _offset(value);
  }

  void _offset(double value) {
    dragOffset = value.clamp(0, double.infinity);
    notifyListeners();
  }

  void finishDrag(double velocity) => _finish?.call(velocity);
  void cancelDrag() => _cancel?.call();
  void _close() {
    if (closing) return;
    closing = true;
    notifyListeners();
  }
}

/// Buttons inside a loading/error canvas retain normal tap and drag cancellation.
class MediaViewerControlRegion extends StatelessWidget {
  const MediaViewerControlRegion(
      {super.key, required this.controller, required this.child});
  final MediaViewerController controller;
  final Widget child;
  @override
  Widget build(BuildContext context) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) =>
          controller.recordControlPointerDown(event.pointer),
      onPointerUp: (event) => controller.recordControlPointerEnd(event.pointer),
      onPointerCancel: (event) =>
          controller.recordControlPointerEnd(event.pointer),
      child: child);
}

/// Observes only the media canvas. The normal gesture arena still owns paging,
/// pinch/pan, taps and long presses; two pointers invalidate this entire sequence.
class MediaViewerGestureRegion extends StatefulWidget {
  const MediaViewerGestureRegion(
      {super.key,
      required this.controller,
      required this.child,
      this.canDismiss});
  final MediaViewerController controller;
  final Widget child;
  final bool Function(Offset start, Size size)? canDismiss;
  @override
  State<MediaViewerGestureRegion> createState() =>
      _MediaViewerGestureRegionState();
}

class _MediaViewerGestureRegionState extends State<MediaViewerGestureRegion> {
  final _pointers = <int>{};
  Offset? _start;
  Offset _localStart = Offset.zero;
  VelocityTracker? _velocity;
  bool _blocked = false, _dragging = false;
  void _down(PointerDownEvent event) {
    if (_pointers.isEmpty) {
      _start = event.position;
      _localStart = event.localPosition;
      _blocked = !_allowsDismiss ||
          !widget.controller.dismissEnabled ||
          widget.controller._multiplePointers ||
          widget.controller._controlPointers.contains(event.pointer);
      _dragging = false;
      _velocity = VelocityTracker.withKind(event.kind)
        ..addPosition(event.timeStamp, event.position);
    } else {
      _blocked = true;
      if (_dragging) widget.controller.cancelDrag();
      _dragging = false;
    }
    _pointers.add(event.pointer);
  }

  bool get _allowsDismiss =>
      widget.canDismiss?.call(_localStart, context.size ?? Size.zero) ?? true;

  void _move(PointerMoveEvent event) {
    if (_blocked || _pointers.length != 1 || _start == null) return;
    if (!_allowsDismiss ||
        !widget.controller.dismissEnabled ||
        widget.controller._multiplePointers) {
      _blocked = true;
      if (_dragging) widget.controller.cancelDrag();
      _dragging = false;
      return;
    }
    _velocity?.addPosition(event.timeStamp, event.position);
    final delta = event.position - _start!;
    if (!_dragging) {
      if (delta.distance < kTouchSlop) return;
      if (delta.dy <= 0 || delta.dy < delta.dx.abs() * 1.3) {
        _blocked = true;
        return;
      }
      _dragging = true;
    }
    widget.controller.dragTo(delta.dy);
  }

  void _up(PointerEvent event, {bool cancelled = false}) {
    _pointers.remove(event.pointer);
    if (_dragging && !_blocked && !widget.controller._multiplePointers) {
      if (cancelled) {
        widget.controller.cancelDrag();
      } else {
        widget.controller
            .finishDrag(_velocity?.getVelocity().pixelsPerSecond.dy ?? 0);
      }
    }
    _dragging = false;
    if (_pointers.isEmpty) {
      _blocked = false;
      _start = null;
      _velocity = null;
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: (event) => _up(event, cancelled: true),
      child: widget.child);
}

class MediaViewerScaffold extends StatefulWidget {
  const MediaViewerScaffold(
      {super.key,
      required this.controller,
      required this.title,
      required this.bodyBuilder,
      this.actions = const [],
      this.bottomControls});
  final MediaViewerController controller;
  final Widget title;
  final List<Widget> actions;
  final Widget Function(BuildContext, MediaViewerController) bodyBuilder;
  final Widget? bottomControls;
  @override
  State<MediaViewerScaffold> createState() => _MediaViewerScaffoldState();
}

class _MediaViewerScaffoldState extends State<MediaViewerScaffold>
    with SingleTickerProviderStateMixin {
  late final _return = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 180));
  double _from = 0;
  double _to = 0;
  @override
  void initState() {
    super.initState();
    widget.controller._host = this;
    widget.controller._finish = _finish;
    widget.controller._cancel = _rebound;
    widget.controller._stopReturn = _return.stop;
    _return.addListener(_animateReturn);
  }

  void _animateReturn() {
    final t = Curves.easeOutCubic.transform(_return.value);
    widget.controller._offset(_from + (_to - _from) * t);
  }

  void _rebound() {
    _from = widget.controller.dragOffset;
    _to = 0;
    if (_from == 0) return;
    if (appReduceMotion(context)) {
      widget.controller._offset(0);
      return;
    }
    _return.duration = const Duration(milliseconds: 180);
    _return.forward(from: 0);
  }

  void _finish(double velocity) {
    final c = widget.controller;
    final height = MediaQuery.sizeOf(context).height;
    final threshold = (height * .22).clamp(96, 180);
    final enough =
        c.dragOffset >= threshold || (c.dragOffset >= 48 && velocity > 900);
    if (enough && c.dismissEnabled && Navigator.of(context).canPop()) {
      final route = ModalRoute.of(context);
      if (route is MediaViewerRoute) route.dragDismissed = true;
      c._close();
      if (appReduceMotion(context)) {
        unawaited(Navigator.of(context).maybePop());
        return;
      }
      _from = c.dragOffset;
      _to = height;
      final remaining = (height - _from).clamp(0.0, height);
      final ms = velocity > 900
          ? (remaining / velocity * 1000).clamp(110.0, 180.0).round()
          : 190;
      _return.duration = Duration(milliseconds: ms);
      unawaited(_return.forward(from: 0).whenComplete(() {
        if (!mounted) return;
        unawaited(Navigator.of(context).maybePop().then((popped) {
          if (!mounted) return;
          if (!popped) {
            if (route is MediaViewerRoute) route.dragDismissed = false;
            c.closing = false;
            _rebound();
          }
        }));
      }));
    } else {
      _rebound();
    }
  }

  @override
  void dispose() {
    if (widget.controller._host == this) {
      widget.controller._host = null;
      widget.controller._finish = null;
      widget.controller._cancel = null;
      widget.controller._stopReturn = null;
    }
    _return.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: widget.controller._pointerDown,
      onPointerUp: widget.controller._pointerEnd,
      onPointerCancel: widget.controller._pointerEnd,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light.copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent),
          child: AnimatedBuilder(
              animation: widget.controller,
              builder: (context, _) {
                final baseTitleStyle = Theme.of(context)
                        .appBarTheme
                        .titleTextStyle ??
                    Theme.of(context).textTheme.titleLarge ??
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w600);
                final c = widget.controller, offset = c.dragOffset;
                final progress = (offset / MediaQuery.sizeOf(context).height)
                    .clamp(0.0, 1.0);
                return PopScope(
                    canPop: !c.isLandscapeFullscreen,
                    onPopInvokedWithResult: (didPop, result) {
                      if (didPop) {
                        c._close();
                      } else if (c.isLandscapeFullscreen) {
                        c.onExitFullscreenRequested?.call();
                      }
                    },
                    child: Scaffold(
                        backgroundColor: Colors.transparent,
                        extendBodyBehindAppBar: true,
                        extendBody: true,
                        appBar: PreferredSize(
                            preferredSize:
                                const Size.fromHeight(kToolbarHeight),
                            child: _MediaViewerChrome(
                              visible: c.showsControls,
                              child: Listener(
                                behavior: HitTestBehavior.translucent,
                                onPointerDown: (event) =>
                                    c.recordControlPointerDown(event.pointer),
                                onPointerUp: (event) =>
                                    c.recordControlPointerEnd(event.pointer),
                                onPointerCancel: (event) =>
                                    c.recordControlPointerEnd(event.pointer),
                                child: AppBar(
                                  backgroundColor: Colors.transparent,
                                  foregroundColor: Colors.white,
                                  titleTextStyle: baseTitleStyle.copyWith(
                                    color: Colors.white,
                                    shadows: const [
                                      Shadow(
                                          color: Color(0x88000000),
                                          blurRadius: 6),
                                    ],
                                  ),
                                  iconTheme:
                                      const IconThemeData(color: Colors.white),
                                  actionsIconTheme:
                                      const IconThemeData(color: Colors.white),
                                  systemOverlayStyle: SystemUiOverlayStyle.light
                                      .copyWith(
                                          statusBarColor: Colors.transparent),
                                  automaticallyImplyLeading: false,
                                  leading: GlassCircleButton.maybeLeadingOf(
                                      context,
                                      darkOverlay: true),
                                  title: widget.title,
                                  actionsPadding:
                                      const EdgeInsetsDirectional.only(end: 8),
                                  actions: [
                                    if (widget.actions.isNotEmpty)
                                      GlassActionGroup(
                                        actions: widget.actions,
                                        darkOverlay: true,
                                      ),
                                  ],
                                ),
                              ),
                            )),
                        body: Stack(fit: StackFit.expand, children: [
                          ColoredBox(
                              color: Colors.black
                                  .withValues(alpha: 1 - progress * .9)),
                          Transform.translate(
                              offset: Offset(0, offset),
                              child: Transform.scale(
                                  scale: 1 - progress * .16,
                                  child: widget.bodyBuilder(context, c))),
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: _MediaViewerChrome(
                              visible: c.showsControls,
                              child: const StatusBarScrim(
                                darkOverlay: true,
                                extraFade: kToolbarHeight + 12,
                              ),
                            ),
                          ),
                          if (widget.bottomControls != null)
                            Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: MediaViewerPlaybackControls(
                                    controller: c,
                                    child: widget.bottomControls!)),
                        ])));
              })));
}

class MediaViewerPlaybackControls extends StatelessWidget {
  const MediaViewerPlaybackControls(
      {super.key, required this.controller, required this.child});

  final MediaViewerController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) =>
              controller.recordControlPointerDown(event.pointer),
          onPointerUp: (event) =>
              controller.recordControlPointerEnd(event.pointer),
          onPointerCancel: (event) =>
              controller.recordControlPointerEnd(event.pointer),
          child: SafeArea(top: false, child: child),
        ),
        builder: (context, child) => _MediaViewerChrome(
          visible: controller.showsControls,
          child: child!,
        ),
      );
}

class _MediaViewerChrome extends StatelessWidget {
  const _MediaViewerChrome({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: appReduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            child: child,
          ),
        ),
      );
}
