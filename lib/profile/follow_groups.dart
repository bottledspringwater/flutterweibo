import 'dart:convert';
import 'profile_api.dart';
import 'subscription_feed.dart';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../feed/feed_data.dart';
import '../feed/home_boards.dart';
import '../identity/user_identity.dart';
import '../l10n/copy.dart';
import '../session/app_mutation_bus.dart';
import '../settings/app_preferences_store.dart';

typedef FollowGroupsOwner = (String uid, int mobile, int desktop);

enum FollowGroupNameError { empty, tooLong }

/// Validates a custom follow-group name against Weibo's 1..8 character rule.
FollowGroupNameError? followGroupNameError(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return FollowGroupNameError.empty;
  if (trimmed.runes.length > 8) return FollowGroupNameError.tooLong;
  return null;
}

class EditableFollowGroup {
  const EditableFollowGroup({
    required this.listId,
    required this.name,
    required this.isSystem,
    required this.isPublic,
    this.memberCount,
    this.memberExists = false,
  });

  final String listId;
  final String name;
  final bool isSystem;
  final bool isPublic;
  final int? memberCount;
  final bool memberExists;

  bool get isEditable => !isSystem;
}

typedef UserFollowGroupsState = ({
  List<EditableFollowGroup> groups,
  Set<String> memberListIds,
  bool? isSpecialFollow,
});

/// Provides access to the current account's [FollowGroups] controller across routes.
class FollowGroupsScope extends InheritedWidget {
  const FollowGroupsScope({
    super.key,
    required this.resolveGroups,
    required super.child,
  });

  factory FollowGroupsScope.value({
    Key? key,
    required FollowGroups groups,
    required Widget child,
  }) =>
      FollowGroupsScope(
        key: key,
        resolveGroups: () => groups,
        child: child,
      );

  final FollowGroups? Function() resolveGroups;

  static FollowGroups? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FollowGroupsScope>()
      ?.resolveGroups();

  @override
  bool updateShouldNotify(FollowGroupsScope oldWidget) =>
      resolveGroups != oldWidget.resolveGroups;
}

class FollowGroupsSessionUnavailable implements Exception {
  const FollowGroupsSessionUnavailable();
}

/// Thrown by batch group writes when at least one chunk was committed on the
/// server before a later chunk failed. [committedUids] lists the accounts whose
/// membership already changed so callers can reconcile their UI.
class FollowGroupBatchPartialFailure extends FeedException {
  FollowGroupBatchPartialFailure({
    required this.committedUids,
    required this.cause,
  }) : super(
          _feed(cause)?.displayMessage ?? Copy.followGroupsActionFailed,
          needsSession: _feed(cause)?.needsSession ?? false,
          rateLimited: _feed(cause)?.rateLimited ?? false,
          kind: _feed(cause)?.kind,
        );

  static FeedException? _feed(Object cause) =>
      cause is FeedException ? cause : null;

