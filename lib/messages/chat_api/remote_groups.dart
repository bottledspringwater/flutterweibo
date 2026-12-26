import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import 'remote_models.dart';
import 'remote_transport.dart';
import 'remote_values.dart';

/// Group lifecycle and management operations.
class ChatRemoteGroups {
  ChatRemoteGroups(this.t);
  final ChatRemoteTransport t;

  String get uid => t.uid;

  static const _query = '/webim/query_group.json';

  Future<List<ChatGroupMember>> bilateralFriends() async {
    final result = await t.getJson('/webim/query_bilateral_friends.json', {});
    final raw = result['friends'];
    if (raw is! List) {
      throw const ChatRemoteException(Copy.chatContactsLoadFailed);
    }
    final members = <ChatGroupMember>[];
    final seen = <String>{};
    void add(Object? value) {
      final row = chatRemoteMap(value);
      if (row == null) return;
      final id = chatRemoteId(row['id'] ?? row['uid']);
      if (id == null || id == uid || !seen.add(id)) return;
      members.add(ChatGroupMember(
          id: id,
          name: chatRemoteText(row['name'] ?? row['screen_name'], '微博用户'),
          avatar: imageUrl(row['profile_image_url']) ??
              imageUrl(row['avatar_large']) ??
              imageUrl(row['avatar']),
          isAdmin: false));
    }

    for (final value in raw) {
      final row = chatRemoteMap(value);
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
    final value = chatRemoteGroupName(name);
    if (chatRemoteTextWeight(description) > 280 ||
        description.contains('\x00')) {
      throw ArgumentError.value(
          description, 'description', 'Invalid group description');
    }
    final ids = _recipientIds(memberIds);
    if (ids.length < 2) throw ArgumentError('Select at least two friends');
    await _requireFriends(ids);
    final result = await t.postJson('/webim/groupchat/create.json',
        {'name': value, 'summary': description, 'members': ids.join(',')});
    final gid = chatRemoteId(result['id']);
    if (gid == null) throw chatRemoteUnconfirmed();
    return _readback(
        gid,
        (after) =>
            after.isMember &&
            after.owner == uid &&
            after.name == value &&
            after.description == plainText(description) &&
            ids.every((id) => chatRemoteMember(after, id) != null));
  }

  Future<ChatGroupInvitation> inviteMembers(
      String gid, List<String> memberIds) async {
    requireChatRemoteId(gid);
    final ids = _recipientIds(memberIds);
    await _requireFriends(ids);
    // Read permissions after selecting/checking friends, immediately before POST.
    final before = await groupInfo(gid);
    if (!before.canInvite ||
        ids.any((id) => chatRemoteMember(before, id) != null)) {
      throw const ChatRemoteException(Copy.chatInviteFailed);
    }
    final result = await t.postJson(
        '/webim/groupchat/join.json', {'id': gid, 'uids': ids.join(',')});
    final rawPending = result['need_validate_invite_uids'];
    final pending = _pendingIds(rawPending);
    if (pending == null ||
        !pending.every(ids.contains) ||
        (chatRemoteFlag(result['result']) != true && pending.isEmpty)) {
      throw chatRemoteUnconfirmed();
    }
    final after = await _readback(
        gid,
        (after) =>
            after.isMember &&
            ids.every((id) =>
                pending.contains(id) || chatRemoteMember(after, id) != null));
    return ChatGroupInvitation(
        info: after,
        pendingIds: List.unmodifiable(
            pending.where((id) => chatRemoteMember(after, id) == null)));
  }

  Future<void> _requireFriends(List<String> ids) async {
    final friends =
        (await bilateralFriends()).map((member) => member.id).toSet();
    if (!ids.every(friends.contains)) {
      throw const ChatRemoteException(Copy.chatChooseMutualFriends);
    }
  }

  List<String> _recipientIds(List<String> ids) {
    for (final id in ids) {
      requireChatRemoteId(id);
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
      final id = chatRemoteId(row);
      if (id == null) return null;
      ids.add(id);
    }
    return ids.toList();
  }

  Future<ChatGroupInfo> groupInfo(String gid) async {
    requireChatRemoteId(gid);
    final json = await t.getJson(_query, {
      'id': gid,
      'is_pc': '1',
      'query_member': '1',
      'query_all_member': '1',
      'sort_by_jp': '1',
      'query_member_count': '5000',
    });
    if (chatRemoteId(json['id']) != gid || json['name'] is! String) {
      throw const ChatRemoteException(Copy.chatGroupLoadFailed);
    }
    final isMember = (await t.memberships([gid]))[gid] == true;
    final owner = chatRemoteId(json['owner']) ?? '';
    final adminIds = <String>{};
    final rawAdmins = json['admins'];
    final adminsKnown = rawAdmins is List &&
        rawAdmins.every((value) => chatRemoteId(value) != null);
    if (adminsKnown) {
      for (final raw in rawAdmins) {
        final id = chatRemoteId(raw);
        if (id != null) adminIds.add(id);
      }
    }
    final members = <ChatGroupMember>[];
    final seen = <String>{};
    final rawMembers = json['member_infos'];
    if (rawMembers is List) {
      for (final value in rawMembers) {
        final row = chatRemoteMap(value);
        if (row == null) continue;
        final id = chatRemoteId(row['uid']);
        if (id == null || !seen.add(id)) continue;
        members.add(ChatGroupMember(
          id: id,
          name: chatRemoteText(row['screen_name'], '微博用户'),
          avatar: imageUrl(row['profile_image_url']),
          isAdmin: adminIds.contains(id),
        ));
      }
    }
    final count = chatRemoteNonNegativeInt(json['member_count']);
    final role = !isMember
        ? ChatGroupRole.none
        : owner == uid
            ? ChatGroupRole.owner
            : adminIds.contains(uid)
                ? ChatGroupRole.admin
                : ChatGroupRole.member;
    return ChatGroupInfo(
      id: gid,
      name: chatRemoteText(json['name'], '群聊'),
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
              chatRemoteFlag(json['disable_invite']) == false),
      membersComplete:
          rawMembers is List && count != null && count == members.length,
    );
  }

