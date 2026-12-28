import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/comment_images.dart';
import 'package:flutterweibo/detail/comment_like_menu.dart';
import 'package:flutterweibo/detail/entry_meta_line.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/filtered_content.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/feed/post_card.dart' show openInlineImageLink;
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/reading/reading_text_settings.dart';
import 'package:flutterweibo/ui/app_loading_indicator.dart';
import 'package:flutterweibo/ui/app_theme_data.dart'
    show appCardDividerColor, appInputRadius;

class DetailThreadActionButton extends StatelessWidget {
  const DetailThreadActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.leading,
    this.trailing,
  });

  final Object label;
  final VoidCallback? onPressed;
  final Widget? leading;
  final Widget? trailing;

  static const _tabularStyle =
      TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

  @override
  Widget build(BuildContext context) => TextButton(
        style: TextButton.styleFrom(
          padding: const EdgeInsetsDirectional.only(end: 8),
          minimumSize: const Size(0, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onPressed,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          Flexible(child: UiText(label, style: _tabularStyle)),
          if (trailing != null) trailing!,
        ]),
      );
}

class DetailReplyPreviewRow extends StatelessWidget {
  const DetailReplyPreviewRow({
    super.key,
    required this.reply,
    required this.postAuthorUid,
    required this.onTap,
  });

  final DetailEntry reply;
  final String? postAuthorUid;
  final VoidCallback onTap;

  static const _authorBadgeGap = SizedBox(width: 3);
  static const _compactAuthorBadge = PostAuthorBadge(compact: true);
  static const _fallbackBodyStyle = TextStyle(fontSize: 12);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final readingSettings = ReadingTextScope.of(context);
    final textScaler = readingSettings?.value.scaler;
    final baseStyle =
        (theme.textTheme.bodySmall ?? _fallbackBodyStyle).copyWith(height: 1.5);
    final fontSize = baseStyle.fontSize ?? 12;
    final previewStrut = StrutStyle(
      fontFamily: baseStyle.fontFamily,
      fontFamilyFallback: baseStyle.fontFamilyFallback,
      fontSize: fontSize,
      height: 1.5,
      forceStrutHeight: true,
      leadingDistribution: TextLeadingDistribution.even,
    );
    final hasText = reply.text.isNotEmpty;
    final isReplyAuthor = isSameWeiboUid(reply.uid, postAuthorUid);
    final factor = readingSettings?.value.factor ?? 1.0;
    final authorMaxWidth = isReplyAuthor
        ? math.min(184.0, 140.0 * factor)
        : math.min(144.0, 104.0 * factor);
    final zh = Localizations.maybeLocaleOf(context)?.languageCode == 'zh';
    final colon = zh ? '：' : (hasText ? ': ' : ':');
    final authorStyle = baseStyle.copyWith(fontWeight: FontWeight.w600);
    final authorName = SafeEmojiText(
      isReplyAuthor ? reply.author : '${reply.author}$colon',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: authorStyle,
      strutStyle: previewStrut,
      textScaler: textScaler,
    );
    return FilteredContent(
      identity: 'reply:${reply.id}',
      match: (filters) =>
          filters.matchAccount(reply.uid) ?? filters.matchText(reply.text),
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: hasText
                ? CrossAxisAlignment.baseline
                : CrossAxisAlignment.center,
            textBaseline: hasText ? TextBaseline.alphabetic : null,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: authorMaxWidth),
                child: isReplyAuthor
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(child: authorName),
                          _authorBadgeGap,
                          _compactAuthorBadge,
                          Text(
                            colon,
                            style: authorStyle,
                            strutStyle: previewStrut,
                            textScaler: textScaler,
                          ),
                        ],
                      )
                    : authorName,
              ),
              if (hasText)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EmojiText(
                        reply.text,
                        mentions: reply.mentionLinks,
                        superTopicLinks: reply.superTopicLinks,
                        observed: reply.emojiImages,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: baseStyle,
                        strutStyle: previewStrut,
                      ),
                      if (reply.images.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: CommentInlineImageChip(images: reply.images),
                        ),
                    ],
                  ),
                )
              else if (reply.images.isNotEmpty)
                Flexible(child: CommentInlineImageChip(images: reply.images)),
            ],
          ),
        ),
      ),
    );
  }
}

class DetailInlineThreadPreview extends StatelessWidget {
  const DetailInlineThreadPreview({
    super.key,
    required this.entryId,
    required this.postAuthorUid,
    required this.shownReplies,
    required this.totalCount,
    required this.inlineSubCommentLimit,
    required this.strings,
    required this.onOpenThread,
    required this.onOpenPreviewMenu,
    required this.onOpenDrawer,
    required this.onExpand,
  });

