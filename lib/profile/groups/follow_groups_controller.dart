import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../feed/feed_data.dart';
import '../../feed/home_boards.dart';
import '../../l10n/copy.dart';
import '../../settings/app_preferences_store.dart';
import 'follow_group_host.dart';
import 'follow_group_models.dart';
import 'follow_group_parsing.dart';
import 'follow_group_reads.dart';
import 'follow_group_writes.dart';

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
  final FollowGroupsPostJson? guardedPostJson;
  final FollowGroupsPostForm? guardedPostForm;
  final VoidCallback? onGroupsChanged;
  final VoidCallback? invalidateDirectory;
  final FlutterSecureStorage? _storage;

  late final FollowGroupsHost _host = FollowGroupsHost(
    owner: () => owner,
    isDisposed: () => _disposed,
    hasDesktopCredential: hasDesktopCredential,
    readForOwner: readForOwner,
    verifyDesktop: _verifyDesktop,
    applyGroupMutation: _applyGroupMutation,
    guardedPostJson: guardedPostJson,
    guardedPostForm: guardedPostForm,
    invalidateDirectory: invalidateDirectory,
    onGroupsChanged: onGroupsChanged,
  );
  late final FollowGroupReads _reads = FollowGroupReads(_host);
  late final FollowGroupWrites _writes = FollowGroupWrites(_host, _reads);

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
              .map(cachedFollowGroup)
              .nonNulls
              .where(isPeopleGroup));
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
          if (isPeopleGroup(group)) group.board.key: group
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

  Future<String> resolveListId(FollowGroupsOwner opened, FollowGroup group) =>
      _reads.memberListId(opened, group);

  Future<FollowGroupMemberPage> members(
          FollowGroupsOwner opened, FollowGroup group, int page,
          {String? listId}) =>
      _reads.members(opened, group, page, listId: listId);

  /// Fetches the authenticated account's full following list page-by-page.
  Future<FollowGroupMemberPage> allFollowingMembers(
          FollowGroupsOwner opened, int page) =>
      _reads.allFollowingMembers(opened, page);

  Future<List<EditableFollowGroup>> fetchEditableGroups(
    FollowGroupsOwner opened, {
    String? targetUid,
  }) =>
      _reads.fetchEditableGroups(opened, targetUid: targetUid);

  /// Loads editable custom groups, current membership, and optional special-follow state.
  Future<UserFollowGroupsState> loadUserGroups(
          FollowGroupsOwner opened, String targetUid) =>
      _reads.loadUserGroups(opened, targetUid);

  Future<EditableFollowGroup> createGroup(
    FollowGroupsOwner opened,
    String name, {
    bool isPublic = false,
  }) =>
      _writes.createGroup(opened, name, isPublic: isPublic);

  Future<void> updateGroup(
    FollowGroupsOwner opened,
    String listId,
    String name, {
    bool isPublic = false,
  }) =>
      _writes.updateGroup(opened, listId, name, isPublic: isPublic);

  Future<void> destroyGroup(FollowGroupsOwner opened, String listId) =>
      _writes.destroyGroup(opened, listId);

  Future<void> updateGroupOrder(
          FollowGroupsOwner opened, List<String> orderedCustomListIds) =>
      _writes.updateGroupOrder(opened, orderedCustomListIds);

  Future<void> setUserGroups(
    FollowGroupsOwner opened, {
    required List<String> uids,
    required List<String> listIds,
    required List<String> originListIds,
  }) =>
      _writes.setUserGroups(opened,
          uids: uids, listIds: listIds, originListIds: originListIds);

  Future<void> addMembersToGroup(
          FollowGroupsOwner opened, String listId, List<String> uids) =>
      _writes.addMembersToGroup(opened, listId, uids);

  Future<void> removeMembersFromGroup(
          FollowGroupsOwner opened, String listId, List<String> uids) =>
      _writes.removeMembersFromGroup(opened, listId, uids);

  Future<void> setSpecialFollow(
          FollowGroupsOwner opened, String targetUid, bool enabled) =>
      _writes.setSpecialFollow(opened, targetUid, enabled);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
