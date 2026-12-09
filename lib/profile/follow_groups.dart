import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../feed/feed_data.dart';
import '../feed/home_boards.dart';
import '../identity/user_identity.dart';
import '../l10n/copy.dart';
import '../settings/app_preferences_store.dart';

typedef FollowGroupsOwner = (String uid, int mobile, int desktop);

class FollowGroupsSessionUnavailable implements Exception {
  const FollowGroupsSessionUnavailable();
}

class FollowGroupMember {
  const FollowGroupMember(
      this.uid, this.name, this.avatar, this.bio, this.identity);

  final String uid, name, bio;
  final String? avatar;
  final UserIdentity identity;
}

typedef FollowGroupMemberPage = ({
  List<FollowGroupMember> members,
  bool hasMore,
  String listId,
});

class FollowGroups extends ChangeNotifier {
  FollowGroups({
    required FollowGroupsOwner? Function() owner,
    required this.hasDesktopCredential,
    required this.getJson,
    FlutterSecureStorage? storage,
  })  : _owner = owner,
        _storage = storage;

  static const _defaultStorage = FlutterSecureStorage();
  final FollowGroupsOwner? Function() _owner;
  final bool Function() hasDesktopCredential;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final FlutterSecureStorage? _storage;

  FollowGroupsOwner? _boundOwner;
  List<FollowGroup>? _groups;
  bool _loading = false, _failed = false, _disposed = false;
  int _revision = 0;
  Future<void> _cacheOperations = Future.value();

  FollowGroupsOwner? get owner => _disposed ? null : _owner();
  List<FollowGroup>? get groups => owner == _boundOwner ? _groups : null;
  bool get loading => owner == _boundOwner && _loading;
  bool get failed => owner == _boundOwner && _failed;

  void accountChanged() {
    if (_disposed || _boundOwner == owner) return;
    _boundOwner = owner;
    _revision++;
    _groups = null;
    _loading = _failed = false;
    notifyListeners();
  }

  static String _key(String uid) => 'follow.groups.v1.$uid';

  Future<void> _withCache(Future<void> Function() operation,
      {bool ignoreFailure = true}) {
    final queued = _cacheOperations.then((_) => operation());
    _cacheOperations = queued.catchError((Object _) {});
    return ignoreFailure ? _cacheOperations : queued;
  }

  Future<void> clearCache(String uid) {
    if (_boundOwner?.$1 == uid && !_disposed) {
      _revision++;
      _groups = null;
      _loading = _failed = false;
      notifyListeners();
    }
    return _withCache(
        () => _storage != null
            ? _storage.delete(key: _key(uid))
            : AppPreferencesStore.instance
                .delete(_key(uid), legacy: _defaultStorage),
        ignoreFailure: false);
  }

