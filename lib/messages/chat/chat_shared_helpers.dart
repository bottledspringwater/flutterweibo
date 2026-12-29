import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../chat_api.dart';
import '../chat_links.dart';
import '../chat_remote_api.dart';

final _whitespaceRun = RegExp(r'\s+');

ChatReplyRef mergeReplyRef(ChatReplyRef? existing, ChatReplyRef incoming) {
  if (existing == null || existing.id != incoming.id) return incoming;
  return (
    id: incoming.id,
    sender: incoming.sender.isNotEmpty ? incoming.sender : existing.sender,
    text: incoming.text.isNotEmpty ? incoming.text : existing.text,
  );
}

const _chatFallbackSentinels = {
  '群聊',
  '微博用户',
  '此消息类型暂不支持显示',
};

String localizeChatFallback(BuildContext context, String text) {
  final trimmed = text.trim();
  if (Localizations.maybeLocaleOf(context)?.languageCode == 'en' &&
      (trimmed == '你撤回了一条消息' || trimmed == '对方撤回了一条消息')) {
    return lookupAppLocalizations(const Locale('en')).chatRecalled;
  }
  if (_chatFallbackSentinels.contains(trimmed)) {
    return ui(context, trimmed);
  }
  return text;
}

Object errorText(Object error) => error is FeedException
    ? error.displayMessage
    : Copy.unableToLoadPleaseTryAgainLater;

const strippedCardPlaceholders = {
  '此消息类型暂不支持显示',
  '分享内容',
  '分享微博',
  '[分享]',
  '[链接]',
  '网页链接',
};

bool isRedundantCardText(String trimmed, List<ChatLink> links) {
  if (links.isEmpty) return false;
  if (strippedCardPlaceholders.contains(trimmed)) return true;
  final tokens = trimmed.split(_whitespaceRun);
  final barePostId = tokens.length == 1 ||
          (tokens.length == 2 &&
              strippedCardPlaceholders.contains(tokens.first))
      ? sharedWeiboPostId(tokens.last)
      : null;
  return links.any((link) {
    final target = unwrapWeiboRedirectUrl(link.url) ?? link.url;
    return trimmed == link.title.trim() ||
        trimmed == link.url ||
        trimmed == target ||
        (barePostId != null && barePostId == sharedWeiboPostId(target));
  });
}

bool showMessageText(ChatMessage message, List<ChatLink> links) {
  final trimmed = message.text.trim();
  if (trimmed.isEmpty) return false;
  if (message.attachment case final attachment?) {
    return trimmed != attachment.name &&
        !const {
          '附件信息',
          '[文件]',
          '[语音]',
          '[视频]',
          '文件',
          '语音',
          '视频',
          '此消息类型暂不支持显示',
        }.contains(trimmed);
  }
  if (message.image != null) {
    return !const {'[图片]', '图片', '附件信息'}.contains(trimmed);
  }
  return !isRedundantCardText(trimmed, links);
}

Object messageActionError(Object error, Copy fallback) => switch (error) {
      ChatRemoteException(:final messageKey) => messageKey,
      FeedException(:final displayMessage) => displayMessage,
      _ => fallback,
    };

String messageSnippet(BuildContext context, ChatMessage message,
    List<ChatLink> links, AppLocalizations strings) {
  final link = links.firstOrNull;
  final snippet = (showMessageText(message, links)
          ? localizeChatFallback(context, message.text)
          : (link == null
              ? strings.chatQuoteAttachment
              : (link.title.isEmpty ? link.url : link.title)))
      .replaceAll(_whitespaceRun, ' ')
      .trim();
  if (snippet.isEmpty) return strings.chatQuoteAttachment;
  final chars = snippet.characters;
  return chars.length > 120 ? '${chars.take(119)}…' : snippet;
}

const reactionOptions = [
  '赞',
  '心',
  '哈哈',
  '笑cry',
  '允悲',
  'doge',
  '鼓掌',
  '思考',
  '威武',
  '鲜花',
];