  final String entryId;
  final String? postAuthorUid;
  final List<DetailEntry> shownReplies;
  final int totalCount;
  final int inlineSubCommentLimit;
  final AppLocalizations strings;
  final VoidCallback onOpenThread;
  final ValueChanged<DetailEntry> onOpenPreviewMenu;
  final VoidCallback onOpenDrawer;
  final VoidCallback onExpand;

  static const _drawerChevron = Icon(Icons.chevron_right_rounded, size: 16);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasOverflow = totalCount > shownReplies.length;
    return Container(
      key: ValueKey('inline-replies-$entryId'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(appInputRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final reply in shownReplies)
            DetailReplyPreviewRow(
              key: ValueKey(reply.id),
              reply: reply,
              postAuthorUid: postAuthorUid,
              onTap:
                  hasOverflow ? onOpenThread : () => onOpenPreviewMenu(reply),
            ),
          if (hasOverflow)
            totalCount > inlineSubCommentLimit
                ? DetailThreadActionButton(
                    label: strings.viewAllRepliesCount(totalCount),
                    onPressed: onOpenDrawer,
                    trailing: _drawerChevron,
                  )
                : DetailThreadActionButton(
                    label: CopyMessage(Copy.viewRepliesCount, [totalCount]),
                    onPressed: onExpand,
                  ),
        ],
      ),
    );
  }
}

class DetailInlineThreadExpanded extends StatelessWidget {
  const DetailInlineThreadExpanded({
    super.key,
    required this.entryId,
    required this.count,
    required this.inlineSubCommentLimit,
    required this.order,
    required this.orderSwitching,
    required this.showFallback,
    required this.fallbackEntry,
    required this.visibleReplies,
    required this.loaded,
    required this.hasMore,
    required this.loading,
    required this.failed,
    required this.strings,
    required this.mutedStyle,
    required this.buildReplyRow,
    required this.onChangeReplyOrder,
    required this.onRetry,
    required this.onLoadMore,
    required this.onOpenDrawer,
    required this.onCollapse,
  });

  final String entryId;
  final int count;
  final int inlineSubCommentLimit;
  final DetailOrder order;
  final bool orderSwitching;
  final bool showFallback;
  final DetailEntry? fallbackEntry;
  final List<DetailEntry> visibleReplies;
  final bool loaded;
  final bool hasMore;
  final bool loading;
  final bool failed;
  final AppLocalizations strings;
  final TextStyle? mutedStyle;
  final Widget Function(DetailEntry) buildReplyRow;
  final ValueChanged<DetailOrder> onChangeReplyOrder;
  final VoidCallback onRetry;
  final VoidCallback onLoadMore;
  final VoidCallback onOpenDrawer;
  final VoidCallback onCollapse;

