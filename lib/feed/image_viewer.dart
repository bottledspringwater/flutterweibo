import '../ui/app_ui.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        Drag,
        GestureDisposition,
        LongPressGestureRecognizer,
        OneSequenceGestureRecognizer,
        VelocityTracker,
        computeHitSlop,
        kLongPressTimeout,
        kMaxFlingVelocity,
        kMinFlingVelocity;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../diagnostics/diagnostic_log.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import '../reading/media_cache.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import '../sharing/media_share_menu.dart';
import 'feed_data.dart';
import 'image_vision.dart';
import 'live_photo_hint.dart';
import 'live_photo_indicator.dart';
import 'media_save_button.dart';
import 'media_system_control.dart';
import 'media_viewer_surface.dart';
import 'video_playback_settings.dart';
import 'video_viewer.dart';

const _tabularFigures = [FontFeature.tabularFigures()];

@visibleForTesting
double imageFitWidthScale(Size imageSize, Size viewport) {
  if (imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0) {
    return 1;
  }
  final fitted = applyBoxFit(BoxFit.contain, imageSize, viewport).destination;
  if (fitted.width <= 0) return 1;
  return math.max(1.0, viewport.width / fitted.width);
}

@visibleForTesting
bool isUltraTallImage(Size imageSize, Size viewport) {
  if (imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0) {
    return false;
  }
  return (imageSize.height / imageSize.width) >= 2.5 &&
      imageFitWidthScale(imageSize, viewport) >= 1.2;
}

@visibleForTesting
double imageMaxScale(Size? imageSize, Size viewport) {
  if (imageSize == null) return 4;
  final fitWidth = imageFitWidthScale(imageSize, viewport);
  return math.max(4.0, math.min(200.0, fitWidth * 2.5));
}

@visibleForTesting
Matrix4 buildFitWidthTopTransform(Size imageSize, Size viewport) {
  final fitted = applyBoxFit(BoxFit.contain, imageSize, viewport).destination;
  final bounds = Alignment.center.inscribe(fitted, Offset.zero & viewport);
  final scale = imageFitWidthScale(imageSize, viewport);
  final tx = -bounds.left * scale;
  final ty = -bounds.top * scale;
  return Matrix4.identity()
    ..translateByDouble(tx, ty, 0, 1)
    ..scaleByDouble(scale, scale, 1, 1);
}

@visibleForTesting
bool imageCanPanHorizontally(double scale, Size? imageSize, Size? viewport) {
  if (imageSize == null ||
      viewport == null ||
      imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0 ||
      !scale.isFinite ||
      scale <= 0) {
    return true;
  }
  final fitted = applyBoxFit(BoxFit.contain, imageSize, viewport).destination;
  return fitted.width * scale > viewport.width + 0.5;
}

@visibleForTesting
Matrix4 clampImageTransform(Matrix4 matrix, Size imageSize, Size viewport) {
  if (imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0) {
    return matrix;
  }
  final scale = matrix.getMaxScaleOnAxis();
  if (!scale.isFinite || scale <= 0) return matrix;
  final fitted = applyBoxFit(BoxFit.contain, imageSize, viewport).destination;
  final bounds = Alignment.center.inscribe(fitted, Offset.zero & viewport);

  double clampAxis(double desired, double start, double end, double extent) {
    final min = extent - end * scale;
    final max = -start * scale;
    if (min >= max) return (min + max) / 2;
    final clamped = desired.clamp(min, max);
    return clamped == 0 ? 0.0 : clamped;
  }

  final translation = matrix.getTranslation();
  final tx = clampAxis(translation.x, bounds.left, bounds.right, viewport.width);
  final ty = clampAxis(translation.y, bounds.top, bounds.bottom, viewport.height);
  if ((tx - translation.x).abs() < 1e-4 && (ty - translation.y).abs() < 1e-4) {
    return matrix;
  }
  return matrix.clone()..setTranslationRaw(tx, ty, translation.z);
}

AppLocalizations _strings(BuildContext context) =>
    AppLocalizations.of(context) ??
    lookupAppLocalizations(Localizations.localeOf(context));

class ImageViewer extends StatefulWidget {
  const ImageViewer(
      {super.key,
      required this.images,
      required this.initialIndex,
      this.hintStore,
      this.onOpenPost,
      this.visionFile})
      : _mixedMedia = null,
        refresh = null;

