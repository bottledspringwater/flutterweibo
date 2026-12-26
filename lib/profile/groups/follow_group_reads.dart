import '../../feed/feed_data.dart';
import '../../feed/home_boards.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import 'follow_group_host.dart';
import 'follow_group_models.dart';
import 'follow_group_parsing.dart';

/// Read-side directory/member queries for [FollowGroups].
class FollowGroupReads {
  const FollowGroupReads(this._host);

  final FollowGroupsHost _host;

  Future<String> memberListId(
      FollowGroupsOwner opened, FollowGroup group) async {
    if (group.memberId case final id?) return id;
    final gid = group.board.target;
    // C26's profile tabs can expose a different ID from the feed directory.
    try {
      final response = await _host.readForOwner(
        opened,
        Uri.https(
            'weibo.com', '/ajax/profile/getGroups', {'showBilateral': '1'}),
      );
      requireSuccess(response);
      final tabs = asMap(response['data'])['lists'];
      if (tabs is List) {
        final matchesById = <String>{}, matchesByName = <String>{};
        for (final raw in tabs) {
          final tab = asMap(raw);
          final id =
              '${tab['idstr'] ?? tab['list_id'] ?? tab['gid'] ?? tab['id'] ?? ''}';
          if (!HomeBoardsApi.isGroupId(id)) continue;
          if (id == gid ||
              '${tab['id']}' == gid ||
              '${tab['gid']}' == gid ||
              '${tab['list_id']}' == gid) {
            matchesById.add(id);
          }
          final label = '${tab['name'] ?? tab['title'] ?? ''}';
          if (label == group.board.label) matchesByName.add(id);
        }
        if (matchesById.length == 1) return matchesById.single;
        if (matchesById.isEmpty && matchesByName.length == 1) {
          return matchesByName.single;
        }
      }
    } catch (_) {
      // The feed GID remains available when the profile directory fails.
    }
    return gid;
  }

  Future<FollowGroupMemberPage> members(
      FollowGroupsOwner opened, FollowGroup group, int page,
      {String? listId}) async {
    final api = _host.api(opened);
    await _host.verifyDesktop(opened, api);
    final bool allFollowing = isAllFollowingGroup(group);
    final resolvedListId = allFollowing
        ? group.board.target
        : (listId ?? await memberListId(opened, group));
    final response = await _host.readForOwner(
      opened,
      allFollowing
          ? Uri.https('weibo.com', '/ajax/friendships/friends', {
              'uid': opened.$1,
              'page': '$page',
            })
          : Uri.https('weibo.com', '/ajax/profile/getGroupMembers', {
              'list_id': resolvedListId,
              'page': '$page',
            }),
    );
    requireSuccess(response);
    await _host.verifyDesktop(opened, api);
    return parseMembersPage(response, page, resolvedListId);
  }

  /// Fetches the authenticated account's full following list page-by-page.
  Future<FollowGroupMemberPage> allFollowingMembers(
      FollowGroupsOwner opened, int page) async {
    final api = _host.api(opened);
    await _host.verifyDesktop(opened, api);
    final response = await _host.readForOwner(
      opened,
      Uri.https('weibo.com', '/ajax/friendships/friends', {
        'uid': opened.$1,
        'page': '$page',
      }),
    );
    requireSuccess(response);
    await _host.verifyDesktop(opened, api);
    return parseMembersPage(response, page, '10001${opened.$1}');
  }

  Future<List<EditableFollowGroup>> fetchEditableGroups(
    FollowGroupsOwner opened, {
    String? targetUid,
  }) async {
    final api = _host.api(opened);
    await _host.verifyDesktop(opened, api);
    final query = targetUid != null
        ? {'target_uid': targetUid, 'filterType': 'system'}
        : {'showBilateral': '1'};
    final response = await _host.readForOwner(
      opened,
      Uri.https('weibo.com', '/ajax/profile/getGroups', query),
    );
    requireSuccess(response);
    await _host.verifyDesktop(opened, api);
    final rawLists = asMap(response['data'])['lists'];
    if (rawLists is! List) {
      throw const FormatException('Missing editable groups list');
    }
    final seen = <String>{};
    final result = <EditableFollowGroup>[];
    for (final item in rawLists) {
      final parsed = parseEditableGroup(item);
      if (parsed != null && seen.add(parsed.listId)) {
        result.add(parsed);
      }
    }
    return List.unmodifiable(result);
  }

  /// Loads editable custom groups, current membership, and optional special-follow state.
  Future<UserFollowGroupsState> loadUserGroups(
    FollowGroupsOwner opened,
    String targetUid,
  ) async {
    if (!isPositiveNumericId(targetUid) || targetUid == opened.$1) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    final api = _host.api(opened);
    await _host.verifyDesktop(opened, api);
    final groupsFuture = fetchEditableGroups(opened, targetUid: targetUid);
    final listFuture = _host
        .readForOwner(
          opened,
          Uri.https(
              'weibo.com', '/ajax/profile/getGroupList', {'uid': targetUid}),
        )
        .catchError((Object _) => const <String, dynamic>{});
    final specialFuture = _host
        .readForOwner(
          opened,
          Uri.https('weibo.com', '/ajax/profile/info', {'uid': targetUid}),
        )
        .catchError((Object _) => const <String, dynamic>{});

    final groups = await groupsFuture;
    final listJson = await listFuture;
    final specialJson = await specialFuture;
    if (_host.owner() != opened) throw const FollowGroupsSessionUnavailable();

    final editableIds = {
      for (final g in groups)
        if (g.isEditable) g.listId,
    };
    final memberIds = <String>{
      for (final g in groups)
        if (g.isEditable && g.memberExists) g.listId,
    };
    if (listJson['ok'] == 1 || listJson['ok'] == true) {
      final rows = listJson['data'];
      if (rows is List) {
        for (final raw in rows) {
          final row = asMap(raw);
          final id = '${row['idstr'] ?? row['list_id'] ?? row['id'] ?? ''}';
          if (editableIds.contains(id)) memberIds.add(id);
        }
      }
    }

    bool? isSpecialFollow;
    if (specialJson['ok'] == 1 || specialJson['ok'] == true) {
      final user = asMap(asMap(specialJson['data'])['user']);
      if ('${user['idstr'] ?? user['id'] ?? ''}' == targetUid) {
        isSpecialFollow = weiboFlag(user['special_follow']);
      }
    }
    return (
      groups: List<EditableFollowGroup>.unmodifiable(
          groups.where((g) => g.isEditable)),
      memberListIds: Set<String>.unmodifiable(memberIds),
      isSpecialFollow: isSpecialFollow,
    );
  }
}
