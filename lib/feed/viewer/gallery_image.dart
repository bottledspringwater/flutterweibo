// ignore_for_file: invalid_use_of_visible_for_testing_member
// The geometry helpers are @visibleForTesting API of the image viewer
// library; this is the viewer's own implementation of them.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../reading/reading_history.dart';
import '../../ui/app_ui.dart';
import '../feed_data.dart';
import '../live_photo_indicator.dart';
import '../media_viewer_surface.dart';
import 'gallery_live_motion.dart';
import 'gallery_page_drag_recognizer.dart';
import 'image_geometry.dart';

class GalleryImage extends StatefulWidget {
  const GalleryImage(
      {super.key,
      required this.image,
      required this.active,
      required this.showHint,
      required this.chrome,
      required this.pageController,
      required this.pageCount,
      required this.onShowOptions,
      required this.onViewportStateChanged});
  final PostImage image;
  final bool active, showHint;
  final MediaViewerController chrome;
  final PageController pageController;
  final int pageCount;
  final VoidCallback onShowOptions;
  final void Function(bool canPanHorizontally, bool canDismiss)
      onViewportStateChanged;
  @override
  State<GalleryImage> createState() => _GalleryImageState();
}

class _GalleryImageState extends State<GalleryImage>
    with
        AutomaticKeepAliveClientMixin,
        SingleTickerProviderStateMixin,
        GalleryLiveMotion<GalleryImage> {
  final _transform = TransformationController();
  late final _zoomAnimation = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 200));
  Matrix4Tween? _zoomTween;
  Offset _doubleTapPosition = Offset.zero;
  DecodedImageDetails? _decoded;
  Size? _viewport;
  bool _appliedInitialFit = false;
  bool _userInteracted = false;
  bool _isZoomed = false;
  bool _canPanHorizontally = false;
  bool _clampingTransform = false;
  bool _zoomRebuildScheduled = false;
  bool _initialFitScheduled = false;

  Size? get _imageSize {
    final decoded = _decoded;
    if (decoded != null && decoded.width > 0 && decoded.height > 0) {
      return Size(decoded.width.toDouble(), decoded.height.toDouble());
    }
    final width = widget.image.width ?? 0;
    final height = widget.image.height ?? 0;
    if (width > 0 && height > 0) {
      return Size(width.toDouble(), height.toDouble());
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _transform.addListener(_zoomChanged);
    initMotion();
    _zoomAnimation.addListener(() {
      final tween = _zoomTween;
      if (tween != null)
        _transform.value = tween
            .transform(Curves.easeOutCubic.transform(_zoomAnimation.value));
    });
  }

  void _scheduleZoomRebuild() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
    } else if (!_zoomRebuildScheduled) {
      _zoomRebuildScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _zoomRebuildScheduled = false;
        if (mounted) setState(() {});
      });
    }
  }

  bool _canDismissForState({
    required bool zoomed,
    required bool canPanHorizontally,
    required double ty,
    required bool holding,
  }) {
    if (holding) return false;
    if (!zoomed) return true;
    return !canPanHorizontally && ty >= -0.5;
  }

  bool _canProxyHorizontalPageDrag() =>
      widget.active &&
      !_canPanHorizontally &&
      !widget.chrome.isMultitouchSequence &&
      widget.chrome.dragOffset == 0 &&
      widget.pageCount > 1 &&
      widget.pageController.positions.length == 1;

  Drag? _startPageDrag(DragStartDetails details, VoidCallback disposeCallback) {
    if (widget.pageController.positions.length != 1) return null;
    return widget.pageController.position.drag(details, disposeCallback);
  }

  void _zoomChanged() {
    if (_clampingTransform) return;
    final imageSize = _imageSize;
    final viewport = _viewport;
    if (!_zoomAnimation.isAnimating && imageSize != null && viewport != null) {
      final clamped =
          clampImageTransform(_transform.value, imageSize, viewport);
      if (!identical(clamped, _transform.value)) {
        _clampingTransform = true;
        try {
          _transform.value = clamped;
        } finally {
          _clampingTransform = false;
        }
      }
    }
    final scale = _transform.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.01;
    final canPanHorizontally =
        zoomed && imageCanPanHorizontally(scale, imageSize, viewport);
    final canDismiss = _canDismissForState(
      zoomed: zoomed,
      canPanHorizontally: canPanHorizontally,
      ty: _transform.value.getTranslation().y,
      holding: pressing,
    );
    if (zoomed != _isZoomed || canPanHorizontally != _canPanHorizontally) {
      _isZoomed = zoomed;
      _canPanHorizontally = canPanHorizontally;
      _scheduleZoomRebuild();
    }
    if (widget.active) {
      widget.onViewportStateChanged(canPanHorizontally, canDismiss);
    }
  }

  void _applyInitialFitIfNeeded(Size viewport) {
    final decoded = _decoded;
    if (!mounted ||
        !widget.active ||
        _appliedInitialFit ||
        _userInteracted ||
        decoded == null ||
        viewport.width <= 0 ||
        viewport.height <= 0) {
      return;
    }
    _appliedInitialFit = true;
    final imageSize = Size(decoded.width.toDouble(), decoded.height.toDouble());
    if (isUltraTallImage(imageSize, viewport)) {
      _transform.value = buildFitWidthTopTransform(imageSize, viewport);
    }
  }

  void _scheduleInitialFit() {
    if (_initialFitScheduled ||
        !widget.active ||
        _appliedInitialFit ||
        _userInteracted ||
        _decoded == null) {
      return;
    }
    _initialFitScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initialFitScheduled = false;
      final viewport = _viewport;
      if (mounted && viewport != null) {
        _applyInitialFitIfNeeded(viewport);
      }
    });
  }

  void _doubleTap(Size viewport) {
    _userInteracted = true;
    _zoomAnimation.stop();
    final target = Matrix4.identity();
    if (_transform.value.getMaxScaleOnAxis() <= 1.05) {
      final decoded = _decoded;
      if (decoded == null) return;
      final imageSize =
          Size(decoded.width.toDouble(), decoded.height.toDouble());
      final scale = math.min(
        imageMaxScale(imageSize, viewport),
        math.max(2.5, imageFitWidthScale(imageSize, viewport)),
      );
      final scenePoint = _transform.toScene(_doubleTapPosition);
      final fitted = applyBoxFit(
        BoxFit.contain,
        imageSize,
        viewport,
      ).destination;
      final bounds = Alignment.center.inscribe(fitted, Offset.zero & viewport);

      double clampAxis(
          double desired, double start, double end, double extent) {
        final min = extent - end * scale;
        final max = -start * scale;
        // Keep a narrow image centered on axes it cannot fill at this scale.
        return min > max ? (min + max) / 2 : desired.clamp(min, max);
      }

      final x = clampAxis(_doubleTapPosition.dx - scenePoint.dx * scale,
          bounds.left, bounds.right, viewport.width);
      final y = clampAxis(_doubleTapPosition.dy - scenePoint.dy * scale,
          bounds.top, bounds.bottom, viewport.height);
      target
        ..translateByDouble(x, y, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    }
    unawaited(AppHaptics.light(context));
    if (appReduceMotion(context)) {
      _transform.value = target;
      return;
    }
    _zoomTween =
        Matrix4Tween(begin: Matrix4.copy(_transform.value), end: target);
    _zoomAnimation.forward(from: 0);
  }

  @override
  void onMotionHold(bool holding) {
    if (!widget.active) return;
    widget.chrome.dismissEnabled = _canDismissForState(
      zoomed: _isZoomed,
      canPanHorizontally: _canPanHorizontally,
      ty: _transform.value.getTranslation().y,
      holding: holding,
    );
  }

  int _attempt = 0;
  bool _higherQuality = false;

  void _retry() {
    final url = _higherQuality ? widget.image.fullUrl : widget.image.viewerUrl;
    final store = ReadingScope.of(context);
    CachedImage.evict(
      url,
      store: store,
      owner: store?.owner.value,
      evictDiskCache: true,
    );
    _appliedInitialFit = false;
    _userInteracted = false;
    _transform.value = Matrix4.identity();
    setState(() {
      _decoded = null;
      _attempt++;
    });
  }

  @override
  bool get wantKeepAlive => true;

  @override
  PostImage get motionImage => widget.image;

  @override
  bool get motionActive => widget.active;

  @override
  void didUpdateWidget(covariant GalleryImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) {
      _zoomAnimation.stop();
      _appliedInitialFit = false;
      _userInteracted = false;
      _transform.value = Matrix4.identity();
    } else if (!oldWidget.active && widget.active) {
      _scheduleInitialFit();
    }
    motionDidUpdate(
      wasActive: oldWidget.active,
      oldLiveVideoUrl: oldWidget.image.liveVideoUrl,
    );
  }

  @override
  void dispose() {
    disposeMotion();
    _zoomAnimation.dispose();
    _transform.dispose();
    releaseMotion();
    disposeMotionRevision();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final canUpgrade = widget.image.viewerUrl != widget.image.fullUrl;
    final chromeVisible = widget.active && widget.chrome.showsControls;
    final isLive = widget.image.isLivePhoto;
    final showingUpgrade = canUpgrade && !_higherQuality && chromeVisible;
    return Stack(fit: StackFit.expand, children: [
      MediaViewerGestureRegion(
          controller: widget.chrome,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final previousViewport = _viewport;
              _viewport = constraints.biggest;
              if (previousViewport != null &&
                  previousViewport != _viewport &&
                  _isZoomed) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _zoomChanged();
                });
              }
              if (widget.active &&
                  _decoded != null &&
                  !_appliedInitialFit &&
                  !_userInteracted) {
                _scheduleInitialFit();
              }
              return AppLongPressDetector(
                key: ValueKey(isLive),
                behavior: HitTestBehavior.opaque,
                duration: isLive ? const Duration(milliseconds: 250) : null,
                onLongPressStart: (_) {
                  if (!widget.active) return;
                  if (isLive) {
                    startMotion();
                  } else {
                    unawaited(AppHaptics.medium(context));
                    widget.onShowOptions();
                  }
                },
                onLongPressEnd: isLive ? (_) => endMotion() : null,
                onLongPressCancel: isLive ? endMotion : null,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.chrome.toggleControls,
                  onDoubleTapDown: _decoded == null
                      ? null
                      : (details) => _doubleTapPosition = details.localPosition,
                  onDoubleTap: _decoded == null
                      ? null
                      : () => _doubleTap(constraints.biggest),
                  child: InteractiveViewer(
                    transformationController: _transform,
                    onInteractionStart: (_) {
                      _userInteracted = true;
                      _zoomAnimation.stop();
                    },
                    panEnabled: _isZoomed && widget.chrome.dragOffset == 0,
                    panAxis:
                        _canPanHorizontally ? PanAxis.free : PanAxis.vertical,
                    minScale: 1,
                    maxScale: imageMaxScale(_imageSize, constraints.biggest),
                    child: RawGestureDetector(
                      behavior: HitTestBehavior.opaque,
                      gestures: {
                        GalleryHorizontalPageDragRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                                GalleryHorizontalPageDragRecognizer>(
                          () => GalleryHorizontalPageDragRecognizer(
                            canPage: _canProxyHorizontalPageDrag,
                            onStartDrag: _startPageDrag,
                          ),
                          (recognizer) {
                            recognizer
                              ..canPage = _canProxyHorizontalPageDrag
                              ..onStartDrag = _startPageDrag;
                          },
                        ),
                      },
                      child: Stack(fit: StackFit.expand, children: [
                        CachedImage(
                          _higherQuality
                              ? widget.image.fullUrl
                              : widget.image.viewerUrl,
                          key: ValueKey(_attempt),
                          retryGeneration: _attempt,
                          fit: BoxFit.contain,
                          placeholder: const Center(
                              child: CircularProgressIndicator(
                                  color: Colors.white)),
                          onDecoded: (details) {
                            if (_decoded == details) return;
                            _decoded = details;
                            final viewport = _viewport;
                            if (details != null && viewport != null) {
                              _applyInitialFitIfNeeded(viewport);
                            }
                            if (mounted) setState(() {});
                          },
                          loadingBuilder: (context, child, progress) =>
                              progress == null
                                  ? child
                                  : const Center(
                                      child: CircularProgressIndicator(
                                          color: Colors.white)),
                          errorBuilder: (context, error, stack) => Center(
                            child: MediaViewerControlRegion(
                                controller: widget.chrome,
                                child: TextButton.icon(
                                  onPressed: _retry,
                                  icon: const Icon(Icons.refresh),
                                  label: const UiText(
                                      Copy.imageFailedToLoadTapToRetry),
                                  style: TextButton.styleFrom(
                                      foregroundColor: Colors.white),
                                )),
                          ),
                        ),
                        ValueListenableBuilder<int>(
                          valueListenable: motionRevision,
                          builder: (context, _, __) {
                            final controller = motion;
                            if (!motionReady || controller == null) {
                              return const SizedBox.shrink();
                            }
                            return RepaintBoundary(
                              child: IgnorePointer(
                                child: Opacity(
                                  opacity: showMotion ? 1 : 0,
                                  child: ColoredBox(
                                    color: Colors.black,
                                    child: Center(
                                      child: AspectRatio(
                                        aspectRatio:
                                            controller.value.aspectRatio,
                                        child: VideoPlayer(controller),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ]),
                    ),
                  ),
                ),
              );
            },
          )),
      if (isLive && widget.active)
        PositionedDirectional(
            start: 16,
            end: 16,
            bottom: MediaQuery.paddingOf(context).bottom +
                (showingUpgrade && widget.showHint ? 68 : 20),
            child: Align(
              alignment: AlignmentDirectional.bottomEnd,
              child: ValueListenableBuilder<int>(
                valueListenable: motionRevision,
                builder: (context, _, __) => LiveClipPill(
                    loading: !motionFailed &&
                        (motionLoading || (!motionReady && pressing)),
                    visible: (!motionFailed && motionLoading) ||
                        (chromeVisible && !showMotion),
                    showHint: widget.showHint),
              ),
            )),
      if (canUpgrade && chromeVisible)
        Positioned(
            left: 16,
            right: 16,
            bottom: MediaQuery.paddingOf(context).bottom + 16,
            child: SizedBox(
              height: 48,
              child: _higherQuality
                  ? null
                  : TextButton(
                      onPressed: () => setState(() => _higherQuality = true),
                      style:
                          TextButton.styleFrom(foregroundColor: Colors.white),
                      child: const UiText(Copy.viewOriginal),
                    ),
            )),
    ]);
  }
}