  const ImageViewer.mixed(
      {super.key,
      required List<PostMedia> media,
      required this.initialIndex,
      this.refresh,
      this.hintStore})
      : _mixedMedia = media,
        images = const [],
        onOpenPost = null,
        visionFile = null;

  final List<PostImage> images;
  final List<PostMedia>? _mixedMedia;
  final int initialIndex;
  final LivePhotoHintStore? hintStore;
  final ValueChanged<String>? onOpenPost;
  final Future<File> Function(PostImage)? visionFile;
  final Future<PostVideo?> Function(PostVideo)? refresh;
  @override
  State<ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends State<ImageViewer> {
  ReadingStore? _mediaStore;
  String? _mediaOwner;
  int? _mediaGeneration;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_mediaStore == null) {
      _mediaStore = ReadingScope.of(context);
      _mediaOwner = _mediaStore?.owner.value;
      _mediaGeneration = _mediaStore?.generation;
    }
  }

  final _chrome = MediaViewerController();
  final _imageMenu = GlobalKey<MediaShareMenuState>();
  final _imageSave = GlobalKey<MediaSaveButtonState>();
  final _refreshedVideos = <int, PostVideo>{};
  late final _media = widget._mixedMedia ??
      widget.images.map(PostMediaImage.new).toList(growable: false);
  bool _canPanHorizontally = false, _recognizing = false;
  int _pageRevision = 0;
  late final _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  bool _hintPending = false, _showHint = false, _hintSurfaceVisible = false;
  int _hintVisibilityRevision = 0;

  @override
  void initState() {
    super.initState();
    _chrome.addListener(_updateHintVisibility);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.isCurrentOf(context) != false) {
        unawaited(AppHaptics.tap(context));
        _updateHintVisibility();
      }
    });
  }

  bool get _canShowHint =>
      mounted &&
      _chrome.showsControls &&
      _media[_index] is PostMediaImage &&
      (_media[_index] as PostMediaImage).image.isLivePhoto &&
      ModalRoute.of(context)?.isCurrent != false;

  void _updateHintVisibility() {
    final visible = _canShowHint;
    if (_hintSurfaceVisible == visible) return;
    _hintSurfaceVisible = visible;
    _hintVisibilityRevision++;
    if (visible) unawaited(_considerHint());
  }

  Future<void> _considerHint() async {
    if (_hintPending || _showHint || !_canShowHint) return;
    _hintPending = true;
    final revision = _hintVisibilityRevision;
    final allowed = await (widget.hintStore ?? LivePhotoHintStore.shared)
        .claim(isVisible: () => _canShowHint);
    if (!mounted) return;
    _hintPending = false;
    if (allowed) {
      setState(() => _showHint = true);
    } else if (revision != _hintVisibilityRevision && _canShowHint) {
      unawaited(_considerHint());
    }
  }

  @override
  void dispose() {
    _chrome.removeListener(_updateHintVisibility);
    _chrome.dispose();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_mediaStore != null)
      return ValueListenableBuilder(
          valueListenable: _mediaStore!.owner,
          builder: (context, owner, _) => owner == _mediaOwner &&
                  _mediaStore!.generation == _mediaGeneration
              ? _viewer(context)
              : Scaffold(
                  backgroundColor: Colors.black,
                  appBar: AppBar(
                    backgroundColor: Colors.black,
                    automaticallyImplyLeading: false,
                    leading: GlassCircleButton.maybeLeadingOf(context,
                        darkOverlay: true),
                  )));
    return _viewer(context);
  }

  Widget _viewer(BuildContext context) {
    final actions = switch (_media[_index]) {
      PostMediaImage(:final image) => _imageActions(image),
      PostMediaVideo(:final video) =>
        videoViewerActions(context, _chrome, _refreshedVideos[_index] ?? video),
    };
    return MediaViewerScaffold(
        controller: _chrome,
        title: Text(
          _strings(context).imageViewerPage(_index + 1, _media.length),
          style: const TextStyle(fontFeatures: _tabularFigures),
        ),
        actions: actions,
        bodyBuilder: (context, chrome) => PageView.builder(
              controller: _pages,
              // Keep the page drag from taking over a horizontal pan or
              // two-finger scale gesture.
              physics: _canPanHorizontally || chrome.isMultitouchSequence
                  ? const NeverScrollableScrollPhysics()
                  : null,
              itemCount: _media.length,
              onPageChanged: (index) {
                setState(() {
                  _index = index;
                  _pageRevision++;
                  _canPanHorizontally = false;
                });
                chrome.dismissEnabled = true;
                _updateHintVisibility();
              },
              itemBuilder: (context, index) => _page(index, chrome),
            ));
  }

  List<Widget> _imageActions(PostImage image) {
    final motion = image.isLivePhoto ? mediaUrl(image.liveVideoUrl) : null;
    final id = image.originPostId;
    final open = widget.onOpenPost;
    final VoidCallback? openOriginal =
        id != null && open != null ? () => open(id) : null;
    final label = _strings(context).profileViewOriginalPost;
    final strings = _strings(context);
    return [
      if (motion != null)
        ValueListenableBuilder<bool>(
          valueListenable: VideoPlaybackSettings.muteLivePhoto,
          builder: (context, muted, _) => GlassTopAction(
            tooltip: muted ? strings.videoUnmute : strings.videoMute,
            onPressed: () {
              unawaited(AppHaptics.selection(context));
              unawaited(VideoPlaybackSettings.setMuteLivePhoto(!muted));
            },
            icon: Icon(
              muted ? Icons.volume_off_outlined : Icons.volume_up_outlined,
            ),
          ),
        ),
      if (openOriginal != null)
        GlassTopAction(
          tooltip: label,
          onPressed: openOriginal,
          icon: const Icon(Icons.article_outlined),
        ),
      MediaSaveButton(
        key: _imageSave,
        url: image.fullUrl,
        livePhotoVideoUrl: motion,
        inGlassGroup: true,
      ),
      if (_recognizing)
        SizedBox.square(
          dimension: 40,
          child: Center(
            child: SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
                semanticsLabel: _strings(context).imageVisionScanning,
              ),
            ),
          ),
        )
      else
        MediaShareMenu(
          key: _imageMenu,
          url: image.fullUrl,
          isActive: () => !_chrome.closing,
          livePhotoVideoUrl: motion,
          onSave: () => _imageSave.currentState?.save(),
          onOpenOriginal: openOriginal,
          originalLabel: label,
          onScan: () => _recognize(image, ImageVisionOperation.barcodes),
          onRecognize: () => _recognize(image, ImageVisionOperation.text),
        ),
    ];
  }

  Future<void> _recognize(
      PostImage image, ImageVisionOperation operation) async {
    if (_recognizing || !mounted) return;
    final revision = _pageRevision;
    bool active() =>
        mounted &&
        !_chrome.closing &&
        _pageRevision == revision &&
        (_mediaStore == null ||
            (_mediaStore!.generation == _mediaGeneration &&
                _mediaStore!.owner.value == _mediaOwner));
    setState(() => _recognizing = true);
    try {
      await recognizeViewerImage(
        context,
        image,
        operation,
        active: active,
        loadFile: widget.visionFile,
      );
    } finally {
      if (mounted) setState(() => _recognizing = false);
    }
  }

  void _updateViewportState(
      int index, bool canPanHorizontally, bool canDismiss) {
    if (index != _index || !mounted) return;
    _chrome.dismissEnabled = canDismiss;
    if (canPanHorizontally == _canPanHorizontally) return;
    _canPanHorizontally = canPanHorizontally;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  Widget _page(int index, MediaViewerController chrome) {
    final active = index == _index && !chrome.closing;
    return switch (_media[index]) {
      PostMediaImage(:final image) => _GalleryImage(
          key: ValueKey(index),
          image: image,
          active: active,
          showHint: _showHint,
          chrome: chrome,
          pageController: _pages,
          pageCount: _media.length,
          onShowOptions: () => _imageMenu.currentState?.showOptions(),
          onViewportStateChanged: (canPanHorizontally, canDismiss) =>
              _updateViewportState(index, canPanHorizontally, canDismiss)),
      PostMediaVideo(:final video) => MediaVideoPlayback(
          key: ValueKey(index),
          video: video,
          active: active,
          galleryChrome: chrome,
          refresh: widget.refresh == null ? null : () => widget.refresh!(video),
          onVideoRefreshed: (fresh) =>
              setState(() => _refreshedVideos[index] = fresh)),
    };
  }
}

