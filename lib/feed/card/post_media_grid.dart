import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../feed_data.dart';
import '../floating_video_overlay.dart';
import '../image_viewer.dart';
import '../live_photo_indicator.dart';
import '../media_viewer_surface.dart';
import '../post_videos.dart';
import '../timeline_image_settings.dart';

class PostImages extends StatelessWidget {
  const PostImages(
      {super.key,
      required this.images,
      this.totalCount,
      this.loadFullMedia,
      this.detailLayout = false,
      this.squarePreview = false,
      this.timelineImages = false});
  final List<PostImage> images;
  final int? totalCount;
  final Future<List<PostMedia>?> Function()? loadFullMedia;
  final bool detailLayout;
  final bool squarePreview;
  final bool timelineImages;

  @override
  Widget build(BuildContext context) => PostMediaGrid(
        media: [for (final image in images) PostMediaImage(image)],
        images: images,
        totalCount: totalCount,
        loadFullMedia: loadFullMedia,
        detailLayout: detailLayout,
        squarePreview: squarePreview,
        timelineImages: timelineImages,
      );
}

/// Mixed image/video grid shared by [PostImages] and the post card body.
/// Not re-exported by `post_card.dart`; only card modules use it directly.
class PostMediaGrid extends StatefulWidget {
  const PostMediaGrid({
    super.key,
    required this.media,
    this.images,
    this.totalCount,
    this.loadFullMedia,
    this.detailLayout = false,
    this.squarePreview = false,
    this.timelineImages = false,
    this.refresh,
  });

  final List<PostMedia> media;
  final List<PostImage>? images;
  final int? totalCount;
  final Future<List<PostMedia>?> Function()? loadFullMedia;
  final bool detailLayout, squarePreview, timelineImages;
  final Future<PostVideo?> Function(PostVideo)? refresh;

  @override
  State<PostMediaGrid> createState() => _PostMediaGridState();
}

class _PostMediaGridState extends State<PostMediaGrid> {
  final _failedCells = <int>{};
  final _cellRetryGenerations = <int, int>{};

  @override
  void didUpdateWidget(PostMediaGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final count = widget.media.length;
    if (count < oldWidget.media.length) {
      _failedCells.removeWhere((index) => index >= count);
      _cellRetryGenerations.removeWhere((index, _) => index >= count);
    }
  }