  static const _orderSwitchingIndicator = Padding(
    padding: EdgeInsets.symmetric(vertical: 4),
    child: LinearProgressIndicator(minHeight: 2),
  );
  static const _loadingSpinner = AppLoadingIndicator.inline(size: 14);
  static const _drawerChevron = Icon(Icons.chevron_right_rounded, size: 16);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: ValueKey('inline-replies-$entryId'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsetsDirectional.only(start: 10),
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: appCardDividerColor(theme), width: 2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (count > 2)
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.repliesCountHeader(count),
                    style: mutedStyle,
                  ),
                ),
                ReplyOrderToggle(
                  key: ValueKey('inline-reply-order-$entryId'),
                  order: order,
                  onChanged: onChangeReplyOrder,
                ),
              ],
            ),
          if (orderSwitching) _orderSwitchingIndicator,
          if (showFallback && fallbackEntry != null) ...[
            Text(strings.detailFromNotification, style: mutedStyle),
            buildReplyRow(fallbackEntry!),
          ],
          for (final reply in visibleReplies) buildReplyRow(reply),
          if (loaded &&
              visibleReplies.isEmpty &&
              !showFallback &&
              !hasMore &&
              !loading)
            UiText(Copy.noRepliesAvailable, style: mutedStyle),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (failed)
                DetailThreadActionButton(
                  label: Copy.retryLoadingReplies,
                  onPressed: onRetry,
                )
              else if (loading && !orderSwitching)
                _loadingSpinner
              else if (hasMore && !loading)
                DetailThreadActionButton(
                  label: Copy.loadMoreReplies,
                  onPressed: onLoadMore,
                ),
              if (count > inlineSubCommentLimit)
                DetailThreadActionButton(
                  label: strings.viewAllRepliesCount(count),
                  onPressed: onOpenDrawer,
                  trailing: _drawerChevron,
                ),
              DetailThreadActionButton(
                label: Copy.hideReplies,
                onPressed: onCollapse,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class DetailInteractionEntryBody extends StatelessWidget {
  const DetailInteractionEntryBody({
    super.key,
    required this.entry,
    required this.postAuthorUid,
    required this.isComment,
    required this.actionsEnabled,
    required this.likedOverride,
    required this.hasRepostMenu,
    required this.repostLikeBusy,
    required this.commentMenuKey,
    required this.canDelete,
    required this.strings,
    required this.mutedStyle,
    required this.onTap,
    required this.onOpenAuthor,
    required this.onOpenRepostMenu,
    required this.onLikeChanged,
    required this.onDelete,
    required this.onReply,
    this.thread,
  });

  final DetailEntry entry;
  final String? postAuthorUid;
  final bool isComment;
  final bool actionsEnabled;
  final bool? likedOverride;
  final bool hasRepostMenu;
  final bool repostLikeBusy;
  final GlobalKey<CommentLikeMenuState> commentMenuKey;
  final bool canDelete;
  final AppLocalizations strings;
  final TextStyle? mutedStyle;
  final VoidCallback? onTap;
  final VoidCallback? onOpenAuthor;
  final VoidCallback onOpenRepostMenu;
  final ValueChanged<bool> onLikeChanged;
  final Future<bool> Function()? onDelete;
  final VoidCallback? onReply;
  final Widget? thread;

  static const _avatarFallback = Icon(Icons.person_outline, size: 20);
  static const _avatarGap = SizedBox(width: 10);
  static const _repostMoreIcon = Icon(Icons.more_horiz);
  static const _repostMoreConstraints =
      BoxConstraints(minWidth: 44, minHeight: 42);
  static const _repostMoreStyle =
      ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FilteredContent(
      identity: 'interaction:${entry.id}',
      match: (filters) =>
          filters.matchAccount(entry.uid) ??
          filters.matchText(entry.text) ??
          (entry.post == null
              ? null
              : filters.match(entry.post!, includeOfficial: false)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onOpenAuthor,
                child: CachedAvatar(
                  url: entry.avatar,
                  radius: 16,
                  child: _avatarFallback,
                ),
              ),
              _avatarGap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CommentImageHeader(
                      thumbnail: entry.images.isEmpty
                          ? null
                          : CommentImages(
                              key: ValueKey(entry.id),
                              images: entry.images,
                            ),
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: onOpenAuthor,
                                    child: UserName(
                                      name: entry.author,
                                      isPostAuthor: isComment &&
                                          isSameWeiboUid(entry.uid, postAuthorUid),
                                      identity: entry.identity,
                                      style: theme.textTheme.titleSmall,
                                    ),
                                  ),
                                  if (!isComment)
                                    EntryMetaLine(entry: entry, style: mutedStyle),
                                ],
                              ),
                            ),
                            if (!isComment && hasRepostMenu)
                              IconButton(
                                key: ValueKey('repost-menu-${entry.id}'),
                                tooltip: strings.repostOptions,
                                icon: _repostMoreIcon,
                                iconSize: 20,
                                padding: EdgeInsets.zero,
                                constraints: _repostMoreConstraints,
                                style: _repostMoreStyle,
                                onPressed: repostLikeBusy ? null : onOpenRepostMenu,
                              ),
                          ],
                        ),
                        if (entry.text.isNotEmpty)
                          Padding(
                            padding: EdgeInsets.only(top: isComment ? 3 : 4),
                            child: FilterableSelection(
                              enableTranslation: true,
                              onTap: onTap,
                              child: Builder(builder: (linkContext) {
                                final scope = entry.webLinks.isEmpty
                                    ? null
                                    : PostEmbedScope.of(linkContext);
                                return EmojiText(
                                  entry.text,
                                  mentions: entry.mentionLinks,
                                  superTopicLinks: entry.superTopicLinks,
                                  observed: entry.emojiImages,
                                  webLinks: entry.webLinks,
                                  onOpenWeb: scope == null
                                      ? null
                                      : (uri) =>
                                          scope.onOpenWeb(linkContext, uri),
                                  imageLinkAction: (label, uri) =>
                                      isInlinePostImageLabel(label) &&
                                              isPostImageLink(uri)
                                          ? () => unawaited(openInlineImageLink(
                                              linkContext, uri))
                                          : null,
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(height: 1.45),
                                );
                              }),
                            ),
                          )
                        else if (isComment && entry.images.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: CommentPureImageLabel(
                              images: entry.images,
                              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                            ),
                          ),
                      ],
                    ),
                    if (isComment)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: EntryMetaLine(
                                entry: entry,
                                padding: EdgeInsets.zero,
                                style: mutedStyle,
                              ),
                            ),
                            CompactCommentLikeSlot(
                              child: CommentLikeMenu(
                                key: commentMenuKey,
                                entry: entry,
                                enabled: actionsEnabled,
                                compact: true,
                                showMenuButton: false,
                                likedOverride: likedOverride,
                                onLikeChanged: onLikeChanged,
                                canDelete: canDelete,
                                onDelete: onDelete,
                                onReply: onReply,
                                onOpenAuthor: onOpenAuthor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (thread != null) thread!,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
