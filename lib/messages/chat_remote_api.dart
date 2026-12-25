import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter/widgets.dart' show Locale;

import '../feed/feed_data.dart';
import '../l10n/ui_text.dart';
import 'chat_api.dart';
import 'chat_links.dart';

enum ChatGroupRole { none, member, admin, owner }

typedef GroupMessageDetails = ({
  Map<String, String> senderUids,
  Map<String, List<ChatLink>> links,
  Map<String, List<ChatMessageReaction>> reactions,
  Map<String, ChatReplyRef> replies,
});

class ChatGroupMember {
  const ChatGroupMember({
    required this.id,
    required this.name,
    this.avatar,
    required this.isAdmin,
  });
  final String id;
  final String name;
  final String? avatar;
  final bool isAdmin;
}

class ChatGroupInfo {
  const ChatGroupInfo({
    required this.id,
    required this.name,
    required this.owner,
    this.avatar,
    this.description,
    required this.members,
    required this.role,
    required this.isMember,
    this.membersComplete = false,
    this.canInvite = false,
    this.adminCount,
  });
  final String id;
  final String name;
  final String owner;
  final String? avatar;
  final String? description;
  final List<ChatGroupMember> members;
  final ChatGroupRole role;
  final bool isMember;

  /// Only a complete member list can confirm a member's absence after removal.
  final bool membersComplete;
  final bool canInvite;

  /// Null when canonical administrator IDs are missing or malformed.
  final int? adminCount;
  bool get canManage =>
      role == ChatGroupRole.owner || role == ChatGroupRole.admin;
}

class ChatGroupInvitation {
  const ChatGroupInvitation({required this.info, required this.pendingIds});
  final ChatGroupInfo info;
  final List<String> pendingIds;
}

class ChatRemoteException implements Exception {
  const ChatRemoteException(this.messageKey, {this.unconfirmed = false});
  final Copy messageKey;

