import '../chat_api.dart';
import '../chat_links.dart';
import 'remote_groups.dart';
import 'remote_messages.dart';
import 'remote_models.dart';
import 'remote_search.dart';
import 'remote_transport.dart';
import 'remote_unread.dart';
import 'remote_values.dart';

/// Protocol verified in the official app.15b59f04.js (2026-11-28).
///
/// The supplied transport must verify query_primary_info.profile.id against [uid]
/// for each operation. This layer never derives identity from a group member row.
class ChatRemoteApi {
  ChatRemoteApi({
    required this.uid,
    required this.get,
    required this.post,
    this.isCurrent,
  }) {
    requireChatRemoteId(uid);
    _transport = ChatRemoteTransport(
        uid: uid, get: get, post: post, isCurrent: isCurrent);
    _groups = ChatRemoteGroups(_transport);
    _messages = ChatRemoteMessages(_transport);
    _unread = ChatRemoteUnread(_transport);
  }
  final String uid;
  final Future<Map<String, dynamic>> Function(String, Map<String, String>) get;
  final Future<Map<String, dynamic>> Function(String, Map<String, String>) post;
  final bool Function()? isCurrent;

  late final ChatRemoteTransport _transport;
  late final ChatRemoteGroups _groups;
  late final ChatRemoteMessages _messages;
  late final ChatRemoteUnread _unread;

  Future<List<ChatGroupMember>> bilateralFriends() =>
      _groups.bilateralFriends();

  Future<ChatGroupInfo> createGroup(String name, List<String> memberIds,
          {String description = ''}) =>
      _groups.createGroup(name, memberIds, description: description);

  Future<ChatGroupInvitation> inviteMembers(
          String gid, List<String> memberIds) =>
      _groups.inviteMembers(gid, memberIds);

  Future<List<ChatConversation>> search(String query) =>
      chatRemoteSearch(_transport, query);

  Future<ChatGroupInfo> groupInfo(String gid) => _groups.groupInfo(gid);

  Future<ChatGroupInfo> updateGroupDescription(
          String gid, String description) =>
      _groups.updateGroupDescription(gid, description);

  Future<ChatGroupInfo> transferGroupOwner(String gid, String newOwnerUid) =>
      _groups.transferGroupOwner(gid, newOwnerUid);

  Future<ChatGroupInfo> renameGroup(String gid, String name) =>
      _groups.renameGroup(gid, name);

  Future<void> leaveGroup(String gid) => _groups.leaveGroup(gid);

  Future<ChatGroupInfo> removeMember(String gid, String memberUid) =>
      _groups.removeMember(gid, memberUid);

  Future<ChatGroupInfo> setAdmin(String gid, String memberUid, bool enabled) =>
      _groups.setAdmin(gid, memberUid, enabled);

  /// Fetches full group-chat payloads from WebIM and returns extracted links keyed
  /// by message ID for rows whose links were stripped from mobile history.
  Future<Map<String, List<ChatLink>>> queryGroupMessageLinks(
    String gid, {
    String? maxMid,
    int count = 20,
  }) async =>
      (await queryGroupMessageDetails(gid, maxMid: maxMid, count: count)).links;

  Future<GroupMessageDetails> queryGroupMessageDetails(
    String gid, {
    String? maxMid,
    int count = 20,
  }) =>
      _messages.queryGroupMessageDetails(gid, maxMid: maxMid, count: count);

  Future<Map<String, ChatReplyRef>> queryDirectMessageReplies(String uid,
          {String? maxId, int count = 20}) =>
      _messages.queryDirectMessageReplies(uid, maxId: maxId, count: count);

  Future<String?> sendStructuredReply({
    required bool group,
    required String chatId,
    required String text,
    required String replyMessageId,
  }) =>
      _messages.sendStructuredReply(
          group: group,
          chatId: chatId,
          text: text,
          replyMessageId: replyMessageId);

  Future<void> deleteDirectConversation(String targetUid,
          {bool request = false}) =>
      _messages.deleteDirectConversation(targetUid, request: request);

  Future<String?> sendGroupTextWithMentions({
    required String gid,
    required String text,
    bool atAll = false,
    String? replyMessageId,
  }) =>
      _messages.sendGroupTextWithMentions(
          gid: gid, text: text, atAll: atAll, replyMessageId: replyMessageId);

  Future<void> recallMessage({
    required bool group,
    required String chatId,
    required String messageId,
  }) =>
      _messages.recallMessage(
          group: group, chatId: chatId, messageId: messageId);

  Future<void> deleteMessage({
    required bool group,
    required String chatId,
    required String messageId,
  }) =>
      _messages.deleteMessage(
          group: group, chatId: chatId, messageId: messageId);

  Future<void> setGroupMessageAttitude({
    required String gid,
    required String mid,
    required String attitude,
    required bool remove,
  }) =>
      _messages.setGroupMessageAttitude(
          gid: gid, mid: mid, attitude: attitude, remove: remove);

  /// Protocol verified in official app.15b59f04.js (`clearunreadMsg`).
  Future<void> clearDirectUnread(String targetUid) =>
      _unread.clearDirectUnread(targetUid);

  /// Protocol verified in official app.15b59f04.js (`clearUnfollowUnreadMsg`).
  Future<void> clearUnfollowUnread(String targetUid) =>
      _unread.clearUnfollowUnread(targetUid);

  /// Protocol verified in official app.15b59f04.js (`resetUnfollowUnreadMsg`).
  Future<void> resetUnfollowUnread() => _unread.resetUnfollowUnread();

  /// Protocol verified in official app.15b59f04.js (`clearunread` for groups).
  Future<void> clearGroupUnread(String gid) => _unread.clearGroupUnread(gid);

  /// Protocol verified in official app.15b59f04.js (`clearNotificationunread`).
  Future<void> clearGroupSysUnread() => _unread.clearGroupSysUnread();

  Future<({int attempted, int cleared, bool rateLimited, bool needsSession})>
      clearUnreadConversations({
    required Iterable<ChatConversation> conversations,
    bool clearRequests = false,
    bool clearGroupNotices = false,
    int maxConversations = 12,
  }) =>
          _unread.clearUnreadConversations(
              conversations: conversations,
              clearRequests: clearRequests,
              clearGroupNotices: clearGroupNotices,
              maxConversations: maxConversations);
}
