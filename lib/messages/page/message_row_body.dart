import 'dart:async';
import '../../detail/comment_images.dart';
import '../../l10n/ui_text.dart';
import '../../emoji/emoji_text.dart';
import 'package:material_ui/material_ui.dart';
import '../../feed/feed_data.dart';
import '../../feed/post_card.dart';
import '../../feed/post_embed_cards.dart';
import '../messages_api.dart';
import '../message_sync.dart';
import 'message_context_card.dart';

Widget messageRowBody(
  BuildContext context,
  MessageEntry entry, {
  required MessageKind kind,
  required Enum category,
  required bool embedded,
}) {
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    messageRowTextBody(context, entry, embedded: embedded, kind: kind),
    if (entry.images.isNotEmpty)
      CommentImages(
        key: ValueKey(entry.id),
        images: entry.images,
        padding: const EdgeInsets.only(top: 6),
      ),
    messageRowFooter(context, entry,
        kind: kind, category: category, embedded: embedded),
  ]);
}

Widget messageRowTextBody(
  BuildContext context,
  MessageEntry entry, {
  required bool embedded,
  MessageKind kind = MessageKind.comments,
}) {
  final body = visibleNotificationBody(entry);
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final timeStyle = theme.textTheme.bodySmall?.copyWith(
    color: colors.onSurfaceVariant.withValues(alpha: 0.72),
  );
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    if (!embedded && entry.time.isNotEmpty) ...[
      UiText(formatWeiboTime(entry.time), style: timeStyle),
      const SizedBox(height: 6)
    ],
    if (entry.systemText || body.text.isNotEmpty)
      Builder(builder: (linkContext) {
        final scope = !entry.systemText && entry.webLinks.isNotEmpty
            ? PostEmbedScope.of(linkContext)
            : null;
        return EmojiText(entry.systemText ? ui(context, entry.text) : body.text,
            style: entry.systemText
                ? theme.textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant)
                : theme.textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurface, height: 1.4),
            observed: entry.emojiImages,
            mentions: entry.mentionLinks,
            webLinks: entry.systemText ? const {} : entry.webLinks,
            mentionOffset: entry.systemText ? 0 : -body.trimOffset,
            linkOffset: entry.systemText ? 0 : -body.trimOffset,
            onOpenWeb: scope == null
                ? null
                : (uri) => scope.onOpenWeb(linkContext, uri),
            imageLinkAction: (label, uri) =>
                isInlinePostImageLabel(label) && isPostImageLink(uri)
                    ? () => unawaited(openInlineImageLink(linkContext, uri))
                    : null);
      })
    else if (entry.images.isNotEmpty)
      CommentPureImageLabel(
        images: entry.images,
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: colors.onSurface, height: 1.4),
      ),
  ]);
}

Widget messageRowFooter(
  BuildContext context,
  MessageEntry entry, {
  required MessageKind kind,
  required Enum category,
  required bool embedded,
}) {
  final theme = Theme.of(context);
  final timeStyle = theme.textTheme.bodySmall?.copyWith(
    color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
  );
  final contextCard = messageContextCard(
    context,
    entry,
    messageReferencePost(entry, kind, category),
    kind: kind,
  );
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    if (contextCard != null) contextCard,
    if (entry.deleted || entry.postDeleted)
      const DeletedMessageLabel()
    else if (entry.post == null && kind != MessageKind.likes)
      const UiText(Copy.originalPostUnavailable),
    if (embedded && entry.time.isNotEmpty)
      Padding(
        padding: EdgeInsets.only(
          top: contextCard == null ? 2 : 0,
        ),
        child: UiText(formatWeiboTime(entry.time), style: timeStyle),
      ),
  ]);
}

final _replyPrefix = RegExp(r'^回复\s*@(.+?)\s*[:：]\s*');

/// Removes a leading `回复@<replyAuthor>:` prefix already shown in the context card.
({String text, int trimOffset}) visibleNotificationBody(MessageEntry entry) {
  if (entry.systemText || entry.reply.isEmpty) {
    return (text: entry.text, trimOffset: 0);
  }
  final author = entry.replyAuthor?.trim() ?? '';
  if (author.isEmpty) {
    return (text: entry.text, trimOffset: 0);
  }
  final prefix = _replyPrefix.firstMatch(entry.text);
  if (prefix == null || prefix[1]!.toLowerCase() != author.toLowerCase()) {
    return (text: entry.text, trimOffset: 0);
  }
  final trimmed = entry.text.substring(prefix.end);
  if (trimmed.isEmpty && entry.images.isEmpty) {
    return (text: entry.text, trimOffset: 0);
  }
  return (text: trimmed, trimOffset: prefix.end);
}
