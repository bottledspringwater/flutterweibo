import 'package:material_ui/material_ui.dart';

import '../../emoji/emoji_text.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../feed/feed_data.dart' show extractBareWebLinks;
import '../../profile/profile_navigation.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../chat_api.dart';
import '../chat_links.dart';
import '../message_sync.dart';
import 'chat_notice_classifier.dart';
import 'chat_shared_helpers.dart';
import 'chat_thread_controller.dart';
import 'chat_thread_media.dart';
import 'chat_thread_sheets.dart';

final _whitespaceRun = RegExp(r'\s+');

class ChatMessageTile extends StatelessWidget {
  const ChatMessageTile(
      {super.key,
      required this.message,
      required this.strings,
      required this.controller,
      required this.media,
      required this.linkCards,
      required this.sheets,
      required this.highlightedMessageId,
      required this.onScrollToMessage});
  final ChatMessage message;
  final AppLocalizations strings;
  final ChatThreadController controller;
  final ChatThreadMedia media;
  final List<Widget> linkCards;
  final ChatThreadSheets sheets;
  final String? highlightedMessageId;
  final ValueChanged<String> onScrollToMessage;
  ChatReplyRef? _resolvedReplyRef(
      BuildContext context, ChatMessage message, AppLocalizations strings) {
    final ref = controller.messageReplies[message.id] ?? message.reply;
    if (ref == null || (ref.sender.isNotEmpty && ref.text.isNotEmpty))
      return ref;
    final source = controller.messages
        .where((m) => m.id == ref.id && !m.deleted)
        .firstOrNull;
    return (
      id: ref.id,
      sender: ref.sender.isEmpty ? source?.sender ?? '' : ref.sender,
      text: ref.text.isNotEmpty
          ? ref.text
          : source == null
              ? strings.chatQuoteAttachment
              : messageSnippet(
                  context, source, controller.effectiveLinks(source), strings),
    );
  }

