import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../emoji/emoji_text.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../feed/feed_data.dart';
import '../../feed/filtered_content.dart';
import '../../feed/keyword_filters.dart';
import '../../feed/post_card.dart' show openInlineImageLink;
import '../../feed/post_embed_cards.dart';
import '../../identity/user_name.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../profile/profile_navigation.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../comment_images.dart';
import '../comment_like_menu.dart';
import '../entry_meta_line.dart';
import '../post_detail_api.dart';
import '../reply_chain.dart';

class ReplyOrderToggle extends StatelessWidget {
  const ReplyOrderToggle({
    super.key,
    required this.order,
    required this.onChanged,
  });

  final DetailOrder order;
  final ValueChanged<DetailOrder>? onChanged;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onChanged == null ? 0.5 : 1.0,
        child: AppSegmentedControl<DetailOrder>(
          compact: true,
          value: order,
          segments: {
            DetailOrder.hot: ui(context, Copy.top),
            DetailOrder.time: ui(context, Copy.latest),
          },
          onChanged: onChanged,
        ),
      );
}

/// A fully expanded comment in either the inline thread or the drawer.
class ThreadCommentRow extends StatelessWidget {
  const ThreadCommentRow({
    super.key,
    required this.entry,
    required this.menuKey,
    required this.getJson,
    required this.enabled,
    this.postAuthorUid,
    this.inline = false,
    this.root = false,
    this.likedOverride,
    this.onLikeChanged,
    this.onReply,
    this.onViewChain,
    this.canDelete = false,
    this.onDelete,
  });
  final DetailEntry entry;
  final GlobalKey<CommentLikeMenuState> menuKey;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final String? postAuthorUid;
  final bool enabled, inline, root, canDelete;
  final bool? likedOverride;
  final ValueChanged<bool>? onLikeChanged;
  final VoidCallback? onReply;
  final VoidCallback? onViewChain;
  final Future<bool> Function()? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final openAuthor = profileTap(context,
        uid: entry.uid,
        name: entry.author,
        avatar: entry.avatar,
        getJson: getJson);
    void rowTap() => unawaited(menuKey.currentState?.openMenu());
    final embed = PostEmbedScope.of(context);
    return FilteredContent(
      identity: 'reply:${entry.id}',
      match: (filters) =>
          filters.matchAccount(entry.uid) ?? filters.matchText(entry.text),
      child: InkWell(
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          onTap: rowTap,
          child: Padding(
            padding: inline
                ? const EdgeInsets.symmetric(vertical: 6)
                : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              GestureDetector(
                  onTap: openAuthor,
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                      width: inline ? 20 : 32,
                      child: Center(
                          child: CachedAvatar(
                              url: entry.avatar,
                              radius: root
                                  ? 16
                                  : inline
                                      ? 10
                                      : 12)))),
              const SizedBox(width: 8),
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
                              size: inline ? 44 : 54,
                            ),
                      children: [
                        Row(children: [
                          Expanded(
                              child: GestureDetector(
                                  onTap: openAuthor,
                                  behavior: HitTestBehavior.opaque,
                                  child: UserName(
                                      name: entry.author,
                                      isPostAuthor:
                                          isSameWeiboUid(entry.uid, postAuthorUid),
                                      compactAuthorBadge: inline,
                                      identity: entry.identity,
                                      style: theme.textTheme.labelLarge))),
                        ]),
                        if (entry.text.isNotEmpty)
                          Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: FilterableSelection(
                                  enableTranslation: true,
                                  onTap: rowTap,
                                  child: EmojiText(entry.text,
                                      mentions: entry.mentionLinks,
                                      superTopicLinks: entry.superTopicLinks,
                                      observed: entry.emojiImages,
                                      webLinks: entry.webLinks,
                                      onOpenWeb: embed == null
                                          ? null
                                          : (uri) =>
                                              embed.onOpenWeb(context, uri),
                                      imageLinkAction: (label, uri) =>
                                          isInlinePostImageLabel(label) &&
                                                  isPostImageLink(uri)
                                              ? () => unawaited(
                                                  openInlineImageLink(
                                                      context, uri))
                                              : null,
                                      style: theme.textTheme.bodyMedium)))
                        else if (entry.images.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: CommentPureImageLabel(
                              images: entry.images,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: EntryMetaLine(
                              entry: entry,
                              padding: EdgeInsets.zero,
                              style: muted,
                            ),
                          ),
                          CompactCommentLikeSlot(
                            child: CommentLikeMenu(
                              key: menuKey,
                              entry: entry,
                              compact: true,
                              enabled: enabled,
                              showMenuButton: false,
                              onReply: onReply,
                              onOpenAuthor: openAuthor,
                              onViewChain: onViewChain,
                              likedOverride: likedOverride,
                              onLikeChanged: onLikeChanged,
                              canDelete: canDelete,
                              onDelete: onDelete,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ])),
            ]),
          )),
    );
  }
}

Widget buildMissingChainNode(
  BuildContext context,
  MissingReplyChainNode node,
  AppLocalizations strings,
  String? postAuthorUid,
) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final muted =
      theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
  final summary = node.summary;
  final hasSummary = !node.deleted &&
      summary != null &&
      (summary.author.isNotEmpty ||
          summary.text.isNotEmpty ||
          summary.images.isNotEmpty);
  final embed = PostEmbedScope.of(context);
  return KeyedSubtree(
    key: ValueKey('missing-chain-node-${node.id}'),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(appInputRadius),
        ),
        child: hasSummary
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.replyChainUnloadedSummary,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (summary.author.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                            child: SafeEmojiText(
                          summary.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        )),
                        if (isSameWeiboUid(summary.uid, postAuthorUid)) ...[
                          const SizedBox(width: 4),
                          const PostAuthorBadge(compact: true),
                        ],
                      ],
                    ),
                  if (summary.text.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(
                          top: summary.author.isNotEmpty ? 2 : 0),
                      child: EmojiText(
                        summary.text,
                        mentions: summary.mentionLinks,
                        superTopicLinks: summary.superTopicLinks,
                        observed: summary.emojiImages,
                        webLinks: summary.webLinks,
                        onOpenWeb: embed == null
                            ? null
                            : (uri) => embed.onOpenWeb(context, uri),
                        imageLinkAction: (label, uri) =>
                            isInlinePostImageLabel(label) &&
                                    isPostImageLink(uri)
                                ? () =>
                                    unawaited(openInlineImageLink(context, uri))
                                : null,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  if (summary.images.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: CommentInlineImageChip(images: summary.images),
                    ),
                ],
              )
            : Row(
                children: [
                  Icon(
                    node.deleted
                        ? Icons.delete_outline
                        : Icons.link_off_rounded,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      node.deleted
                          ? strings.replyChainDeletedComment
                          : strings.replyChainMissingComment,
                      style: muted,
                    ),
                  ),
                ],
              ),
      ),
    ),
  );
}
