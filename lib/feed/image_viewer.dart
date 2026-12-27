import '../ui/app_ui.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import '../sharing/media_share_menu.dart';
import 'batch_media_saver.dart';
import 'feed_data.dart';
import 'image_vision.dart';
import 'live_photo_hint.dart';
import 'media_save_button.dart';
import 'saved_image_tracker.dart';
import 'media_viewer_surface.dart';
import 'video_playback_settings.dart';
import 'video_viewer.dart';

import 'viewer/gallery_image.dart';

export 'live_photo_indicator.dart' show LiveClipPill;
export 'viewer/image_geometry.dart';

const _tabularFigures = [FontFeature.tabularFigures()];

AppLocalizations _strings(BuildContext context) =>
    AppLocalizations.of(context) ??
    lookupAppLocalizations(Localizations.localeOf(context));

class ImageViewer extends StatefulWidget {
  const ImageViewer(
      {super.key,
      required this.images,
      required this.initialIndex,
      this.totalCount,
      this.loadFullMedia,
      this.hintStore,
      this.onOpenPost,
      this.visionFile})
      : _mixedMedia = null,
        refresh = null;

  const ImageViewer.mixed(
      {super.key,
      required List<PostMedia> media,
      required this.initialIndex,
      this.totalCount,
      this.loadFullMedia,
      this.refresh,
      this.hintStore})
      : _mixedMedia = media,
        images = const [],
        onOpenPost = null,
        visionFile = null;

  final List<PostImage> images;
  final List<PostMedia>? _mixedMedia;
  final int initialIndex;
  final int? totalCount;
  final Future<List<PostMedia>?> Function()? loadFullMedia;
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
    if (!_initialized) {
      _initialized = true;
      _mediaStore = ReadingScope.of(context);
      _mediaOwner = _mediaStore?.owner.value;
      _mediaGeneration = _mediaStore?.generation;
      final loader = widget.loadFullMedia;
      if (loader != null && _displayTotal > _media.length) {
        unawaited(_hydrateFullMedia(loader));
      }
    }
  }

  final _chrome = MediaViewerController();
  final _imageMenu = GlobalKey<MediaShareMenuState>();
  final _imageSave = GlobalKey<MediaSaveButtonState>();
  final _refreshedVideos = <int, PostVideo>{};
  bool _initialized = false, _hydrationFailed = false;
  late List<PostMedia> _media = List<PostMedia>.of(
      widget._mixedMedia ?? widget.images.map(PostMediaImage.new),
      growable: false);
  int get _displayTotal => _hydrationFailed || widget.loadFullMedia == null
      ? _media.length
      : math.max(widget.totalCount ?? 0, _media.length);

  Future<void> _hydrateFullMedia(
      Future<List<PostMedia>?> Function() loader) async {
    List<PostMedia>? loaded;
    try {
      loaded = await loader();
    } catch (_) {
      // Keep the original pages available offline.
    }
    if (!mounted ||
        _chrome.closing ||
        (_mediaStore != null &&
            (_mediaStore!.owner.value != _mediaOwner ||
                _mediaStore!.generation != _mediaGeneration))) return;
    final items = loaded;
    setState(() {
      if (items != null && items.length > _media.length) {
        _media = List<PostMedia>.unmodifiable(items);
      }
      _hydrationFailed = _media.length < (widget.totalCount ?? 0);
    });
    _updateHintVisibility();
  }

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

  List<MediaShareExtraAction> _batchSaveActions(BuildContext context) {
    final galleryImages = collectGalleryOriginalImages(_media);
    if (galleryImages.length < 2) return const [];
    final strings = _strings(context);
    return [
      MediaShareExtraAction(
        label: strings.mediaSaveAllOriginalsCount(galleryImages.length),
        icon: Icons.collections_outlined,
        onSelected: () => saveAllOriginalImages(context, galleryImages),
      ),
    ];
  }

  Widget _viewer(BuildContext context) {
    final actions = switch (_media[_index]) {
      PostMediaImage(:final image) => _imageActions(image),
      PostMediaVideo(:final video) => videoViewerActions(
          context,
          _chrome,
          _refreshedVideos[_index] ?? video,
          extraActionsBuilder: _batchSaveActions,
        ),
    };
    return MediaViewerScaffold(
        controller: _chrome,
        title: Text(
          _strings(context).imageViewerPage(_index + 1, _displayTotal),
          style: const TextStyle(fontFeatures: _tabularFigures),
        ),
        actions: actions,
        bodyBuilder: (context, chrome) => PageView.builder(
              controller: _pages,
              // Keep the page drag from taking over a horizontal pan or
              // two-finger scale gesture.
              physics: _canPanHorizontally ||
                      chrome.isMultitouchSequence ||
                      chrome.isLandscapeFullscreen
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
    final original = resolveOriginalImageUrl(image);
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
        url: original,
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
          url: original,
          isActive: () => !_chrome.closing,
          livePhotoVideoUrl: motion,
          onSave: () => _imageSave.currentState?.save(),
          onOpenOriginal: openOriginal,
          originalLabel: label,
          onScan: () => _recognize(image, ImageVisionOperation.barcodes),
          onRecognize: () => _recognize(image, ImageVisionOperation.text),
          extraActionsBuilder: _batchSaveActions,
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
      PostMediaImage(:final image) => GalleryImage(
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
