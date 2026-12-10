import '../ui/app_ui.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart'
    show LongPressGestureRecognizer, kLongPressTimeout;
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
  bool _zoomed = false, _recognizing = false;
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
              // Keep the page drag from taking over a two-finger scale gesture.
              physics: _zoomed || chrome.isMultitouchSequence
                  ? const NeverScrollableScrollPhysics()
                  : null,
              itemCount: _media.length,
              onPageChanged: (index) {
                setState(() {
                  _index = index;
                  _pageRevision++;
                  _zoomed = false;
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

  Widget _page(int index, MediaViewerController chrome) {
    final active = index == _index && !chrome.closing;
    return switch (_media[index]) {
      PostMediaImage(:final image) => _GalleryImage(
          key: ValueKey(index),
          image: image,
          active: active,
          showHint: _showHint,
          chrome: chrome,
          onShowOptions: () => _imageMenu.currentState?.showOptions(),
          onZoomChanged: (zoomed) {
            if (index != _index || zoomed == _zoomed) return;
            setState(() => _zoomed = zoomed);
            chrome.dismissEnabled = !zoomed;
          }),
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
      required this.onShowOptions,
      required this.onZoomChanged});
  final PostImage image;
  final bool active, showHint;
  final MediaViewerController chrome;
  final VoidCallback onShowOptions;
  final ValueChanged<bool> onZoomChanged;
  @override
  State<_GalleryImage> createState() => _GalleryImageState();
}

class _GalleryImageState extends State<_GalleryImage>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final _zoomAnimation = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 200));
  Matrix4Tween? _zoomTween;
  Offset _doubleTapPosition = Offset.zero;
  DecodedImageDetails? _decoded;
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

  void _zoomChanged() {
    if (widget.active)
      widget.onZoomChanged(_transform.value.getMaxScaleOnAxis() > 1.01);
  }

  void _doubleTap(Size viewport) {
    _zoomAnimation.stop();
    final target = Matrix4.identity();
    if (_transform.value.getMaxScaleOnAxis() <= 1.05) {
      final decoded = _decoded;
      if (decoded == null) return;
      const scale = 2.5;
      final scenePoint = _transform.toScene(_doubleTapPosition);
      final fitted = applyBoxFit(
        BoxFit.contain,
        Size(decoded.width.toDouble(), decoded.height.toDouble()),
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
    if (widget.active)
      widget.chrome.dismissEnabled =
          !holding && _transform.value.getMaxScaleOnAxis() <= 1.01;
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
      unawaited(pending.whenComplete(() async {
        try {
          await controller.dispose();
        } finally {
          lease?.release();
        }
      }));
    } else {
      lease?.release();
    }
  }

  @override
  void didUpdateWidget(covariant _GalleryImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) {
      _zoomAnimation.stop();
      _transform.value = Matrix4.identity();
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
                builder: (context, constraints) => RawGestureDetector(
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
                      onInteractionStart: (_) => _zoomAnimation.stop(),
                      panEnabled: _transform.value.getMaxScaleOnAxis() > 1.01,
                      minScale: 1,
                      maxScale: 4,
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
                            if (_decoded != details)
                              setState(() => _decoded = details);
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
