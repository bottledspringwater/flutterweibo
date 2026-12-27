import 'dart:async';
import '../../ui/app_theme_data.dart' show appInputRadius;
import '../../ui/app_ui.dart';
import '../../reading/cached_image.dart';
import '../../l10n/ui_text.dart';
import '../../emoji/emoji_text.dart';
import 'package:material_ui/material_ui.dart';
import '../../feed/feed_data.dart';
import '../../feed/post_card.dart';
import '../../feed/post_embed_cards.dart';
import '../messages_api.dart';

WeiboPost? messageReferencePost(
        MessageEntry entry, MessageKind kind, Enum category) =>
    kind == MessageKind.reposts && !(category as MentionCategory).isComment
        ? entry.post?.retweet
        : entry.post;

Widget? messageContextCard(
  BuildContext context,
  MessageEntry entry,
  WeiboPost? post, {
  required MessageKind kind,
}) {
  final hasReply = entry.reply.isNotEmpty;
  if (!hasReply && post == null) return null;
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final bodyStyle = theme.textTheme.bodySmall?.copyWith(
    color: colors.onSurfaceVariant,
    height: 1.4,
  );
  final isZh = Localizations.maybeLocaleOf(context)?.languageCode == 'zh';
  final colonSep = isZh ? '：' : ': ';
  late final Widget content;
  if (hasReply) {
    final quotedAuthor = entry.replyAuthor?.trim() ?? '';
    late final String quotedLabel;
    late final int quotedOffset;
    if (quotedAuthor.isNotEmpty) {
      quotedLabel = '$quotedAuthor$colonSep${entry.reply}';
      quotedOffset = quotedAuthor.length + colonSep.length;
    } else if (kind == MessageKind.likes) {
      quotedLabel = entry.reply;
      quotedOffset = 0;
    } else {
      quotedLabel = ui(context, Copy.reply0, [entry.reply]);
      quotedOffset = quotedLabel.lastIndexOf(entry.reply);
    }
    content = EmojiText(
      quotedLabel,
      observed: entry.emojiImages,
      mentions: entry.replyMentionLinks,
      mentionOffset: quotedOffset,
      style: bodyStyle,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
  } else {
    final target = post!;
    final embed = target.shortLinks.isEmpty ? null : PostEmbedScope.of(context);
    final postOffset = target.author.length + colonSep.length;
    final postText = EmojiText(
      '${target.author}$colonSep${target.text}',
      observed: target.emojiImages,
      mentions: target.mentionLinks,
      webLinks: target.shortLinks,
      superTopicLinks: target.superTopicLinks,
      onOpenWeb: embed == null ? null : (uri) => embed.onOpenWeb(context, uri),
      imageLinkAction: (label, uri) =>
          isInlinePostImageLabel(label) && isPostImageLink(uri)
              ? () => unawaited(openInlineImageLink(context, uri))
              : null,
      mentionOffset: postOffset,
      linkOffset: postOffset,
      style: bodyStyle,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
    content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (target.images.firstOrNull case final image?) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(appMediaThumbRadius),
            child: CachedImage(
              image.thumbnailUrl,
              width: 44,
              height: 44,
              cacheWidth: 160,
              thumbnail: true,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(child: postText),
      ],
    );
  }
  return Container(
    key: ValueKey('notification-context-card-${entry.id}'),
    width: double.infinity,
    margin: const EdgeInsets.only(top: 8, bottom: 6),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: colors.surfaceContainer,
      border: Border.fromBorderSide(appSurfaceBorder(colors)),
      borderRadius: BorderRadius.circular(appInputRadius),
    ),
    child: content,
  );
}
