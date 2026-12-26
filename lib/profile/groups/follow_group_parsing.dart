import '../../feed/feed_data.dart';
import '../../feed/home_boards.dart';
import '../../identity/user_identity.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import 'follow_group_models.dart';

const _virtualFeedLabels = {
  '最新微博',
  '原创',
  '视频',
  '关注视频',
  '超话社区',
  '超话',
  'V+微博',
  '群微博',
  '热门',
};

bool isPeopleGroup(FollowGroup group) =>
    !group.isDefault || !_virtualFeedLabels.contains(group.board.label);

bool isAllFollowingGroup(FollowGroup group) =>
    group.board.target.startsWith('10001') ||
    group.board.label == '全部关注' ||
    group.board.label == '关注';

FollowGroup? cachedFollowGroup(Object? value) {
  final row = asMap(value);
  final gid = row['gid'], name = row['name'], memberId = row['memberId'];
  if (gid is! String ||
      !HomeBoardsApi.isGroupId(gid) ||
      name is! String ||
      name.trim().isEmpty ||
      (memberId != null &&
          (memberId is! String || !HomeBoardsApi.isGroupId(memberId)))) {
    return null;
  }
  final desktop = row['desktop'] == true;
  return FollowGroup(
    HomeBoard(
      '${desktop ? 'desktop' : 'mobile'}-group:$gid',
      name,
      desktop ? HomeSource.desktopGroup : HomeSource.mobileGroup,
      gid,
    ),
    isDefault: row['default'] == true,
    memberId: memberId as String?,
  );
}

FollowGroupMemberPage parseMembersPage(
  Map<String, dynamic> response,
  int page,
  String resolvedListId,
) {
  final data = response['data'] is Map ? asMap(response['data']) : response;
  final users = data['users'] ?? response['users'];
  if (users is! List) throw const FormatException('Missing group members');
  final members = <FollowGroupMember>[];
  for (final raw in users) {
    final user = asMap(raw);
    final idstr = '${user['idstr'] ?? ''}'.trim();
    final uid = idstr.isNotEmpty ? idstr : '${user['id'] ?? ''}'.trim();
    if (!isPositiveNumericId(uid)) continue;
    final name = plainText('${user['screen_name'] ?? ''}').trim();
    if (name.isEmpty) continue;
    members.add(FollowGroupMember(
      uid,
      name,
      imageUrl(user['avatar_hd']) ??
          imageUrl(user['avatar_large']) ??
          imageUrl(user['profile_image_url']),
      plainText('${user['description'] ?? ''}').trim(),
      UserIdentity.fromJson(user),
    ));
  }
  if (users.isNotEmpty && members.isEmpty) {
    throw const FormatException('Invalid group members');
  }
  final nextCursor = data['next_cursor'] ?? response['next_cursor'];
  final total = integer(data['total_number'] ?? response['total_number']);
  final hasMore = users.isNotEmpty &&
      (nextCursor != null
          ? integer(nextCursor) != 0
          : total == null || total > page * users.length);
  return (
    members: members,
    hasMore: hasMore,
    listId: resolvedListId,
  );
}

bool isValidEditableGroupId(String id) =>
    HomeBoardsApi.isGroupId(id) && id != '0' && id != 'more';

EditableFollowGroup? parseEditableGroup(Object? raw) {
  final row = asMap(raw);
  if (row.isEmpty) return null;
  final id =
      '${row['idstr'] ?? row['list_id'] ?? row['gid'] ?? row['id'] ?? ''}'
          .trim();
  if (!isValidEditableGroupId(id)) return null;
  final name = plainText('${row['name'] ?? row['title'] ?? ''}').trim();
  if (name.isEmpty) return null;
  final mode = '${row['mode'] ?? ''}'.trim().toLowerCase();
  final isPublic = mode == 'public' || weiboFlag(row['isOpen']) == true;
  return EditableFollowGroup(
    listId: id,
    name: name,
    isSystem: mode == 'system',
    isPublic: isPublic,
    memberCount: integer(row['member_count'] ?? row['count']),
    memberExists: weiboFlag(row['exist']) == true,
  );
}

String? sanitizeServerMessage(Object? raw) {
  if (raw is! String) return null;
  final text = plainText(raw).trim();
  if (text.isEmpty || text.length > 80) return null;
  if (text.contains('http://') || text.contains('https://')) return null;
  return text;
}

void requireGroupWriteSuccess(
  Map<String, dynamic> json, {
  bool requireDataResult = false,
}) {
  final ok = json['ok'] == 1 || json['ok'] == true;
  if (!ok) {
    if (json['ok'] == -100 || json['url'] != null) {
      requireSuccess(json);
    }
    final serverMsg = sanitizeServerMessage(json['msg'] ?? json['message']);
    if (serverMsg != null) {
      throw FeedException(serverMsg);
    }
    requireSuccess(json);
  }
  if (requireDataResult) {
    final result = weiboFlag(asMap(json['data'])['result']);
    if (result != true) {
      final serverMsg = sanitizeServerMessage(json['msg'] ?? json['message']);
      throw FeedException(serverMsg ?? Copy.followGroupsActionFailed);
    }
  }
}