  String get message => translateUi(messageKey, const Locale('zh'));
  final bool unconfirmed;
  @override
  String toString() => message;
}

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
    _requireId(uid);
  }
  final String uid;
  final Future<Map<String, dynamic>> Function(String, Map<String, String>) get;
  final Future<Map<String, dynamic>> Function(String, Map<String, String>) post;
  final bool Function()? isCurrent;

  static const _search = '/webim/2/direct_messages/messageboxsearch.json';
  static const _query = '/webim/query_group.json';
  static const _membership = '/webim/groupchat/is_members.json';

  Future<List<ChatGroupMember>> bilateralFriends() async {
    final result = await _get('/webim/query_bilateral_friends.json', {});
    final raw = result['friends'];
    if (raw is! List)
      throw const ChatRemoteException(Copy.chatContactsLoadFailed);
    final members = <ChatGroupMember>[];
    final seen = <String>{};
    void add(Object? value) {
      final row = _map(value);
      if (row == null) return;
      final id = _id(row['id'] ?? row['uid']);
      if (id == null || id == uid || !seen.add(id)) return;
      members.add(ChatGroupMember(
          id: id,
          name: _text(row['name'] ?? row['screen_name'], '微博用户'),
          avatar: imageUrl(row['profile_image_url']) ??
              imageUrl(row['avatar_large']) ??
              imageUrl(row['avatar']),
          isAdmin: false));
    }

    for (final value in raw) {
      final row = _map(value);
      final items = row?['items'];
      if (items is List) {
        for (final item in items) {
          add(item);
        }
      } else {
        add(value);
      }
    }
    return List.unmodifiable(members);
  }

  Future<ChatGroupInfo> createGroup(String name, List<String> memberIds,
      {String description = ''}) async {
    final value = _groupName(name);
    if (_textWeight(description) > 280 || description.contains('\x00')) {
      throw ArgumentError.value(
          description, 'description', 'Invalid group description');
    }
    final ids = _recipientIds(memberIds);
    if (ids.length < 2) throw ArgumentError('Select at least two friends');
    await _requireFriends(ids);
    final result = await _post('/webim/groupchat/create.json',
        {'name': value, 'summary': description, 'members': ids.join(',')});
    final gid = _id(result['id']);
    if (gid == null) throw _unconfirmed();
    return _readback(
        gid,
        (after) =>
            after.isMember &&
            after.owner == uid &&
            after.name == value &&
            after.description == plainText(description) &&
            ids.every((id) => _member(after, id) != null));
  }

  Future<ChatGroupInvitation> inviteMembers(
      String gid, List<String> memberIds) async {
    _requireId(gid);
    final ids = _recipientIds(memberIds);
    await _requireFriends(ids);
    // Read permissions after selecting/checking friends, immediately before POST.
    final before = await groupInfo(gid);
    if (!before.canInvite || ids.any((id) => _member(before, id) != null)) {
      throw const ChatRemoteException(Copy.chatInviteFailed);
    }
    final result = await _post(
        '/webim/groupchat/join.json', {'id': gid, 'uids': ids.join(',')});
    final rawPending = result['need_validate_invite_uids'];
    final pending = _pendingIds(rawPending);
    if (pending == null ||
        !pending.every(ids.contains) ||
        (_flag(result['result']) != true && pending.isEmpty)) {
      throw _unconfirmed();
    }
    final after = await _readback(
        gid,
        (after) =>
            after.isMember &&
            ids.every(
                (id) => pending.contains(id) || _member(after, id) != null));
    return ChatGroupInvitation(
        info: after,
        pendingIds: List.unmodifiable(
            pending.where((id) => _member(after, id) == null)));
  }

  Future<void> _requireFriends(List<String> ids) async {
    final friends =
        (await bilateralFriends()).map((member) => member.id).toSet();
    if (!ids.every(friends.contains))
      throw const ChatRemoteException(Copy.chatChooseMutualFriends);
  }

  List<String> _recipientIds(List<String> ids) {
    for (final id in ids) {
      _requireId(id);
      if (id == uid) throw ArgumentError('Cannot select the current account');
    }
    final unique = ids.toSet().toList();
    if (unique.isEmpty) throw ArgumentError('Select at least one friend');
    return unique;
  }

  static List<String>? _pendingIds(Object? value) {
    if (value == null) return [];
    final List<Object?> rows;
    if (value is List) {
      rows = value;
    } else if (value is String) {
      rows = value.isEmpty ? [] : value.split(',');
    } else {
      return null;
    }
    final ids = <String>{};
    for (final row in rows) {
      final id = _id(row);
      if (id == null) return null;
      ids.add(id);
    }
    return ids.toList();
  }

  Future<List<ChatConversation>> search(String query) async {
    _checkCurrent();
    final key = query.trim();
    if (key.isEmpty) return [];
    final json = await _get(_search, {
      'key': key,
      'pagecount': '20',
      'types': 'contact,group',
    });
    final contacts = _map(json['contacts']);
    final groups = _map(json['groups']);
    if (contacts == null || groups == null) {
      throw const ChatRemoteException(Copy.chatRemoteSearchFailed);
    }
    final items = <ChatConversation>[];
    final seen = <String>{};
    final contactRows = _rows(contacts, 'contact_result_list');
    for (final value in contactRows) {
      final row = _map(value);
      if (row == null) continue;
      final id = _id(row['uid'] ?? row['id']);
      if (id == null || !seen.add('user:$id')) continue;
      items.add(_conversation(id, false, row));
    }
    final candidates = <String, Map<String, dynamic>>{};
    // Public search matches are also returned here; the list alone is not proof
    // the account belongs to a group and can open its private native history.
    for (final value in [
      ..._rows(groups, 'group_member_result_list'),
      ..._rows(groups, 'group_result_list'),
    ]) {
      final row = _map(value);
      if (row == null) continue;
      final id = _id(row['gid'] ?? row['id']);
      if (id != null) candidates.putIfAbsent(id, () => row);
    }
    if (candidates.isNotEmpty) {
      final memberships = await _memberships(candidates.keys);
      for (final entry in candidates.entries) {
        if (memberships[entry.key] == true) {
          items.add(_conversation(entry.key, true, entry.value));
        }
      }
    }
    _checkCurrent();
    return List.unmodifiable(items);
  }

  Future<ChatGroupInfo> groupInfo(String gid) async {
    _requireId(gid);
    final json = await _get(_query, {
      'id': gid,
      'is_pc': '1',
      'query_member': '1',
      'query_all_member': '1',
      'sort_by_jp': '1',
      'query_member_count': '5000',
    });
    if (_id(json['id']) != gid || json['name'] is! String) {
      throw const ChatRemoteException(Copy.chatGroupLoadFailed);
    }
    final isMember = (await _memberships([gid]))[gid] == true;
    final owner = _id(json['owner']) ?? '';
    final adminIds = <String>{};
    final rawAdmins = json['admins'];
    final adminsKnown =
        rawAdmins is List && rawAdmins.every((value) => _id(value) != null);
    if (adminsKnown) {
      for (final raw in rawAdmins) {
        final id = _id(raw);
        if (id != null) adminIds.add(id);
      }
    }
    final members = <ChatGroupMember>[];
    final seen = <String>{};
    final rawMembers = json['member_infos'];
    if (rawMembers is List) {
      for (final value in rawMembers) {
        final row = _map(value);
        if (row == null) continue;
        final id = _id(row['uid']);
        if (id == null || !seen.add(id)) continue;
        members.add(ChatGroupMember(
          id: id,
          name: _text(row['screen_name'], '微博用户'),
          avatar: imageUrl(row['profile_image_url']),
          isAdmin: adminIds.contains(id),
        ));
      }
    }
    final count = _nonNegativeInt(json['member_count']);
    final role = !isMember
        ? ChatGroupRole.none
        : owner == uid
            ? ChatGroupRole.owner
            : adminIds.contains(uid)
                ? ChatGroupRole.admin
                : ChatGroupRole.member;
    return ChatGroupInfo(
      id: gid,
      name: _text(json['name'], '群聊'),
      owner: owner,
      avatar: imageUrl(json['round_avatar_large']) ??
          imageUrl(json['round_avatar']) ??
          imageUrl(json['avatar_large']),
      description:
          json['summary'] is String ? plainText(json['summary']) : null,
      members: List.unmodifiable(members),
      role: role,
      isMember: isMember,
      adminCount: adminsKnown ? adminIds.length : null,
      canInvite: isMember &&
          (role == ChatGroupRole.owner ||
              role == ChatGroupRole.admin ||
              _flag(json['disable_invite']) == false),
      membersComplete:
          rawMembers is List && count != null && count == members.length,
    );
  }

  Future<ChatGroupInfo> updateGroupDescription(
      String gid, String description) async {
    _requireId(gid);
    final trimmed = description.trim();
    if (trimmed.contains('\x00') || _textWeight(trimmed) > 280) {
      throw ArgumentError.value(
          description, 'description', 'Invalid group description');
    }
    final before = await groupInfo(gid);
    _requireManager(before);
    await _write(
        '/webim/groupchat/update.json', {'id': gid, 'summary': trimmed});
    return _readback(
        gid,
        (after) =>
            after.isMember && (after.description ?? '') == plainText(trimmed));
  }

  Future<ChatGroupInfo> transferGroupOwner(
      String gid, String newOwnerUid) async {
    _requireId(gid);
    _requireId(newOwnerUid);
    final before = await groupInfo(gid);
    final target = _member(before, newOwnerUid);
    if (before.role != ChatGroupRole.owner ||
        target == null ||
        newOwnerUid == uid ||
        newOwnerUid == before.owner) {
      throw const ChatRemoteException(Copy.chatGroupManageDenied);
    }
    await _postUnread('/webim/groupchat/set_group_owner.json', {
      'id': gid,
      'new_owner': newOwnerUid,
      'privilege_use': '0',
    });
    return _readback(
        gid,
        (after) =>
            after.isMember &&
            after.owner == newOwnerUid &&
            after.role != ChatGroupRole.owner);
  }

  Future<ChatGroupInfo> renameGroup(String gid, String name) async {
    _requireId(gid);
    final value = _groupName(name);
    final before = await groupInfo(gid);
    _requireManager(before);
    await _write('/webim/groupchat/update.json', {'id': gid, 'name': value});
    return _readback(gid, (after) => after.isMember && after.name == value);
  }

  Future<void> leaveGroup(String gid) async {
    final before = await groupInfo(gid);
    if (!before.isMember)
      throw const ChatRemoteException(Copy.chatGroupNotMember);
    // The web UI also deletes its local conversation/history entrance. Exiting
    // does not require this separate destructive delete_message request.
    await _write(
        '/webim/groupchat/exit.json', {'id': gid, 'keep_entrance': '0'});
    try {
      final membership = (await _memberships([gid]))[gid];
      if (membership != false)
        throw const ChatRemoteException(Copy.chatGroupLeaveUnconfirmed,
            unconfirmed: true);
    } catch (_) {
      throw const ChatRemoteException(Copy.chatGroupLeaveUnconfirmed,
          unconfirmed: true);
    }
  }

  Future<ChatGroupInfo> removeMember(String gid, String memberUid) async {
    _requireId(memberUid);
    final before = await groupInfo(gid);
    _requireManager(before);
    final target = _member(before, memberUid);
    if (target == null ||
        memberUid == uid ||
        memberUid == before.owner ||
        (before.role == ChatGroupRole.admin && target.isAdmin)) {
      throw const ChatRemoteException(Copy.chatGroupRemoveFailed);
    }
    await _write('/webim/groupchat/kick.json', {'id': gid, 'uids': memberUid});
    return _readback(
        gid,
        (after) =>
            after.isMember &&
            after.membersComplete &&
            _member(after, memberUid) == null);
  }

  Future<ChatGroupInfo> setAdmin(
      String gid, String memberUid, bool enabled) async {
    _requireId(memberUid);
    final before = await groupInfo(gid);
    final target = _member(before, memberUid);
    if (before.role != ChatGroupRole.owner ||
        target == null ||
        memberUid == uid ||
        memberUid == before.owner ||
        target.isAdmin == enabled ||
        before.adminCount == null ||
        (enabled && before.adminCount! >= 10)) {
      throw const ChatRemoteException(Copy.chatGroupAdminChangeFailed);
    }
    await _write(
        enabled
            ? '/webim/groupchat/add_admin.json'
            : '/webim/groupchat/delete_admin.json',
        {'id': gid, 'admin_uid': memberUid});
    return _readback(gid, (after) {
      final member = _member(after, memberUid);
      return after.isMember &&
          after.adminCount != null &&
          member != null &&
          member.isAdmin == enabled;
    });
  }

  Future<Map<String, dynamic>> _get(
      String path, Map<String, String> args) async {
    _checkCurrent();
    final result = await get(path, args);
    _checkCurrent();
    _checkFailure(result);
    return result;
  }

  Future<Map<String, bool?>> _memberships(Iterable<String> gids) async {
    final json = await _get(_membership, {'gids': gids.join(',')});
    return {for (final gid in gids) gid: _flag(json[gid])};
  }

  Future<Map<String, dynamic>> _post(
      String path, Map<String, String> args) async {
    _checkCurrent();
    Map<String, dynamic> result;
    try {
      result = await post(path, args);
      _checkCurrent();
    } catch (_) {
      throw _unconfirmed();
    }
    _checkFailure(result);
    return result;
  }

  Future<void> _write(String path, Map<String, String> args) async {
    final result = await _post(path, args);
    if (_flag(result['result']) != true) throw _unconfirmed();
  }

  static ChatRemoteException _unconfirmed() =>
      const ChatRemoteException(Copy.chatGroupActionUnconfirmed,
          unconfirmed: true);

  static int _textWeight(String value) =>
      value.codeUnits.fold<int>(0, (sum, unit) => sum + (unit > 255 ? 2 : 1));

  static String _groupName(String name) {
    final value = name.trim();
    // Official _stringBitLength: at most 15 CJK or 30 Latin-1 characters.
    if (value.isEmpty ||
        _textWeight(value) > 30 ||
        value.contains(RegExp(r'[\r\n\x00]'))) {
      throw ArgumentError.value(name, 'name', 'Invalid group name');
    }
    return value;
  }

  Future<ChatGroupInfo> _readback(
      String gid, bool Function(ChatGroupInfo) confirm) async {
    try {
      final after = await groupInfo(gid);
      if (confirm(after)) return after;
    } catch (_) {
      // A write may already have succeeded. Never repeat it automatically.
    }
    throw const ChatRemoteException(Copy.chatGroupActionUnconfirmed,
        unconfirmed: true);
  }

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
  }) async {
    _requireId(gid);
    final result = await _get('/webim/groupchat/query_message.json', {
      'id': gid,
      'convert_emoji': '1',
      'count': '$count',
      if (maxMid != null && _id(maxMid) != null) 'max_mid': maxMid,
    });
    final messages = result['messages'] ??
        _map(result['data'])?['messages'] ??
        _map(result['data'])?['msgs'];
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
      final row = _map(value);
      if (row == null) continue;
      final id = _id(row['mid'] ?? row['id'] ?? row['idstr']) ??
          '${row['idstr'] ?? row['id'] ?? row['mid'] ?? ''}';
      if (id.isEmpty) continue;
      final senderUid = _id(
          row['sender_id'] ?? row['from_uid'] ?? _map(row['from_user'])?['id']);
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
    _requireId(uid);
    final result = await _get('/webim/2/direct_messages/conversation.json', {
      'uid': uid,
      'convert_emoji': '1',
      'count': '$count',
      'max_id': _id(maxId) ?? '0',
      'is_include_group': '0',
      'from_contacts': '1',
    });
    final data = _map(result['data']);
    final messages = result['direct_messages'] ??
        data?['direct_messages'] ??
        result['messages'] ??
        data?['messages'] ??
        data?['msgs'];
    final replies = <String, ChatReplyRef>{};
    if (messages is List) {
      for (final value in messages) {
        final row = _map(value);
        if (row == null) continue;
        final raw = row['idstr'] ?? row['id'] ?? row['mid'];
        final id = _id(raw) ?? '${raw ?? ''}';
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
    _checkCurrent();
    _requireId(chatId);
    _requireId(replyMessageId);
    final trimmed = text.trim();
    if (trimmed.isEmpty) throw ArgumentError.value(text, 'text');
    final metadata = jsonEncode({
      if (group) 'webchat': 1,
      'clientid': 'webim_${DateTime.now().millisecondsSinceEpoch}',
      'source_msg_id': int.tryParse(replyMessageId) ?? replyMessageId,
    });
    final result = group
        ? await post('/webim/groupchat/send_message.json', {
            'content': trimmed,
            'id': chatId,
            'media_type': '0',
            'annotations': metadata,
            'is_encoded': '0',
          })
        : await post('/webim/2/direct_messages/new.json', {
            'text': trimmed,
            'uid': chatId,
            'extensions': metadata,
            'is_encoded': '0',
            'decodetime': '1',
          });
    _checkCurrent();
    _checkFailure(result, failure: Copy.deliveryCouldNotBeConfirmedRefreshThe);
    return _id(result['idstr'] ?? result['id'] ?? result['mid']);
  }

  Future<void> deleteDirectConversation(String targetUid,
      {bool request = false}) async {
    _requireId(targetUid);
    final path = request
        ? '/webim/2/direct_messages/public/destroy_batch.json'
        : '/webim/2/direct_messages/destroy_batch.json';
    final result = await _post(path, {'uid': targetUid});
    _checkFailure(result, failure: Copy.chatActionFailed);
  }

  Future<String?> sendGroupTextWithMentions({
    required String gid,
    required String text,
    bool atAll = false,
    String? replyMessageId,
  }) async {
    _checkCurrent();
    _requireId(gid);
    if (replyMessageId != null) _requireId(replyMessageId);
    final trimmed = text.trim();
    if (trimmed.isEmpty) throw ArgumentError.value(text, 'text');
    final annotations = jsonEncode({
      'webchat': 1,
      'clientid': 'webim_${DateTime.now().millisecondsSinceEpoch}',
      if (replyMessageId != null)
        'source_msg_id': int.tryParse(replyMessageId) ?? replyMessageId,
    });
    final result = await post('/webim/groupchat/send_message.json', {
      'content': trimmed,
      'id': gid,
      'media_type': '0',
      'annotations': annotations,
      'is_encoded': '0',
      if (atAll) 'at_all': '1',
    });
    _checkCurrent();
    _checkFailure(result, failure: Copy.deliveryCouldNotBeConfirmedRefreshThe);
    return _id(result['idstr'] ?? result['id'] ?? result['mid']);
  }

  Future<void> recallMessage({
    required bool group,
    required String chatId,
    required String messageId,
  }) async {
    _checkCurrent();
    _requireId(chatId);
    _requireId(messageId);
    final result = group
        ? await post(
            '/webim/groupchat/recall.json', {'gid': chatId, 'mid': messageId})
        : await post('/webim/2/direct_messages/recall.json', {'id': messageId});
    _checkCurrent();
    _checkFailure(result, isRecall: true, failure: Copy.chatActionFailed);
  }

  Future<void> deleteMessage({
    required bool group,
    required String chatId,
    required String messageId,
  }) async {
    _checkCurrent();
    _requireId(chatId);
    _requireId(messageId);
    final result = group
        ? await post('/webim/groupchat/delete_message.json',
            {'id': chatId, 'mid': messageId})
        : await post(
            '/webim/2/direct_messages/destroy.json', {'id': messageId});
    _checkCurrent();
    _checkFailure(result, failure: Copy.chatActionFailed);
  }

  Future<void> setGroupMessageAttitude({
    required String gid,
    required String mid,
    required String attitude,
    required bool remove,
  }) async {
    _checkCurrent();
    _requireId(gid);
    _requireId(mid);
    final bare = normalizeChatReactionName(attitude);
    if (bare.isEmpty) throw ArgumentError.value(attitude, 'attitude');
    final result = await post('/webim/groupchat/attitude.json', {
      'gid': gid,
      'mid': mid,
      'attitude': bare,
      'type': remove ? '2' : '1',
    });
    _checkCurrent();
    _checkFailure(result, failure: Copy.chatReactFailed);
  }

  Future<void> _postUnread(String path, Map<String, String> args) async {
    _checkCurrent();
    final result = await post(path, args);
    _checkCurrent();
    _checkFailure(result);
  }

  /// Protocol verified in official app.15b59f04.js (`clearunreadMsg`).
  Future<void> clearDirectUnread(String targetUid) async {
    _requireId(targetUid);
    await _postUnread('/webim/2/direct_messages/set_unread_count.json', {
      'is_include_group': '0',
      'type': '2',
      'uid': targetUid,
    });
  }

  /// Protocol verified in official app.15b59f04.js (`clearUnfollowUnreadMsg`).
  Future<void> clearUnfollowUnread(String targetUid) async {
    _requireId(targetUid);
    await _postUnread('/webim/2/direct_messages/public/set_unread_count.json', {
      'is_include_group': '0',
      'type': '2',
      'uid': targetUid,
    });
  }

  /// Protocol verified in official app.15b59f04.js (`resetUnfollowUnreadMsg`).
  Future<void> resetUnfollowUnread() async {
    await _postUnread(
      '/webim/2/direct_messages/public/reset_unread_count.json',
      const {},
    );
  }

  /// Protocol verified in official app.15b59f04.js (`clearunread` for groups).
  Future<void> clearGroupUnread(String gid) async {
    _requireId(gid);
    await _postUnread('/webim/groupchat/clear_unread.json', {
      'id': gid,
      'is_clear_significant': '1',
    });
  }

  /// Protocol verified in official app.15b59f04.js (`clearNotificationunread`).
  Future<void> clearGroupSysUnread() async {
    await _postUnread('/webim/groupchat/clear_sys_unread.json', const {});
  }

  Future<({int attempted, int cleared, bool rateLimited, bool needsSession})>
      clearUnreadConversations({
    required Iterable<ChatConversation> conversations,
    bool clearRequests = false,
    bool clearGroupNotices = false,
    int maxConversations = 12,
  }) async {
    final tasks = <Future<void> Function()>[];
    if (clearRequests) {
      tasks.add(resetUnfollowUnread);
    }
    if (clearGroupNotices) {
      tasks.add(clearGroupSysUnread);
    }
    final seen = <(bool, String)>{};
    var count = 0;
    for (final chat in conversations) {
      if (count >= maxConversations) break;
      if (chat.unread <= 0 || !seen.add((chat.group, chat.id))) continue;
      // Requests are already covered by resetUnfollowUnread(); do not spend
      // the conversation budget on them.
      if (!chat.group && chat.request && clearRequests) continue;
      count++;
      if (chat.group) {
        tasks.add(() => clearGroupUnread(chat.id));
      } else if (!chat.request) {
        tasks.add(() => clearDirectUnread(chat.id));
      } else if (!clearRequests) {
        tasks.add(() => clearUnfollowUnread(chat.id));
      }
    }
    var cleared = 0;
    var rateLimited = false;
    var needsSession = false;
    var offline = false;
    for (var i = 0; i < tasks.length; i += 2) {
      final batch = tasks.skip(i).take(2).toList();
      await Future.wait([
        for (final task in batch)
          () async {
            try {
              await task();
              cleared++;
            } on FeedException catch (error) {
              if (error.rateLimited) rateLimited = true;
              if (error.needsSession) needsSession = true;
              if (error.rateLimited ||
                  const {
                    FeedErrorKind.network,
                    FeedErrorKind.timeout,
                    FeedErrorKind.rateLimited
                  }.contains(error.effectiveKind)) {
                offline = true;
              }
            } on SocketException {
              offline = true;
            } on TimeoutException {
              offline = true;
            } catch (_) {
              // Individual chat failures leave remaining unread conversations to proceed.
            }
          }(),
      ]);
      _checkCurrent();
      if (rateLimited || needsSession || offline) break;
    }
    return (
      attempted: tasks.length,
      cleared: cleared,
      rateLimited: rateLimited,
      needsSession: needsSession,
    );
  }

  void _checkCurrent() {
    if (isCurrent?.call() == false)
      throw const ChatRemoteException(Copy.chatRemoteAccountChanged);
  }

  static void _requireManager(ChatGroupInfo group) {
    if (!group.canManage)
      throw const ChatRemoteException(Copy.chatGroupManageDenied);
  }

  static ChatGroupMember? _member(ChatGroupInfo group, String id) {
    for (final member in group.members) {
      if (member.id == id) return member;
    }
    return null;
  }

  static ChatConversation _conversation(
          String id, bool group, Map<String, dynamic> row) =>
      (
        id: id,
        group: group,
        request: false,
        title: _firstText([
          row['remark'],
          row['name'],
          row['screen_name'],
          row['nickname'],
          row['groupname'],
          row['system_name'],
        ], group ? '群聊' : '微博用户'),
        preview: '',
        unread: 0,
        avatar: imageUrl(row['profile_image_url']) ??
            imageUrl(row['avatar_large']) ??
            imageUrl(row['avatar']) ??
            imageUrl(row['round_avatar_large']),
        ext: null,
      );

  static List<dynamic> _rows(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return const [];
    if (value is List) return value;
    throw const ChatRemoteException(Copy.chatRemoteSearchFailed);
  }

  static Map<String, dynamic>? _map(Object? value) =>
      value is Map<String, dynamic> ? value : null;

  static String _firstText(List<Object?> values, String fallback) {
    for (final value in values) {
      final text = _text(value, '');
      if (text.isNotEmpty) return text;
    }
    return fallback;
  }

  static String _text(Object? value, String fallback) {
    final result = value is String ? plainText(value).trim() : '';
    return result.isEmpty ? fallback : result;
  }

  static String? _id(Object? value) {
    if (value is! String && value is! int) return null;
    final string = value.toString();
    return RegExp(r'^[1-9]\d*$').hasMatch(string) ? string : null;
  }

  static void _requireId(String value) {
    if (_id(value) == null)
      throw ArgumentError.value(value, 'id', 'Invalid ID');
  }

  static int? _nonNegativeInt(Object? value) {
    if (value is int) return value >= 0 ? value : null;
    if (value is String && RegExp(r'^\d+$').hasMatch(value))
      return int.tryParse(value);
    return null;
  }

  static bool? _flag(Object? value) {
    if (value is bool) return value;
    if (value is int && (value == 0 || value == 1)) return value == 1;
    if (value is String && (value == '0' || value == '1')) return value == '1';
    return null;
  }

  static void _checkFailure(Map<String, dynamic> result,
      {bool isRecall = false, Copy failure = Copy.chatGroupActionFailed}) {
    if (isRecall &&
        [result['error_msg'], result['error'], result['msg']]
            .whereType<String>()
            .any((message) =>
                message.contains('三分钟') ||
                message.toLowerCase().contains('over 3 mins'))) {
      throw const ChatRemoteException(Copy.chatRecallExpired);
    }
    if ((result['error'] != null && result['error'] != '') ||
        result['error_code'] != null ||
        (failure != Copy.chatGroupActionFailed &&
            _flag(result['ok']) == false) ||
        _flag(result['result']) == false) {
      throw ChatRemoteException(failure);
    }
  }
}