  final List<String> committedUids;
  final Object cause;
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
    this.guardedPostJson,
    this.guardedPostForm,
    this.onGroupsChanged,
    this.invalidateDirectory,
    FlutterSecureStorage? storage,
  })  : _owner = owner,
        _storage = storage;

  static const _defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  final FollowGroupsOwner? Function() _owner;
  final bool Function() hasDesktopCredential;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<Map<String, dynamic>> Function(
          Uri uri, Map<String, dynamic> fields, void Function() beforeSend)?
      guardedPostJson;
  final Future<Map<String, dynamic>> Function(
          Uri uri, Map<String, String> fields, void Function() beforeSend)?
      guardedPostForm;
  final VoidCallback? onGroupsChanged;
  final VoidCallback? invalidateDirectory;
  final FlutterSecureStorage? _storage;

  bool get canEdit => guardedPostJson != null && hasDesktopCredential();
  bool get canEditSpecialFollow =>
      guardedPostForm != null && hasDesktopCredential();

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
        } catch (error) {
          if (error is FeedException &&
              (error.rateLimited ||
                  error.effectiveKind == FeedErrorKind.rateLimited ||
                  error.effectiveKind == FeedErrorKind.accountChanged ||
                  error.displayMessage == Copy.yourAccountHasChanged)) rethrow;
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
      await _persistGroupsCache(opened, _groups!, current);
    } catch (_) {
      if (current()) _failed = true;
    } finally {
      if (current()) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _persistGroupsCache(
    FollowGroupsOwner opened,
    List<FollowGroup> list,
    bool Function() current,
  ) =>
      _withCache(() async {
        if (!current()) return;
        final key = _key(opened.$1);
        final encoded = jsonEncode({
          'uid': opened.$1,
          'groups': [
            for (final group in list)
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
    } catch (error) {
      if (error is FeedException && stopsFetch(error)) rethrow;
      throw const FeedException(Copy.unableToLoadTryAgain);
    }
  }

  Future<String> resolveListId(FollowGroupsOwner opened, FollowGroup group) =>
      _memberListId(opened, group);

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
    final resolvedListId = allFollowing
        ? group.board.target
        : (listId ?? await _memberListId(opened, group));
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
    return _parseMembersPage(response, page, resolvedListId);
  }

  /// Fetches the authenticated account's full following list page-by-page.
  Future<FollowGroupMemberPage> allFollowingMembers(
      FollowGroupsOwner opened, int page) async {
    final api = HomeBoardsApi((uri) => readForOwner(opened, uri));
    await _verifyDesktop(opened, api);
    final response = await readForOwner(
      opened,
      Uri.https('weibo.com', '/ajax/friendships/friends', {
        'uid': opened.$1,
        'page': '$page',
      }),
    );
    requireSuccess(response);
    await _verifyDesktop(opened, api);
    return _parseMembersPage(response, page, '10001${opened.$1}');
  }

  static FollowGroupMemberPage _parseMembersPage(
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

  static bool _isValidEditableGroupId(String id) =>
      HomeBoardsApi.isGroupId(id) && id != '0' && id != 'more';

  static EditableFollowGroup? _parseEditableGroup(Object? raw) {
    final row = asMap(raw);
    if (row.isEmpty) return null;
    final id =
        '${row['idstr'] ?? row['list_id'] ?? row['gid'] ?? row['id'] ?? ''}'
            .trim();
    if (!_isValidEditableGroupId(id)) return null;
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

  Future<void> _verifyWriteOwner(FollowGroupsOwner opened) async {
    if (owner != opened || !hasDesktopCredential() || guardedPostJson == null) {
      throw const FollowGroupsSessionUnavailable();
    }
    final api = HomeBoardsApi((uri) => readForOwner(opened, uri));
    await _verifyDesktop(opened, api);
    if (owner != opened) {
      throw const FeedException(Copy.followGroupsAccountChanged);
    }
  }

  void _guardBeforeSend(FollowGroupsOwner opened) {
    if (owner != opened) {
      throw const FeedException(Copy.followGroupsAccountChanged);
    }
  }

  static String? _sanitizeServerMessage(Object? raw) {
    if (raw is! String) return null;
    final text = plainText(raw).trim();
    if (text.isEmpty || text.length > 80) return null;
    if (text.contains('http://') || text.contains('https://')) return null;
    return text;
  }

  static void _requireGroupWriteSuccess(
    Map<String, dynamic> json, {
    bool requireDataResult = false,
  }) {
    final ok = json['ok'] == 1 || json['ok'] == true;
    if (!ok) {
      if (json['ok'] == -100 || json['url'] != null) {
        requireSuccess(json);
      }
      final serverMsg = _sanitizeServerMessage(json['msg'] ?? json['message']);
      if (serverMsg != null) {
        throw FeedException(serverMsg);
      }
      requireSuccess(json);
    }
    if (requireDataResult) {
      final result = weiboFlag(asMap(json['data'])['result']);
      if (result != true) {
        final serverMsg =
            _sanitizeServerMessage(json['msg'] ?? json['message']);
        throw FeedException(serverMsg ?? Copy.followGroupsActionFailed);
      }
    }
  }

  Future<List<EditableFollowGroup>> fetchEditableGroups(
    FollowGroupsOwner opened, {
    String? targetUid,
  }) async {
    final api = HomeBoardsApi((uri) => readForOwner(opened, uri));
    await _verifyDesktop(opened, api);
    final query = targetUid != null
        ? {'target_uid': targetUid, 'filterType': 'system'}
        : {'showBilateral': '1'};
    final response = await readForOwner(
      opened,
      Uri.https('weibo.com', '/ajax/profile/getGroups', query),
    );
    requireSuccess(response);
    await _verifyDesktop(opened, api);
    final rawLists = asMap(response['data'])['lists'];
    if (rawLists is! List) {
      throw const FormatException('Missing editable groups list');
    }
    final seen = <String>{};
    final result = <EditableFollowGroup>[];
    for (final item in rawLists) {
      final parsed = _parseEditableGroup(item);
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
    if (!RegExp(r'^[1-9]\d*$').hasMatch(targetUid) || targetUid == opened.$1) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    final api = HomeBoardsApi((uri) => readForOwner(opened, uri));
    await _verifyDesktop(opened, api);
    final groupsFuture = fetchEditableGroups(opened, targetUid: targetUid);
    final listFuture = readForOwner(
      opened,
      Uri.https('weibo.com', '/ajax/profile/getGroupList', {'uid': targetUid}),
    ).catchError((Object _) => const <String, dynamic>{});
    final specialFuture = readForOwner(
      opened,
      Uri.https('weibo.com', '/ajax/profile/info', {'uid': targetUid}),
    ).catchError((Object _) => const <String, dynamic>{});

    final groups = await groupsFuture;
    final listJson = await listFuture;
    final specialJson = await specialFuture;
    if (owner != opened) throw const FollowGroupsSessionUnavailable();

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

  Future<EditableFollowGroup> createGroup(
    FollowGroupsOwner opened,
    String name, {
    bool isPublic = false,
  }) async {
    final trimmed = name.trim();
    final err = followGroupNameError(trimmed);
    if (err != null) {
      throw FeedException(err == FollowGroupNameError.empty
          ? Copy.followGroupsNameEmpty
          : Copy.followGroupsNameTooLong);
    }
    await _verifyWriteOwner(opened);
    final response = await guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/createGroup'),
      {'name': trimmed, 'isOpen': isPublic},
      () => _guardBeforeSend(opened),
    );
    _requireGroupWriteSuccess(response);
    final created = _parseEditableGroup(response['data']);
    if (created == null) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    _markGroupsDirty(opened);
    await _syncAfterGroupMutation(opened);
    return created;
  }

  Future<void> updateGroup(
    FollowGroupsOwner opened,
    String listId,
    String name, {
    bool isPublic = false,
  }) async {
    final trimmed = name.trim();
    final err = followGroupNameError(trimmed);
    if (err != null) {
      throw FeedException(err == FollowGroupNameError.empty
          ? Copy.followGroupsNameEmpty
          : Copy.followGroupsNameTooLong);
    }
    if (!_isValidEditableGroupId(listId)) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    await _verifyWriteOwner(opened);
    final response = await guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/updateGroup'),
      {'list_id': listId, 'name': trimmed, 'isOpen': isPublic},
      () => _guardBeforeSend(opened),
    );
    _requireGroupWriteSuccess(response);
    _markGroupsDirty(opened);
    await _syncAfterGroupMutation(opened);
  }

  Future<void> destroyGroup(
    FollowGroupsOwner opened,
    String listId,
  ) async {
    if (!_isValidEditableGroupId(listId)) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    await _verifyWriteOwner(opened);
    final response = await guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/destroyGroup'),
      {'list_id': listId},
      () => _guardBeforeSend(opened),
    );
    _requireGroupWriteSuccess(response);
    _markGroupsDirty(opened);
    await _syncAfterGroupMutation(opened);
  }

  Future<void> updateGroupOrder(
    FollowGroupsOwner opened,
    List<String> orderedCustomListIds,
  ) async {
    await _verifyWriteOwner(opened);
    final currentGroups = await fetchEditableGroups(opened);
    final systemIds = <String>[
      for (final g in currentGroups)
        if (g.isSystem) g.listId,
    ];
    final existingCustom = <String>[
      for (final g in currentGroups)
        if (g.isEditable) g.listId,
    ];
    final validCustomSet = existingCustom.toSet();
    final orderedCustom = <String>[];
    final seen = <String>{...systemIds};
    for (final id in orderedCustomListIds) {
      if (validCustomSet.contains(id) && seen.add(id)) {
        orderedCustom.add(id);
      }
    }
    for (final id in existingCustom) {
      if (seen.add(id)) orderedCustom.add(id);
    }
    final allIds = [...systemIds, ...orderedCustom];
    if (allIds.isEmpty) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    final response = await guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/updateGroupOrder'),
      {'list_ids': allIds.join(',')},
      () => _guardBeforeSend(opened),
    );
    _requireGroupWriteSuccess(response);
    _markGroupsDirty(opened);
    await _syncAfterGroupMutation(opened, preferredCustomOrder: orderedCustom);
  }

  Future<void> setUserGroups(
    FollowGroupsOwner opened, {
    required List<String> uids,
    required List<String> listIds,
    required List<String> originListIds,
  }) async {
    final validUids = [
      for (final u in uids)
        if (RegExp(r'^[1-9]\d*$').hasMatch(u) && u != opened.$1) u,
    ];
    if (validUids.isEmpty) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    final cleanTargetIds = [
      for (final id in listIds)
        if (_isValidEditableGroupId(id)) id,
    ];
    final cleanOriginIds = [
      for (final id in originListIds)
        if (_isValidEditableGroupId(id)) id,
    ];
    await _verifyWriteOwner(opened);
    final response = await guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/setGroup'),
      {
        'uids': validUids.join(','),
        'list_ids': cleanTargetIds.join(','),
        'list_name': '',
        'origin_list_ids': cleanOriginIds.join(','),
      },
      () => _guardBeforeSend(opened),
    );
    _requireGroupWriteSuccess(response, requireDataResult: true);
    _markGroupsDirty(opened);
    await _syncAfterGroupMutation(opened);
  }

  Future<void> addMembersToGroup(
    FollowGroupsOwner opened,
    String listId,
    List<String> uids,
  ) async {
    if (!_isValidEditableGroupId(listId)) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    await _batchSetGroup(
      opened,
      uids: uids,
      listIds: [listId],
      originListIds: const [],
    );
  }

  Future<void> removeMembersFromGroup(
    FollowGroupsOwner opened,
    String listId,
    List<String> uids,
  ) async {
    if (!_isValidEditableGroupId(listId)) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    await _batchSetGroup(
      opened,
      uids: uids,
      listIds: const [],
      originListIds: [listId],
    );
  }

  Future<void> _batchSetGroup(
    FollowGroupsOwner opened, {
    required List<String> uids,
    required List<String> listIds,
    required List<String> originListIds,
  }) async {
    const chunkSize = 20;
    final cleanUids = <String>[
      for (final u in uids.toSet())
        if (RegExp(r'^[1-9]\d*$').hasMatch(u) && u != opened.$1) u,
    ];
    if (cleanUids.isEmpty) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    await _verifyWriteOwner(opened);
    final committed = <String>[];
    try {
      for (var i = 0; i < cleanUids.length; i += chunkSize) {
        final chunk = cleanUids.sublist(
          i,
          i + chunkSize > cleanUids.length ? cleanUids.length : i + chunkSize,
        );
        try {
          final response = await guardedPostJson!(
            Uri.https('weibo.com', '/ajax/profile/setGroup'),
            {
              'uids': chunk.join(','),
              'list_ids': listIds.join(','),
              'list_name': '',
              'origin_list_ids': originListIds.join(','),
            },
            () => _guardBeforeSend(opened),
          );
          _requireGroupWriteSuccess(response, requireDataResult: true);
        } catch (error) {
          if (committed.isEmpty) rethrow;
          throw FollowGroupBatchPartialFailure(
            committedUids: List.unmodifiable(committed),
            cause: error,
          );
        }
        committed.addAll(chunk);
        _markGroupsDirty(opened);
      }
    } finally {
      // Any committed chunk changed the server directory; resync even when a
      // later chunk failed so local groups never stay stale.
      if (committed.isNotEmpty) await _syncAfterGroupMutation(opened);
    }
  }

  Future<void> setSpecialFollow(
    FollowGroupsOwner opened,
    String targetUid,
    bool enabled,
  ) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(targetUid) || targetUid == opened.$1) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    if (owner != opened || !hasDesktopCredential() || guardedPostForm == null) {
      throw const FollowGroupsSessionUnavailable();
    }
    final api = HomeBoardsApi((uri) => readForOwner(opened, uri));
    await _verifyDesktop(opened, api);
    final response = await guardedPostForm!(
      Uri.https(
        'weibo.com',
        enabled
            ? '/ajax/friendships/specialAdd'
            : '/ajax/friendships/specialDestory',
      ),
      {'touid': targetUid},
      () => _guardBeforeSend(opened),
    );
    _requireGroupWriteSuccess(response);
    if (weiboFlag(response['result']) != true) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    _markGroupsDirty(opened);
    if (owner == opened && !_disposed) {
      invalidateDirectory?.call();
      onGroupsChanged?.call();
    }
    AppMutationBus.instance
        .markDirty(AppMutationDomain.subscriptions, ownerUid: opened.$1);
  }

  void _markGroupsDirty(FollowGroupsOwner opened) {
    ProfileMemoryCache.invalidate(opened.$1);
    SpecialFollowCache.invalidate(opened.$1);
    AppMutationBus.instance
        .markDirty(AppMutationDomain.followGroups, ownerUid: opened.$1);
  }

  Future<void> _syncAfterGroupMutation(
    FollowGroupsOwner opened, {
    List<String>? preferredCustomOrder,
  }) async {
    if (owner != opened || _disposed) return;
    invalidateDirectory?.call();
    try {
      await _applyGroupMutation(opened, preferredCustomOrder);
    } catch (_) {
      // Keep mutation success even if background directory refresh fails transiently.
    }
    if (owner == opened && !_disposed) {
      onGroupsChanged?.call();
    }
  }

  Future<void> _fullRefreshAfterMutation() async {
    // No authoritative directory (with its default groups) is loaded for this
    // owner: do a full refresh instead of persisting a synthesized,
    // default-less list. Invalidate any in-flight refresh first.
    _revision++;
    _loading = false;
    await refresh();
  }

  Future<void> _applyGroupMutation(
    FollowGroupsOwner opened,
    List<String>? preferredCustomOrder,
  ) async {
    if (owner != opened || _disposed) return;
    if (_groups == null || _boundOwner != opened) {
      await _fullRefreshAfterMutation();
      return;
    }
    final editable = await fetchEditableGroups(opened);
    if (owner != opened || _disposed) return;
    if (_groups == null || _boundOwner != opened) {
      await _fullRefreshAfterMutation();
      return;
    }
    // Discard any refresh that started before this mutation landed.
    _revision++;
    _loading = false;
    final existing = _groups ?? const <FollowGroup>[];
    final defaults = [
      for (final g in existing)
        if (g.isDefault) g,
    ];
    final existingByMemberId = <String, FollowGroup>{};
    for (final g in existing) {
      if (g.isDefault) continue;
      if (g.memberId != null) existingByMemberId[g.memberId!] = g;
      existingByMemberId.putIfAbsent(g.board.target, () => g);
    }
    var customList = [
      for (final item in editable)
        if (item.isEditable)
          () {
            final prev = existingByMemberId[item.listId];
            final gid = prev?.board.target ?? item.listId;
            final usesDesktop = prev?.board.usesDesktop ?? true;
            final prefix = usesDesktop ? 'desktop' : 'mobile';
            final source =
                usesDesktop ? HomeSource.desktopGroup : HomeSource.mobileGroup;
            return FollowGroup(
              HomeBoard('$prefix-group:$gid', item.name, source, gid),
              isDefault: false,
              memberId: item.listId,
            );
          }(),
    ];
    if (preferredCustomOrder != null && preferredCustomOrder.isNotEmpty) {
      final orderIndex = {
        for (var i = 0; i < preferredCustomOrder.length; i++)
          preferredCustomOrder[i]: i,
      };
      customList.sort((a, b) {
        final ia = orderIndex[a.memberId ?? a.board.target];
        final ib = orderIndex[b.memberId ?? b.board.target];
        if (ia != null && ib != null) return ia.compareTo(ib);
        if (ia != null) return -1;
        if (ib != null) return 1;
        return 0;
      });
    }
    final updated =
        List<FollowGroup>.unmodifiable([...defaults, ...customList]);
    _groups = updated;
    _failed = false;
    notifyListeners();
    final revision = _revision;
    await _persistGroupsCache(opened, updated,
        () => owner == opened && !_disposed && revision == _revision);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
