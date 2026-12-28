import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import '../l10n/app_localizations.dart';
import '../reading/reading_store.dart';
import '../ui/app_ui.dart';
import 'post_share_poster.dart';

enum PostShareExportAction { save, share }

typedef PosterOptionUpdater = void Function({
  PosterBackground? background,
  bool? stackImages,
  bool? showImages,
  bool? showCounts,
  bool? showQr,
  bool? includeHotComments,
});

WeiboPost supplementSharePost(WeiboPost detail, WeiboPost existing) {
  if (detail.id != existing.id ||
      (detail.authorUid != null &&
          existing.authorUid != null &&
          detail.authorUid != existing.authorUid)) {
    return detail;
  }
  final text = (!existing.isLongText && detail.isLongText) ||
          (detail.text.isEmpty && existing.text.isNotEmpty)
      ? existing
      : detail;
  final media = reconcilePostMedia(detail, existing);
  final quoted = media.retweet;
  final previousQuote = existing.retweet;
  return WeiboPost(
    id: detail.id,
    author: detail.authorUid == null && existing.author.isNotEmpty
        ? existing.author
        : detail.author,
    authorUid: detail.authorUid ?? existing.authorUid,
    identity: detail.identity.supplementFrom(existing.identity),
    avatarUrl: detail.avatarUrl ?? existing.avatarUrl,
    text: text.text,
    isLongText: text.isLongText,
    mentionLinks: text.mentionLinks,
    shortLinks: text.shortLinks,
    emojiImages: {...existing.emojiImages, ...detail.emojiImages},
    superTopicLinks: text.superTopicLinks,
    rawTime: detail.rawTime.isEmpty ? existing.rawTime : detail.rawTime,
    createdAt: detail.createdAt ?? existing.createdAt,
    source: detail.source.isEmpty ? existing.source : detail.source,
    region: detail.region.isEmpty ? existing.region : detail.region,
    mediaItems: media.mediaItems,
    hasStructuredMedia: media.hasStructuredMedia,
    retweet: switch ((quoted, previousQuote)) {
      (final current?, final previous?) =>
        supplementSharePost(current, previous),
      _ => quoted ?? previousQuote,
    },
    reposts: detail.reposts,
    comments: detail.comments,
    likes: detail.likes,
  );
}

class PostSharePreviewCanvas extends StatelessWidget {
  const PostSharePreviewCanvas({
    super.key,
    required this.boundaryKey,
    required this.canvasKey,
    required this.post,
    required this.options,
    required this.hotComments,
    required this.exportPixelRatio,
    required this.store,
    required this.isActive,
  });

  final GlobalKey boundaryKey;
  final GlobalKey canvasKey;
  final WeiboPost post;
  final ValueListenable<PosterOptions> options;
  final List<DetailEntry> hotComments;
  final double exportPixelRatio;
  final ReadingStore? store;
  final bool Function() isActive;

