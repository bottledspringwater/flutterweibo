import 'dart:convert';

import '../../l10n/ui_text.dart';
import '../chat_api.dart';
import '../chat_links.dart';
import 'remote_models.dart';
import 'remote_transport.dart';
import 'remote_values.dart';

/// Message history details, sending, recalling, deleting and reactions.
class ChatRemoteMessages {
  ChatRemoteMessages(this.t);
  final ChatRemoteTransport t;

  Future<GroupMessageDetails> queryGroupMessageDetails(
    String gid, {
    String? maxMid,
    int count = 20,
  }) async {
    requireChatRemoteId(gid);
    final result = await t.getJson('/webim/groupchat/query_message.json', {
      'id': gid,
      'convert_emoji': '1',
      'count': '$count',
      if (maxMid != null && chatRemoteId(maxMid) != null) 'max_mid': maxMid,
    });
    final messages = result['messages'] ??
        chatRemoteMap(result['data'])?['messages'] ??
        chatRemoteMap(result['data'])?['msgs'];
    final replies = <String, ChatReplyRef>{};
    if (messages is! List) {
      return (
        senderUids: const <String, String>{},
        links: const <String, List<ChatLink>>{},
        replies: Map<String, ChatReplyRef>.unmodifiable(replies),
        reactions: const <String, List<ChatMessageReaction>>{},
      );
    }
    final senderUids = <String, String>{};
    final extracted = <String, List<ChatLink>>{};
    final reactions = <String, List<ChatMessageReaction>>{};
    for (final value in messages) {
      final row = chatRemoteMap(value);
      if (row == null) continue;
      final id = chatRemoteId(row['mid'] ?? row['id'] ?? row['idstr']) ??
          '${row['idstr'] ?? row['id'] ?? row['mid'] ?? ''}';
      if (id.isEmpty) continue;
      final senderUid = chatRemoteId(row['sender_id'] ??
          row['from_uid'] ??
          chatRemoteMap(row['from_user'])?['id']);
      if (senderUid != null) senderUids[id] = senderUid;
      if (parseChatReplyRef(row) case final ref?) replies[id] = ref;
      final body = '${row['content'] ?? row['text'] ?? ''}';
      final links = parseChatLinks(body, row);
      if (links.isNotEmpty) {
        extracted[id] = links;
      }
      if (row.containsKey('attitude_info') || row.containsKey('attitudes')) {
        reactions[id] = parseChatReactions(row);
      }
    }
    return (
      senderUids: Map<String, String>.unmodifiable(senderUids),
      links: Map<String, List<ChatLink>>.unmodifiable(extracted),
      replies: Map<String, ChatReplyRef>.unmodifiable(replies),
      reactions: Map<String, List<ChatMessageReaction>>.unmodifiable(reactions),
    );
  }

  Future<Map<String, ChatReplyRef>> queryDirectMessageReplies(String uid,
      {String? maxId, int count = 20}) async {
    requireChatRemoteId(uid);
    final result =
        await t.getJson('/webim/2/direct_messages/conversation.json', {
      'uid': uid,
      'convert_emoji': '1',
      'count': '$count',
      'max_id': chatRemoteId(maxId) ?? '0',
      'is_include_group': '0',
      'from_contacts': '1',
    });
    final data = chatRemoteMap(result['data']);
    final messages = result['direct_messages'] ??
        data?['direct_messages'] ??
        result['messages'] ??
        data?['messages'] ??
        data?['msgs'];
    final replies = <String, ChatReplyRef>{};
    if (messages is List) {
      for (final value in messages) {
        final row = chatRemoteMap(value);
        if (row == null) continue;
        final raw = row['idstr'] ?? row['id'] ?? row['mid'];
        final id = chatRemoteId(raw) ?? '${raw ?? ''}';
        if (id.isEmpty) continue;
        if (parseChatReplyRef(row) case final ref?) replies[id] = ref;
      }
    }
    return Map<String, ChatReplyRef>.unmodifiable(replies);
  }