class _GalleryImage extends StatefulWidget {
  const _GalleryImage(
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
  State<_GalleryImage> createState() => _GalleryImageState();
}

class _GalleryHorizontalPageDragRecognizer
    extends OneSequenceGestureRecognizer {
  _GalleryHorizontalPageDragRecognizer({
    required this.canPage,
    required this.onStartDrag,
  });

  bool Function() canPage;
  Drag? Function(DragStartDetails details, VoidCallback disposeCallback)
      onStartDrag;

  int? _pointer;
  Offset? _startGlobal;
  Offset? _lastGlobal;
  VelocityTracker? _velocity;
  bool _thresholdMet = false;
  bool _accepted = false;
  Drag? _drag;

  @override
  void addPointer(PointerDownEvent event) {
    if (_pointer != null) {
      if (!_accepted) {
        resolve(GestureDisposition.rejected);
      }
      return;
    }
    if (!canPage()) return;
    _pointer = event.pointer;
    _startGlobal = event.position;
    _lastGlobal = event.position;
    _thresholdMet = false;
    _accepted = false;
    _velocity = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
    super.addPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      if (!event.synthesized) {
        _velocity?.addPosition(event.timeStamp, event.position);
      }
      if (_accepted) {
        final dx = event.position.dx - _lastGlobal!.dx;
        _lastGlobal = event.position;
        _drag?.update(DragUpdateDetails(
          sourceTimeStamp: event.timeStamp,
          delta: Offset(dx, 0),
          primaryDelta: dx,
          globalPosition: event.position,
          localPosition: event.position,
        ));
      } else {
        if (!canPage()) {
          resolve(GestureDisposition.rejected);
          stopTrackingPointer(event.pointer);
          return;
        }
        final total = event.position - _startGlobal!;
        final slop = computeHitSlop(event.kind, gestureSettings);
        if (total.dy.abs() > slop && total.dy.abs() >= total.dx.abs()) {
          resolve(GestureDisposition.rejected);
          stopTrackingPointer(event.pointer);
          return;
        }
        _lastGlobal = event.position;
        if (total.dx.abs() > slop && total.dx.abs() > total.dy.abs()) {
          _thresholdMet = true;
          resolve(GestureDisposition.accepted);
        }
      }
    } else if (event is PointerUpEvent) {
      if (_accepted) {
        var velocity = Velocity.zero;
        var primaryVelocity = 0.0;
        final estimate = _velocity?.getVelocityEstimate();
        if (estimate != null &&
            estimate.pixelsPerSecond.dx.abs() > kMinFlingVelocity &&
            estimate.offset.dx.abs() >
                computeHitSlop(event.kind, gestureSettings)) {
          final dx = estimate.pixelsPerSecond.dx
              .clamp(-kMaxFlingVelocity, kMaxFlingVelocity)
              .toDouble();
          velocity = Velocity(pixelsPerSecond: Offset(dx, 0));
          primaryVelocity = dx;
        }
        _drag?.end(DragEndDetails(
          velocity: velocity,
          primaryVelocity: primaryVelocity,
          globalPosition: event.position,
          localPosition: event.position,
        ));
        _drag = null;
      } else {
        resolve(GestureDisposition.rejected);
      }
      stopTrackingPointer(event.pointer);
    } else if (event is PointerCancelEvent) {
      _drag?.cancel();
      _drag = null;
      resolve(GestureDisposition.rejected);
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer != _pointer || _accepted || !_thresholdMet || !canPage()) {
      stopTrackingPointer(pointer);
      return;
    }
    _accepted = true;
    final start = _startGlobal!;
    _drag = onStartDrag(
      DragStartDetails(globalPosition: start, localPosition: start),
      () => _drag = null,
    );
    final current = _lastGlobal;
    if (current != null) {
      final dx = current.dx - start.dx;
      if (dx != 0) {
        _drag?.update(DragUpdateDetails(
          delta: Offset(dx, 0),
          primaryDelta: dx,
          globalPosition: current,
          localPosition: current,
        ));
      }
    }
  }

