import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../feed/feed_data.dart';
import '../feed/image_viewer.dart';
import '../feed/media_viewer_surface.dart';
import '../feed/live_photo_indicator.dart';
import '../feed/timeline_image_settings.dart';
import '../reading/cached_image.dart';
import '../ui/app_theme_data.dart' show appBadgeRadius;
import '../l10n/app_localizations.dart';

String resolveCommentThumbUrl(PostImage image, {bool useLargerImages = false}) {
  if (useLargerImages) return image.viewerUrl;
  final uri = Uri.tryParse(image.thumbnailUrl);
  const sizes = {'thumbnail', 'thumb150', 'thumb180', 'wap180', 'square'};
  if (uri == null ||
      !(uri.host == 'sinaimg.cn' || uri.host.endsWith('.sinaimg.cn')) ||
      uri.pathSegments.isEmpty ||
      !sizes.contains(uri.pathSegments.first)) {
    return image.thumbnailUrl;
  }
  return uri.replace(pathSegments: ['orj360', ...uri.pathSegments.skip(1)])
      .toString();
}

class CommentImages extends StatefulWidget {
  const CommentImages({
    super.key,
    required this.images,
    this.size = 54,
    this.padding = EdgeInsets.zero,
  });

  final List<PostImage> images;
  final double size;
  final EdgeInsetsGeometry padding;

  @override
  State<CommentImages> createState() => _CommentImagesState();
}

class _CommentImagesState extends State<CommentImages> {
  int _retryGeneration = 0;
  bool _hadError = false;

  Future<void> _open() async {
    await openCommentImages(context, widget.images, initialIndex: 0);
    if (mounted && _hadError) {
      setState(() {
        _hadError = false;
        _retryGeneration++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.images.isEmpty) return const SizedBox.shrink();
    final cover = widget.images.first;
    final useLarger = TimelineImageScope.of(context)?.useLargerImages == true;
    final primary = resolveCommentThumbUrl(cover, useLargerImages: useLarger);
    final urls = {primary, cover.thumbnailUrl, cover.viewerUrl, cover.fullUrl}
        .toList(growable: false);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final surface = colors.surfaceContainerLow;
    final placeholder = ColoredBox(color: surface);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final radius = BorderRadius.circular(8);

    Widget candidate(int index) {
      final url = urls[index];
      final isAnimatedGif = cover.isGif || url.toLowerCase().contains('.gif');
      final cacheWidth = isAnimatedGif
          ? null
          : (widget.size * ratio * 2).round().clamp(180, 640);
      return CachedImage(
        url,
        key: ValueKey(url),
        retryGeneration: _retryGeneration,
        thumbnail: true,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        placeholder: placeholder,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : placeholder,
        errorBuilder: (_, __, ___) {
          if (index + 1 < urls.length) return candidate(index + 1);
          _hadError = true;
          return Icon(Icons.broken_image_outlined, color: colors.onSurfaceVariant);
        },
      );
    }

    return Padding(
      padding: widget.padding,
      child: SizedBox.square(
        dimension: widget.size,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: dark ? 0.55 : 0.65),
              width: 0.5,
            ),
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Material(
              color: surface,
              child: InkWell(
                onTap: () => unawaited(_open()),
                child: Stack(fit: StackFit.expand, children: [
                  LivePhotoIndicator(
                    image: cover,
                    showGif: true,
                    child: candidate(0),
                  ),
                  if (widget.images.length > 1)
                    PositionedDirectional(
                      bottom: 3.5,
                      end: 3.5,
                      child: IgnorePointer(
                        child: _CommentCountBadge(
                          extraCount: widget.images.length - 1,
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CommentCountBadge extends StatelessWidget {
  const _CommentCountBadge({required this.extraCount});

  final int extraCount;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: const Color(0xB8000000),
          borderRadius: BorderRadius.circular(4),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: Text('+$extraCount',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              height: 1.1,
            )),
      );
}

class CommentPureImageLabel extends StatelessWidget {
  const CommentPureImageLabel({super.key, required this.images, this.style});

  final List<PostImage> images;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final label = images.length == 1
        ? strings.viewCommentImages
        : strings.viewCommentImagesCount(images.length);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => unawaited(openCommentImages(context, images)),
      child: Text.rich(TextSpan(
        style: style ?? theme.textTheme.bodyMedium?.copyWith(height: 1.4),
        children: [
          TextSpan(text: '${strings.imageCommentPlaceholder} '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 2),
              child: Icon(Icons.image_outlined, size: 15, color: colors.primary),
            ),
          ),
          TextSpan(text: label, style: TextStyle(color: colors.primary)),
        ],
      )),
    );
  }
}

class CommentImageHeader extends StatelessWidget {
  const CommentImageHeader({super.key, required this.children, this.thumbnail});

  final List<Widget> children;
  final CommentImages? thumbnail;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
          if (thumbnail != null) thumbnail!,
        ],
      );
}

Future<void> openCommentImages(BuildContext context, List<PostImage> images,
    {int initialIndex = 0}) async {
  await Navigator.of(context).push(MediaViewerRoute<void>(
    builder: (_) => ImageViewer(images: images, initialIndex: initialIndex),
  ));
}

class CommentInlineImageChip extends StatelessWidget {
  const CommentInlineImageChip({super.key, required this.images, this.onTap});

  final List<PostImage> images;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (images.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final radius = BorderRadius.circular(appBadgeRadius);
    return Material(
      color: primary.withValues(alpha: 0.10),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap ?? () => openCommentImages(context, images),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.image_outlined, size: 13, color: primary),
            const SizedBox(width: 3),
            Flexible(
                child: Text(
                    images.length == 1
                        ? strings.viewCommentImages
                        : strings.viewCommentImagesCount(images.length),
                    style:
                        theme.textTheme.labelSmall?.copyWith(color: primary))),
          ]),
        ),
      ),
    );
  }
}