  Future<String?> sendStructuredReply({
    required bool group,
    required String chatId,
    required String text,
    required String replyMessageId,
  }) async {
    t.checkCurrent();
    requireChatRemoteId(chatId);
    requireChatRemoteId(replyMessageId);
    final trimmed = text.trim();
    if (trimmed.isEmpty) throw ArgumentError.value(text, 'text');
    final metadata = jsonEncode({
      if (group) 'webchat': 1,
      'clientid': 'webim_${DateTime.now().millisecondsSinceEpoch}',
      'source_msg_id': int.tryParse(replyMessageId) ?? replyMessageId,
    });
    final result = group
        ? await t.post('/webim/groupchat/send_message.json', {
            'content': trimmed,
            'id': chatId,
            'media_type': '0',
            'annotations': metadata,
            'is_encoded': '0',
          })
        : await t.post('/webim/2/direct_messages/new.json', {
            'text': trimmed,
            'uid': chatId,
            'extensions': metadata,
            'is_encoded': '0',
            'decodetime': '1',
          });
    t.checkCurrent();
    chatRemoteCheckFailure(result,
        failure: Copy.deliveryCouldNotBeConfirmedRefreshThe);
    return chatRemoteId(result['idstr'] ?? result['id'] ?? result['mid']);
  }

  Future<void> deleteDirectConversation(String targetUid,
      {bool request = false}) async {
    requireChatRemoteId(targetUid);
    final path = request
        ? '/webim/2/direct_messages/public/destroy_batch.json'
        : '/webim/2/direct_messages/destroy_batch.json';
    final result = await t.postJson(path, {'uid': targetUid});
    chatRemoteCheckFailure(result, failure: Copy.chatActionFailed);
  }

  Future<String?> sendGroupTextWithMentions({
    required String gid,
    required String text,
    bool atAll = false,
    String? replyMessageId,
  }) async {
    t.checkCurrent();
    requireChatRemoteId(gid);
    if (replyMessageId != null) requireChatRemoteId(replyMessageId);
    final trimmed = text.trim();
    if (trimmed.isEmpty) throw ArgumentError.value(text, 'text');
    final annotations = jsonEncode({
      'webchat': 1,
      'clientid': 'webim_${DateTime.now().millisecondsSinceEpoch}',
      if (replyMessageId != null)
        'source_msg_id': int.tryParse(replyMessageId) ?? replyMessageId,
    });
    final result = await t.post('/webim/groupchat/send_message.json', {
      'content': trimmed,
      'id': gid,
      'media_type': '0',
      'annotations': annotations,
      'is_encoded': '0',
      if (atAll) 'at_all': '1',
    });
    t.checkCurrent();
    chatRemoteCheckFailure(result,
        failure: Copy.deliveryCouldNotBeConfirmedRefreshThe);
    return chatRemoteId(result['idstr'] ?? result['id'] ?? result['mid']);
  }

  Future<void> recallMessage({
    required bool group,
    required String chatId,
    required String messageId,
  }) async {
    t.checkCurrent();
    requireChatRemoteId(chatId);
    requireChatRemoteId(messageId);
    final result = group
        ? await t.post(
            '/webim/groupchat/recall.json', {'gid': chatId, 'mid': messageId})
        : await t
            .post('/webim/2/direct_messages/recall.json', {'id': messageId});
    t.checkCurrent();
    chatRemoteCheckFailure(result,
        isRecall: true, failure: Copy.chatActionFailed);
  }

  Future<void> deleteMessage({
    required bool group,
    required String chatId,
    required String messageId,
  }) async {
    t.checkCurrent();
    requireChatRemoteId(chatId);
    requireChatRemoteId(messageId);
    final result = group
        ? await t.post('/webim/groupchat/delete_message.json',
            {'id': chatId, 'mid': messageId})
        : await t
            .post('/webim/2/direct_messages/destroy.json', {'id': messageId});
    t.checkCurrent();
    chatRemoteCheckFailure(result, failure: Copy.chatActionFailed);
  }

  Future<void> setGroupMessageAttitude({
    required String gid,
    required String mid,
    required String attitude,
    required bool remove,
  }) async {
    t.checkCurrent();
    requireChatRemoteId(gid);
    requireChatRemoteId(mid);
    final bare = normalizeChatReactionName(attitude);
    if (bare.isEmpty) throw ArgumentError.value(attitude, 'attitude');
    final result = await t.post('/webim/groupchat/attitude.json', {
      'gid': gid,
      'mid': mid,
      'attitude': bare,
      'type': remove ? '2' : '1',
    });
    t.checkCurrent();
    chatRemoteCheckFailure(result, failure: Copy.chatReactFailed);
  }
}
