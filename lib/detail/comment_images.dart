import 'package:material_ui/material_ui.dart';

import '../feed/feed_data.dart';
import '../feed/image_viewer.dart';
import '../feed/media_viewer_surface.dart';
import '../feed/post_card.dart';
import '../ui/app_theme_data.dart' show appBadgeRadius;
import '../l10n/app_localizations.dart';

class CommentImages extends StatelessWidget {
  const CommentImages({
    super.key,
    required this.images,
    this.maxSingleWidth = 136,
    this.maxTwoWidth = 228,
    this.maxMultiWidth = 252,
    this.padding = const EdgeInsets.only(top: 6),
  });

  final List<PostImage> images;
  final double maxSingleWidth, maxTwoWidth, maxMultiWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final maxWidth = switch (images.length) {
      1 => maxSingleWidth,
      2 => maxTwoWidth,
      _ => maxMultiWidth,
    };
    return Padding(
      padding: padding,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        widthFactor: 1,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: PostImages(images: images, squarePreview: true),
        ),
      ),
    );
  }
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