  static const _virtualFeedLabels = {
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

  static bool _isPeopleGroup(FollowGroup group) =>
      !group.isDefault || !_virtualFeedLabels.contains(group.board.label);

  static bool _isAllFollowingGroup(FollowGroup group) =>
      group.board.target.startsWith('10001') ||
      group.board.label == '全部关注' ||
      group.board.label == '关注';

  Future<void> refresh() async {
    accountChanged();
    final opened = owner;
    if (opened == null || _loading) return;
    final revision = _revision;
    bool current() => owner == opened && revision == _revision;
    _loading = true;
    _failed = false;
    notifyListeners();
    try {
      if (_groups == null) {
        await _withCache(() async {
          if (!current()) return;
          final key = _key(opened.$1);
          final saved = await (_storage != null
              ? _storage.read(key: key)
              : AppPreferencesStore.instance
                  .read(key, legacy: _defaultStorage));
          if (saved == null || !current()) return;
          final cache = asMap(jsonDecode(saved));
          if (cache['uid'] != opened.$1 || cache['groups'] is! List) return;
          _groups = List.unmodifiable((cache['groups'] as List)
              .map(_cachedGroup)
              .nonNulls
              .where(_isPeopleGroup));
          notifyListeners();
        });
      }
      if (!current()) return;
      final api = HomeBoardsApi((uri) => readForOwner(opened, uri));
      var result = <FollowGroup>[];
      if (hasDesktopCredential()) {
        try {
          await _verifyDesktop(opened, api);
          result = await api.desktopFollowGroups();
          if (result.isNotEmpty) await _verifyDesktop(opened, api);
        } catch (_) {
          result = [];
        }
      }
      if (!current()) return;
      if (result.isEmpty) result = await api.mobileFollowGroups();
      if (!current()) return;
      final unique = {
        for (final group in result)
          if (_isPeopleGroup(group)) group.board.key: group
      };
      _groups = List.unmodifiable(unique.values);
      await _withCache(() async {
        if (!current()) return;
        final key = _key(opened.$1);
        final encoded = jsonEncode({
          'uid': opened.$1,
          'groups': [
            for (final group in unique.values)
              {
                'gid': group.board.target,
                'name': group.board.label,
                'desktop': group.board.usesDesktop,
                'default': group.isDefault,
                'memberId': group.memberId,
              },
          ],
        });
        if (_storage != null) {
          await _storage.write(key: key, value: encoded);
        } else {
          await AppPreferencesStore.instance
              .write(key, encoded, legacy: _defaultStorage);
        }
      });
    } catch (_) {
      if (current()) _failed = true;
    } finally {
      if (current()) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  static FollowGroup? _cachedGroup(Object? value) {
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

  Future<Map<String, dynamic>> readForOwner(
      FollowGroupsOwner opened, Uri uri) async {
    if (owner != opened) throw const FollowGroupsSessionUnavailable();
    final result = await getJson(uri);
    if (owner != opened) throw const FollowGroupsSessionUnavailable();
    return result;
  }

  Future<void> _verifyDesktop(
      FollowGroupsOwner opened, HomeBoardsApi api) async {
    try {
      if (hasDesktopCredential() && await api.desktopUidMatches(opened.$1)) {
        return;
      }
    } catch (_) {
      // Present a single recovery path for unavailable or mismatched login.
    }
    throw const FollowGroupsSessionUnavailable();
  }

  Future<FeedPage> timeline(
      FollowGroupsOwner opened, FollowGroup group, FeedCursor? cursor) async {
    final api = HomeBoardsApi((uri) => readForOwner(opened, uri));
    try {
      if (group.board.usesDesktop && cursor != null) {
        await _verifyDesktop(opened, api);
      }
      final result = await api.fetch(group.board, cursor, uid: opened.$1);
      if (group.board.usesDesktop) await _verifyDesktop(opened, api);
      return result;
    } catch (_) {
      throw const FeedException(Copy.unableToLoadTryAgain);
    }
  }

  Future<String> _memberListId(
      FollowGroupsOwner opened, FollowGroup group) async {
    if (group.memberId case final id?) return id;
    final gid = group.board.target;
    // C26's profile tabs can expose a different ID from the feed directory.
    try {
      final response = await readForOwner(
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
    final api = HomeBoardsApi((uri) => readForOwner(opened, uri));
    await _verifyDesktop(opened, api);
    final bool allFollowing = _isAllFollowingGroup(group);
    final resolvedListId =
        allFollowing ? group.board.target : (listId ?? await _memberListId(opened, group));
    final response = await readForOwner(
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
    await _verifyDesktop(opened, api);
    final data = response['data'] is Map ? asMap(response['data']) : response;
    final users = data['users'] ?? response['users'];
    if (users is! List) throw const FormatException('Missing group members');
    final members = <FollowGroupMember>[];
    for (final raw in users) {
      final user = asMap(raw);
      final uid = '${user['idstr'] ?? user['id'] ?? ''}';
      if (!RegExp(r'^[1-9]\d*$').hasMatch(uid)) continue;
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

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