  Future<ChatGroupInfo> updateGroupDescription(
      String gid, String description) async {
    requireChatRemoteId(gid);
    final trimmed = description.trim();
    if (trimmed.contains('\x00') || chatRemoteTextWeight(trimmed) > 280) {
      throw ArgumentError.value(
          description, 'description', 'Invalid group description');
    }
    final before = await groupInfo(gid);
    requireChatRemoteManager(before);
    await t
        .write('/webim/groupchat/update.json', {'id': gid, 'summary': trimmed});
    return _readback(
        gid,
        (after) =>
            after.isMember && (after.description ?? '') == plainText(trimmed));
  }

  Future<ChatGroupInfo> transferGroupOwner(
      String gid, String newOwnerUid) async {
    requireChatRemoteId(gid);
    requireChatRemoteId(newOwnerUid);
    final before = await groupInfo(gid);
    final target = chatRemoteMember(before, newOwnerUid);
    if (before.role != ChatGroupRole.owner ||
        target == null ||
        newOwnerUid == uid ||
        newOwnerUid == before.owner) {
      throw const ChatRemoteException(Copy.chatGroupManageDenied);
    }
    await t.postUnread('/webim/groupchat/set_group_owner.json', {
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
    requireChatRemoteId(gid);
    final value = chatRemoteGroupName(name);
    final before = await groupInfo(gid);
    requireChatRemoteManager(before);
    await t.write('/webim/groupchat/update.json', {'id': gid, 'name': value});
    return _readback(gid, (after) => after.isMember && after.name == value);
  }

  Future<void> leaveGroup(String gid) async {
    final before = await groupInfo(gid);
    if (!before.isMember) {
      throw const ChatRemoteException(Copy.chatGroupNotMember);
    }
    // The web UI also deletes its local conversation/history entrance. Exiting
    // does not require this separate destructive delete_message request.
    await t
        .write('/webim/groupchat/exit.json', {'id': gid, 'keep_entrance': '0'});
    try {
      final membership = (await t.memberships([gid]))[gid];
      if (membership != false) {
        throw const ChatRemoteException(Copy.chatGroupLeaveUnconfirmed,
            unconfirmed: true);
      }
    } catch (_) {
      throw const ChatRemoteException(Copy.chatGroupLeaveUnconfirmed,
          unconfirmed: true);
    }
  }

  Future<ChatGroupInfo> removeMember(String gid, String memberUid) async {
    requireChatRemoteId(memberUid);
    final before = await groupInfo(gid);
    requireChatRemoteManager(before);
    final target = chatRemoteMember(before, memberUid);
    if (target == null ||
        memberUid == uid ||
        memberUid == before.owner ||
        (before.role == ChatGroupRole.admin && target.isAdmin)) {
      throw const ChatRemoteException(Copy.chatGroupRemoveFailed);
    }
    await t.write('/webim/groupchat/kick.json', {'id': gid, 'uids': memberUid});
    return _readback(
        gid,
        (after) =>
            after.isMember &&
            after.membersComplete &&
            chatRemoteMember(after, memberUid) == null);
  }

  Future<ChatGroupInfo> setAdmin(
      String gid, String memberUid, bool enabled) async {
    requireChatRemoteId(memberUid);
    final before = await groupInfo(gid);
    final target = chatRemoteMember(before, memberUid);
    if (before.role != ChatGroupRole.owner ||
        target == null ||
        memberUid == uid ||
        memberUid == before.owner ||
        target.isAdmin == enabled ||
        before.adminCount == null ||
        (enabled && before.adminCount! >= 10)) {
      throw const ChatRemoteException(Copy.chatGroupAdminChangeFailed);
    }
    await t.write(
        enabled
            ? '/webim/groupchat/add_admin.json'
            : '/webim/groupchat/delete_admin.json',
        {'id': gid, 'admin_uid': memberUid});
    return _readback(gid, (after) {
      final member = chatRemoteMember(after, memberUid);
      return after.isMember &&
          after.adminCount != null &&
          member != null &&
          member.isAdmin == enabled;
    });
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
}