  @override
  void rejectGesture(int pointer) {
    _drag?.cancel();
    _drag = null;
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    _startGlobal = null;
    _lastGlobal = null;
    _velocity = null;
    _thresholdMet = false;
    _accepted = false;
  }

  @override
  void dispose() {
    _drag?.cancel();
    _drag = null;
    super.dispose();
  }

  @override
  String get debugDescription => 'gallery horizontal page drag';
}

class _GalleryImageState extends State<_GalleryImage>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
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
    VideoPlaybackSettings.muteLivePhoto.addListener(_syncMotionVolume);
    if (widget.active) _scheduleWarm();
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
      final clamped = clampImageTransform(_transform.value, imageSize, viewport);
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
      holding: _pressing,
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
    if (MediaQuery.disableAnimationsOf(context)) {
      _transform.value = target;
      return;
    }
    _zoomTween =
        Matrix4Tween(begin: Matrix4.copy(_transform.value), end: target);
    _zoomAnimation.forward(from: 0);
  }

  void _hold(bool holding) {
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

  VideoPlayerController? _motion;
  MediaFileLease? _motionLease;
  // Pre-warmed decoder state: `_motionLoading` while initializing,
  // `_motionReady` once the paused controller sits on frame 0, and
  // `_showMotion` only after playback has really started.
  bool _motionLoading = false, _motionReady = false, _motionFailed = false;
  bool _showMotion = false, _pressing = false;
  int _motionRequest = 0;
  Timer? _revealTimer;
  Future<void> _motionOps = Future<void>.value();

  void _scheduleWarm() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_warmMotion());
    });
  }

  /// Initializes the clip in the background so a long press can start playing
  /// at once. At most one decoder exists per active page.
  Future<void> _warmMotion({bool skipCache = false}) async {
    final url = mediaUrl(widget.image.liveVideoUrl);
    if (url == null ||
        !widget.image.isLivePhoto ||
        !widget.active ||
        _motion != null ||
        _motionLoading) return;
    final request = ++_motionRequest;
    bool current() => mounted && widget.active && request == _motionRequest;
    final store = ReadingScope.of(context);
    final owner = store?.owner.value;
    setState(() {
      _motionLoading = true;
      _motionFailed = false;
    });
    MediaFileLease? lease;
    if (!skipCache && store != null && owner != null) {
      try {
        lease = await store.media.cachedLease(owner, url);
      } catch (_) {
        lease = null; // Falls back to streaming the URL directly.
      }
    }
    if (!current() || (store != null && store.owner.value != owner)) {
      lease?.release();
      return;
    }
    _motionLease = lease;
    final muted = VideoPlaybackSettings.muteLivePhoto.value;
    unawaited(MediaSystemControl.setAudioMixWithOthers(muted));
    final options = VideoPlayerOptions(mixWithOthers: muted);
    final controller = lease != null
        ? VideoPlayerController.file(lease.file, videoPlayerOptions: options)
        : VideoPlayerController.networkUrl(Uri.parse(url),
            httpHeaders: cachedImageHeaders(url) ?? const {},
            videoPlayerOptions: options);
    _motion = controller;
    try {
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (!current() || _motion != controller) {
        if (_motion == controller) _releaseMotion();
        return;
      }
      await controller.setLooping(false);
      await controller
          .setVolume(VideoPlaybackSettings.muteLivePhoto.value ? 0.0 : 1.0);
      await controller.seekTo(Duration.zero);
      if (!current() || _motion != controller) {
        if (_motion == controller) _releaseMotion();
        return;
      }
      controller.addListener(_motionChanged);
      setState(() {
        _motionLoading = false;
        _motionReady = true;
      });
      if (_pressing) _beginPlayback();
    } catch (error) {
      final isActiveTarget = current() && _motion == controller;
      final classified = classifyPlaybackFailure(error, url: url);
      DiagnosticLog.app.record(
        DiagnosticEvent.videoPlayback,
        error is TimeoutException
            ? DiagnosticOutcome.timedOut
            : DiagnosticOutcome.failed,
        target: DiagnosticTarget.livePhoto,
        stage: lease != null ? DiagnosticStage.cache : DiagnosticStage.init,
        reason: classified.reason,
        errorType: DiagnosticLog.sanitizeErrorType(error.runtimeType.toString()),
        http: classified.http,
        path: url,
      );
      if (isActiveTarget && !skipCache && lease != null) {
        _releaseMotion();
        if (store != null && owner != null) {
          unawaited(store.evictCachedMedia(owner, url));
        }
        await _warmMotion(skipCache: true);
        return;
      }
      if (mounted && _motion == controller) _failMotion();
    }
  }

  void _failMotion() {
    _releaseMotion();
    if (mounted) setState(() => _motionFailed = true);
  }

  void _queueMotion(Future<void> Function() operation) {
    _motionOps = _motionOps.then((_) async {
      try {
        await operation();
      } catch (_) {
        /* A failing platform call is surfaced by the controller listener. */
      }
    });
  }

  void _startMotion() {
    _pressing = true;
    _hold(true);
    unawaited(AppHaptics.medium(context));
    if (_motionReady) {
      _beginPlayback();
    } else if (_motion == null && !_motionLoading) {
      unawaited(_warmMotion()); // Plays as soon as it is ready.
    }
  }

  void _syncMotionVolume() {
    final muted = VideoPlaybackSettings.muteLivePhoto.value;
    unawaited(MediaSystemControl.setAudioMixWithOthers(muted));
    final controller = _motion;
    if (controller == null || !_motionReady) return;
    final volume = muted ? 0.0 : 1.0;
    _queueMotion(() async {
      if (_motion == controller) await controller.setVolume(volume);
    });
  }

  void _beginPlayback() {
    final controller = _motion;
    if (controller == null) return;
    _queueMotion(() async {
      if (!mounted || !_pressing || _motion != controller) return;
      await controller
          .setVolume(VideoPlaybackSettings.muteLivePhoto.value ? 0.0 : 1.0);
      if (!mounted || !_pressing || _motion != controller) return;
      if (controller.value.position != Duration.zero) {
        await controller.seekTo(Duration.zero);
        if (!mounted || !_pressing || _motion != controller) return;
      }
      await controller.play();
      if (!mounted || !_pressing || _motion != controller) return;
      // The still photo stays up until a real frame is on screen.
      _revealTimer?.cancel();
      _revealTimer = Timer(const Duration(milliseconds: 80), _revealMotion);
    });
  }

  void _revealMotion() {
    final value = _motion?.value;
    if (!mounted ||
        !_pressing ||
        _showMotion ||
        value == null ||
        !value.isPlaying) return;
    setState(() => _showMotion = true);
  }

  void _motionChanged() {
    final value = _motion?.value;
    if (value == null) return;
    if (value.hasError) {
      _failMotion();
    } else if (value.isCompleted) {
      _rewindMotion();
    } else if (_pressing && value.isPlaying && value.position > Duration.zero) {
      _revealMotion();
    }
  }

  /// Pauses on frame 0 without disposing, so the next press starts at once.
  void _rewindMotion() {
    _revealTimer?.cancel();
    final controller = _motion;
    if (_showMotion && mounted) setState(() => _showMotion = false);
    if (controller == null || !_motionReady) return;
    _queueMotion(() async {
      await controller.pause();
      if (_motion == controller) await controller.seekTo(Duration.zero);
    });
  }

  void _endMotion() {
    _hold(false);
    _pressing = false;
    _rewindMotion();
  }

  void _releaseMotion() {
    _motionRequest++;
    _revealTimer?.cancel();
    final controller = _motion, lease = _motionLease;
    _motion = null;
    _motionLease = null;
    _motionLoading = _motionReady = _showMotion = _pressing = false;
    controller?.removeListener(_motionChanged);
    if (controller != null) {
      final pending = _motionOps;
      _motionOps = Future<void>.value();
      void release() {
        unawaited(pending.whenComplete(() async {
          try {
            await controller.dispose();
          } catch (_) {
            // The native player may already be gone during teardown.
          } finally {
            lease?.release();
          }
        }));
      }

      if (mounted) {
        final binding = WidgetsBinding.instance;
        binding.addPostFrameCallback((_) => release());
        binding.ensureVisualUpdate();
      } else {
        release();
      }
    } else {
      lease?.release();
    }
  }

  @override
  void didUpdateWidget(covariant _GalleryImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) {
      _zoomAnimation.stop();
      _appliedInitialFit = false;
      _userInteracted = false;
      _transform.value = Matrix4.identity();
    } else if (!oldWidget.active && widget.active) {
      _scheduleInitialFit();
    }
    if (!widget.active ||
        widget.image.liveVideoUrl != oldWidget.image.liveVideoUrl) {
      _releaseMotion();
      _motionFailed = false;
    }
    if (widget.active &&
        (!oldWidget.active ||
            widget.image.liveVideoUrl != oldWidget.image.liveVideoUrl)) {
      _scheduleWarm();
    }
  }

  @override
  void dispose() {
    VideoPlaybackSettings.muteLivePhoto.removeListener(_syncMotionVolume);
    _zoomAnimation.dispose();
    _transform.dispose();
    _releaseMotion();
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
                  return RawGestureDetector(
                  key: ValueKey(isLive),
                  behavior: HitTestBehavior.opaque,
                  gestures: {
                    LongPressGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                            LongPressGestureRecognizer>(
                      () => LongPressGestureRecognizer(
                          duration: isLive
                              ? const Duration(milliseconds: 250)
                              : kLongPressTimeout),
                      (recognizer) {
                        recognizer
                          ..onLongPressStart = (_) {
                            if (!widget.active) return;
                            if (isLive) {
                              _startMotion();
                            } else {
                              unawaited(AppHaptics.medium(context));
                              widget.onShowOptions();
                            }
                          }
                          ..onLongPressEnd = isLive ? (_) => _endMotion() : null
                          ..onLongPressCancel = isLive ? _endMotion : null;
                      },
                    ),
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.chrome.toggleControls,
                    onDoubleTapDown: _decoded == null
                        ? null
                        : (details) =>
                            _doubleTapPosition = details.localPosition,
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
                          _GalleryHorizontalPageDragRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                  _GalleryHorizontalPageDragRecognizer>(
                            () => _GalleryHorizontalPageDragRecognizer(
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
                        if (_motionReady && _motion != null)
                          IgnorePointer(
                            child: Opacity(
                              opacity: _showMotion ? 1 : 0,
                              child: ColoredBox(
                                color: Colors.black,
                                child: Center(
                                  child: AspectRatio(
                                    aspectRatio: _motion!.value.aspectRatio,
                                    child: VideoPlayer(_motion!),
                                  ),
                                ),
                              ),
                            ),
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
                  child: LiveClipPill(
                      loading: !_motionFailed &&
                          (_motionLoading || (!_motionReady && _pressing)),
                      visible: (!_motionFailed && _motionLoading) ||
                          (chromeVisible && !_showMotion),
                      showHint: widget.showHint),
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
                          onPressed: () =>
                              setState(() => _higherQuality = true),
                          style: TextButton.styleFrom(
                              foregroundColor: Colors.white),
                          child: const UiText(Copy.viewOriginal),
                        ),
                )),
        ]);
  }
}