  static const _scrollPadding = EdgeInsets.symmetric(vertical: 12);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = (constraints.maxWidth - 24).clamp(1.0, 510.0);
        return ColoredBox(
          color: scheme.surfaceContainerLow,
          child: SizedBox.expand(
            child: SingleChildScrollView(
              padding: _scrollPadding,
              child: Center(
                child: SizedBox(
                  width: available,
                  child: FittedBox(
                    fit: BoxFit.fitWidth,
                    alignment: Alignment.topCenter,
                    child: RepaintBoundary(
                      key: boundaryKey,
                      child: ValueListenableBuilder<PosterOptions>(
                        valueListenable: options,
                        builder: (_, currentOptions, __) => PostSharePoster(
                          key: canvasKey,
                          post: post,
                          options: currentOptions,
                          hotComments: hotComments,
                          exportPixelRatio: exportPixelRatio,
                          store: store,
                          isActive: isActive,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class PostShareOptionsSheet extends StatelessWidget {
  const PostShareOptionsSheet({
    super.key,
    required this.optionsListenable,
    required this.multiImageListenable,
    required this.strings,
    required this.onUpdate,
  });

  final ValueListenable<PosterOptions> optionsListenable;
  final ValueListenable<bool> multiImageListenable;
  final AppLocalizations strings;
  final PosterOptionUpdater onUpdate;

  static const _sheetPadding =
      EdgeInsets.fromLTRB(appPageGutter, 0, appPageGutter, 12);
  static const _titlePadding = EdgeInsets.fromLTRB(12, 0, 12, 8);
  static const _swatchesPadding = EdgeInsets.fromLTRB(8, 0, 8, 12);
  static const _swatchPlaceholder = SizedBox(width: 20, height: 20);
  static const _swatchSelectedIcon = Icon(Icons.check, size: 20);
  static const _darkSwatchForeground = Color(0xff25262b);

  static PosterBackground _defaultBackground(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? PosterBackground.dark
          : PosterBackground.white;

  @override
  Widget build(BuildContext context) => AppSheetBody(
        padding: _sheetPadding,
        child: ValueListenableBuilder<PosterOptions>(
          valueListenable: optionsListenable,
          builder: (context, options, _) => ValueListenableBuilder<bool>(
            valueListenable: multiImageListenable,
            builder: (context, multiImage, _) {
              final theme = Theme.of(context);
              final scheme = theme.colorScheme;
              final background =
                  options.background ?? _defaultBackground(context);
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: _titlePadding,
                    child: Text(
                      strings.posterBackground,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  Padding(
                    padding: _swatchesPadding,
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        for (final choice in PosterBackground.values)
                          IconButton(
                            tooltip: choice.label(strings),
                            isSelected: choice == background,
                            style: IconButton.styleFrom(
                              backgroundColor: choice.color,
                              foregroundColor: choice == PosterBackground.dark
                                  ? Colors.white
                                  : _darkSwatchForeground,
                              side: BorderSide(
                                color: choice == background
                                    ? scheme.primary
                                    : scheme.outlineVariant,
                                width: choice == background ? 2 : 1,
                              ),
                            ),
                            onPressed: () {
                              unawaited(AppHaptics.selection(context));
                              onUpdate(background: choice);
                            },
                            icon: _swatchPlaceholder,
                            selectedIcon: _swatchSelectedIcon,
                          ),
                      ],
                    ),
                  ),
                  AppSection(
                    children: [
                      AppSwitchRow(
                        title: strings.posterStackImages,
                        value: options.showImages &&
                            multiImage &&
                            options.stackImages,
                        onChanged: options.showImages && multiImage
                            ? (value) => onUpdate(stackImages: value)
                            : null,
                      ),
                      AppSwitchRow(
                        title: strings.posterShowImages,
                        value: options.showImages,
                        onChanged: (value) => onUpdate(showImages: value),
                      ),
                      AppSwitchRow(
                        title: strings.posterCounts,
                        value: options.showCounts,
                        onChanged: (value) => onUpdate(showCounts: value),
                      ),
                      AppSwitchRow(
                        title: strings.posterIncludeHotComments,
                        value: options.includeHotComments,
                        onChanged: (value) =>
                            onUpdate(includeHotComments: value),
                      ),
                      AppSwitchRow(
                        title: strings.posterQr,
                        value: options.showQr,
                        onChanged: (value) => onUpdate(showQr: value),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      );
}

class PostShareBottomBar extends StatelessWidget {
  const PostShareBottomBar({
    super.key,
    required this.shareButtonKey,
    required this.enabled,
    required this.exporting,
    required this.saveLabel,
    required this.shareLabel,
    required this.onSave,
    required this.onShare,
  });

  final GlobalKey shareButtonKey;
  final bool enabled;
  final PostShareExportAction? exporting;
  final String saveLabel;
  final String shareLabel;
  final VoidCallback onSave;
  final VoidCallback onShare;

  static const _barMinimumPadding = EdgeInsets.fromLTRB(12, 8, 12, 8);
  static const _buttonGap = SizedBox(width: 8);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      minimum: _barMinimumPadding,
      child: Row(
        children: [
          Expanded(
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.surfaceContainerHighest,
                foregroundColor: scheme.onSurface,
              ),
              onPressed: enabled ? onSave : null,
              child: _PostShareActionLabel(
                busy: exporting == PostShareExportAction.save,
                label: saveLabel,
              ),
            ),
          ),
          _buttonGap,
          Expanded(
            child: FilledButton(
              key: shareButtonKey,
              onPressed: enabled ? onShare : null,
              child: _PostShareActionLabel(
                busy: exporting == PostShareExportAction.share,
                label: shareLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PostShareActionLabel extends StatelessWidget {
  const _PostShareActionLabel({
    required this.busy,
    required this.label,
  });

  final bool busy;
  final String label;

  @override
  Widget build(BuildContext context) => busy
      ? SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            semanticsLabel: label,
          ),
        )
      : Text(label, textAlign: TextAlign.center);
}