  Widget _replyPill(BuildContext context, String id, ChatReplyRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const shape = StadiumBorder();
    return Material(
      color: colors.surfaceContainerHigh,
      shape: shape,
      child: InkWell(
        key: ValueKey('chat-reply-pill-$id'),
        customBorder: shape,
        onTap: () => onScrollToMessage(ref.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(
                radius: 9,
                backgroundColor: colors.surfaceContainerHighest,
                child: Icon(Icons.north_rounded,
                    size: 12, color: colors.onSurfaceVariant)),
            const SizedBox(width: 6),
            Flexible(
                child: SafeEmojiText(
                    ref.sender.isEmpty
                        ? localizeChatFallback(context, ref.text)
                        : '${localizeChatFallback(context, ref.sender)}: ${localizeChatFallback(context, ref.text)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final links = message.deleted
        ? const <ChatLink>[]
        : controller.effectiveLinks(message);
    final hasEnrichedCard = links.isNotEmpty &&
        (message.text == '此消息类型暂不支持显示' ||
            links.any((link) => sharedWeiboProfileId(link.url) == null));
    final notice = message.isNotice && !hasEnrichedCard;
    final trimmed = message.text.trim();
    final hasRetainedDeletedBody = message.deleted &&
        !notice &&
        trimmed.isNotEmpty &&
        trimmed != '此消息类型暂不支持显示' &&
        !isOfficialChatNoticeText(trimmed);
    if (notice || (message.deleted && !hasRetainedDeletedBody)) {
      var rawNoticeText = message.text;
      if (message.deleted && (trimmed.isEmpty || trimmed == '此消息类型暂不支持显示')) {
        final sender = message.sender.trim();
        if (message.mine) {
          rawNoticeText = '你撤回了一条消息';
        } else if (sender.isNotEmpty) {
          rawNoticeText =
              Localizations.maybeLocaleOf(context)?.languageCode == 'en'
                  ? '$sender: ${strings.chatRecalled}'
                  : '${sender}撤回了一条消息';
        } else {
          rawNoticeText = '对方撤回了一条消息';
        }
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        child: SizedBox(
          width: double.infinity,
          child: SafeEmojiText(
            localizeChatFallback(
              context,
              rawNoticeText.replaceAll(_whitespaceRun, ' ').trim(),
            ),
            textAlign: TextAlign.center,
            maxLines: 4,
            softWrap: true,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }
    final showText = showMessageText(message, links);
    final renderedText =
        showText ? localizeChatFallback(context, message.text) : '';
    final profileCallback = profileTap(context,
        uid: message.senderUid,
        name: message.sender,
        avatar: message.senderAvatar,
        getJson: controller.config.api.getJson);
    final member = controller.config.chat.group &&
        !message.mine &&
        message.sender.trim().isNotEmpty;
    final sender = SafeEmojiText(localizeChatFallback(context, message.sender),
        style: Theme.of(context).textTheme.labelSmall);
    final replyRef = message.deleted
        ? null
        : _resolvedReplyRef(context, message, strings);
    const radius = BorderRadius.all(Radius.circular(appCardRadius));
    final card = AnimatedContainer(
        key: ValueKey('chat-highlight-${message.id}'),
        duration: appReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.fromBorderSide(highlightedMessageId == message.id
                ? BorderSide(
                    color: colors.primary.withValues(alpha: .65), width: 2)
                : appSurfaceBorder(colors))),
        child: Card(
          margin: EdgeInsets.zero,
          shape: const RoundedRectangleBorder(borderRadius: radius),
          color:
              message.mine ? colors.primaryContainer : colors.surfaceContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (member)
                  profileCallback == null
                      ? sender
                      : GestureDetector(
                          key: ValueKey('chat-sender-name-${message.id}'),
                          onTap: profileCallback,
                          child: sender),
                if (showText)
                  EmojiText(renderedText,
                      webLinks: extractBareWebLinks(renderedText),
                      onOpenWeb: media.openInlineUri),
                if (message.attachment case final attachment? when !message.deleted)
                  media.attachmentBubble(message, attachment),
                if (!message.deleted && message.image != null)
                  media.messageImage(message.image!),
                ...linkCards,
                if (message.deleted) const DeletedMessageLabel(),
              ],
            ),
          ),
        ));
    final bubble = message.deleted
        ? card
        : AppLongPressDetector(
              key: ValueKey('chat-bubble-${message.id}'),
              behavior: HitTestBehavior.opaque,
              onLongPress: () => sheets.openMessageMenu(message),
              child: card,
            );
    final reactions = message.deleted
        ? const <ChatMessageReaction>[]
        : controller.effectiveReactions(message);
    final timestamp = message.sentAt == null
        ? null
        : ui(context, formatChatMessageTime(message.sentAt!));
    final bubbleWithTimestamp = timestamp == null &&
            reactions.isEmpty &&
            replyRef == null
        ? bubble
        : Column(
            crossAxisAlignment: message.mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              bubble,
              if (replyRef != null)
                Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                    child: _replyPill(context, message.id, replyRef)),
              if (reactions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final r in reactions)
                        reactionPill(
                          context,
                          key:
                              ValueKey('chat-reaction-${message.id}-${r.name}'),
                          name: r.name,
                          count: r.count,
                          selected: r.selected,
                          onTap: controller.config.chat.group &&
                                  controller.config.remote != null
                              ? () => controller.toggleReaction(message, r.name)
                              : null,
                        ),
                    ],
                  ),
                ),
              if (timestamp != null)
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    timestamp,
                    key: ValueKey('chat-time-${message.id}'),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontSize: 11,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          );
    if (!message.showMemberAvatar) {
      return Align(
        alignment: message.mine
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: bubbleWithTimestamp,
      );
    }
    final url = message.senderAvatar;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: GestureDetector(
              key: Key('chat-member-avatar-${message.id}'),
              onTap: profileCallback,
              onLongPress: member
                  ? () {
                      AppHaptics.medium(context);
                      controller.insertMention(message.sender);
                    }
                  : null,
              child: CachedAvatar(
                url: url,
                radius: 16,
                child: const Icon(Icons.person_outline, size: 18),
              )),
        ),
        Flexible(child: bubbleWithTimestamp),
      ],
    );
  }
}