/// Discreet bottom-right state for a Live Photo clip: shows a tiny spinner
/// while initializing, or the Live Photo icon and optional long-press hint once
/// ready. Never takes pointers, so it cannot block swipes, taps or long presses.
class LiveClipPill extends StatelessWidget {
  const LiveClipPill({
    super.key,
    required this.loading,
    required this.visible,
    this.showHint = false,
  });
  final bool loading, visible, showHint;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final baseLabel = strings?.livePhotoLabel ?? 'LIVE';
    final label = showHint && strings != null
        ? '$baseLabel · ${strings.livePhotoPlaybackHint}'
        : baseLabel;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: !visible ? 0 : (loading || showHint ? .9 : .72),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        child: Semantics(
          label: label,
          excludeSemantics: true,
          child: DecoratedBox(
            decoration: const BoxDecoration(
                color: Color(0x99000000),
                borderRadius: BorderRadius.all(Radius.circular(999))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (loading) ...[
                  const SizedBox.square(
                      dimension: 12,
                      child: CircularProgressIndicator(
                          key: ValueKey('live-clip-progress'),
                          strokeWidth: 1.5,
                          color: Colors.white70)),
                  const SizedBox(width: 6),
                ] else ...[
                  const LivePhotoSymbol(size: 16),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(label,
                      key: const ValueKey('live-clip-label'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          fontFeatures: _tabularFigures)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