  Widget _withOverflow(int extraCount, Widget child) {
    if (extraCount <= 0) return child;
    return Stack(fit: StackFit.expand, children: [
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: ColoredBox(
            key: const ValueKey('post-media-overflow-badge'),
            color: Colors.black.withValues(alpha: 0.45),
            child: Center(
              child: Text('+$extraCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  )),
            ),
          ),
        ),
      ),
    ]);
  }

  bool _isLongImage(PostImage image) =>
      (image.width ?? 0) > 0 && (image.height ?? 0) >= 2 * image.width!;

  Widget _image(BuildContext context, int cellIndex, PostImage image,
      String url, BoxFit fit, Alignment alignment, int cacheWidth) {
    final candidates = <String>[
      url,
      if (url != image.thumbnailUrl) image.thumbnailUrl,
      if (url != image.viewerUrl && image.viewerUrl != image.thumbnailUrl)
        image.viewerUrl,
      if (image.fullUrl != url &&
          image.fullUrl != image.thumbnailUrl &&
          image.fullUrl != image.viewerUrl)
        image.fullUrl,
    ];
    final unique = <String>[];
    for (final candidate in candidates) {
      if (!unique.contains(candidate)) unique.add(candidate);
    }
    return _imageChain(
        context, cellIndex, unique, 0, fit, alignment, cacheWidth);
  }

  Widget _imageChain(BuildContext context, int cellIndex, List<String> urls,
      int index, BoxFit fit, Alignment alignment, int cacheWidth) {
    final url = urls[index];
    if (index + 1 >= urls.length) {
      return _thumbnail(context, cellIndex, url, fit, alignment, cacheWidth);
    }
    final surface = Theme.of(context).colorScheme.surfaceContainerLow;
    final placeholder = ColoredBox(color: surface);
    return CachedImage(url,
        key: ValueKey(url),
        retryGeneration: _cellRetryGenerations[cellIndex] ?? 0,
        thumbnail: true,
        fit: fit,
        alignment: alignment,
        cacheWidth: cacheWidth,
        placeholder: placeholder,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : placeholder,
        errorBuilder: (context, _, __) => _imageChain(
            context, cellIndex, urls, index + 1, fit, alignment, cacheWidth));
  }

  Widget _thumbnail(BuildContext context, int cellIndex, String url, BoxFit fit,
      Alignment alignment, int cacheWidth) {
    final surface = Theme.of(context).colorScheme.surfaceContainerLow;
    final placeholder = ColoredBox(color: surface);
    return CachedImage(url,
        key: ValueKey(url),
        retryGeneration: _cellRetryGenerations[cellIndex] ?? 0,
        thumbnail: true,
        fit: fit,
        alignment: alignment,
        cacheWidth: cacheWidth,
        placeholder: placeholder,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : placeholder,
        errorBuilder: (_, __, ___) {
          _failedCells.add(cellIndex);
          return ColoredBox(
              color: surface,
              child: const Center(
                  child: Icon(Icons.broken_image_outlined, size: 28)));
        });
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    final images = widget.images;
    final refresh = widget.refresh;
    final detailLayout = widget.detailLayout;
    final squarePreview = widget.squarePreview;
    if (media.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, constraints) {
      final settings = (widget.timelineImages || detailLayout)
          ? TimelineImageScope.of(context)
          : null;
      final visibleMedia =
          !detailLayout && media.length > 9 ? media.sublist(0, 9) : media;
      final count = visibleMedia.length;
      final total = math.max(widget.totalCount ?? 0, media.length);
      final extraCount = !detailLayout && count >= 9 ? total - count : 0;
      final loader =
          !detailLayout && total > media.length ? widget.loadFullMedia : null;
      const spacing = 4.0;
      final squareSingle = count == 1 &&
          !detailLayout &&
          widget.timelineImages &&
          settings?.squareSingleImage == true;
      final columns = switch (count) {
        1 => squareSingle ? 2 : 1,
        2 || 4 => 2,
        _ => 3,
      };
      final cellWidth = columns == 1
          ? constraints.maxWidth.clamp(1.0, double.infinity).toDouble()
          : ((constraints.maxWidth - (columns - 1) * spacing) / columns)
              .floorToDouble()
              .clamp(1.0, double.infinity);
      final first = switch (media.first) {
        PostMediaImage(:final image) => image,
        PostMediaVideo() => null,
      };
      final hasDimensions = (first?.width ?? 0) > 0 && (first?.height ?? 0) > 0;
      final ratio = hasDimensions ? first!.width! / first.height! : 1.3;
      final detailSingle = detailLayout && count == 1;
      final longImage = count == 1 && first != null && _isLongImage(first);
      final width = cellWidth;
      final height = count != 1 || squareSingle || squarePreview || longImage
          ? width
          : detailSingle
              ? width / ratio
              : (width / ratio).clamp(160.0, 360.0);
      final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context))
          .round()
          .clamp(1, 1200);
      int imageCacheWidth(PostImage image) {
        final w = image.width;
        final h = image.height;
        if (w == null || h == null || w <= 0 || h <= w * 2.5) {
          return cacheWidth;
        }
        final bounded = math.sqrt(1600 * 1600 * w / h).floor();
        final minWidth = math.min(360, cacheWidth);
        return bounded.clamp(minWidth, cacheWidth);
      }

      final imageOccurrences = <String, int>{};
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final (index, item) in visibleMedia.indexed)
            SizedBox(
              key: switch (item) {
                PostMediaImage(:final image) => ValueKey((
                    image.thumbnailUrl,
                    imageOccurrences.update(
                        image.thumbnailUrl, (count) => count + 1,
                        ifAbsent: () => 0),
                  )),
                PostMediaVideo() => ValueKey('post-media-$index'),
              },
              width: width,
              height: height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(appMediaThumbRadius),
                child: InkWell(
                  onTap: () {
                    if (item is PostMediaVideo) {
                      FloatingVideoManager.instance.close();
                    }
                    Navigator.of(context)
                        .push(MediaViewerRoute<void>(
                      builder: (_) => images == null
                          ? ImageViewer.mixed(
                              media: media,
                              totalCount: detailLayout ? media.length : total,
                              loadFullMedia: loader,
                              initialIndex: index,
                              refresh: refresh)
                          : ImageViewer(
                              images: images,
                              initialIndex: index,
                              totalCount: detailLayout ? media.length : total,
                              loadFullMedia: loader),
                    ))
                        .whenComplete(() {
                      if (mounted && _failedCells.remove(index)) {
                        setState(() {
                          _cellRetryGenerations[index] =
                              (_cellRetryGenerations[index] ?? 0) + 1;
                        });
                      }
                    });
                  },
                  child: _withOverflow(
                      index == count - 1 ? extraCount : 0,
                      switch (item) {
                        PostMediaImage(:final image) => LivePhotoIndicator(
                            image: image,
                            showGif: true,
                            child: _image(
                              context,
                              index,
                              image,
                              settings?.imageUrl(image) ?? image.thumbnailUrl,
                              BoxFit.cover,
                              _isLongImage(image)
                                  ? Alignment.topCenter
                                  : Alignment.center,
                              imageCacheWidth(image),
                            ),
                          ),
                        PostMediaVideo(:final video) => Tooltip(
                            message: ui(context, Copy.playVideo),
                            child: PostVideoCover(
                              video: video,
                              compact: true,
                              cover: video.coverUrl == null
                                  ? null
                                  : _thumbnail(
                                      context,
                                      index,
                                      video.coverUrl!,
                                      BoxFit.cover,
                                      Alignment.center,
                                      cacheWidth),
                            ),
                          ),
                      }),
                ),
              ),
            ),
        ],
      );
    });
  }
}
