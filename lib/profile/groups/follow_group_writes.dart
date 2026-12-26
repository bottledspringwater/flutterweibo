import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../../session/app_mutation_bus.dart';
import '../profile_api.dart';
import '../subscription_feed.dart';
import 'follow_group_host.dart';
import 'follow_group_models.dart';
import 'follow_group_parsing.dart';
import 'follow_group_reads.dart';

/// Authenticated mutations (groups, membership, special follow) for
/// [FollowGroups]; every write is guarded against account switches.
class FollowGroupWrites {
  const FollowGroupWrites(this._host, this._reads);

  final FollowGroupsHost _host;
  final FollowGroupReads _reads;

  Future<void> _verifyWriteOwner(FollowGroupsOwner opened) async {
    if (_host.owner() != opened ||
        !_host.hasDesktopCredential() ||
        _host.guardedPostJson == null) {
      throw const FollowGroupsSessionUnavailable();
    }
    final api = _host.api(opened);
    await _host.verifyDesktop(opened, api);
    if (_host.owner() != opened) {
      throw const FeedException(Copy.followGroupsAccountChanged);
    }
  }

  void _guardBeforeSend(FollowGroupsOwner opened) {
    if (_host.owner() != opened) {
      throw const FeedException(Copy.followGroupsAccountChanged);
    }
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
    final response = await _host.guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/createGroup'),
      {'name': trimmed, 'isOpen': isPublic},
      () => _guardBeforeSend(opened),
    );
    requireGroupWriteSuccess(response);
    final created = parseEditableGroup(response['data']);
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
    if (!isValidEditableGroupId(listId)) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    await _verifyWriteOwner(opened);
    final response = await _host.guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/updateGroup'),
      {'list_id': listId, 'name': trimmed, 'isOpen': isPublic},
      () => _guardBeforeSend(opened),
    );
    requireGroupWriteSuccess(response);
    _markGroupsDirty(opened);
    await _syncAfterGroupMutation(opened);
  }

  Future<void> destroyGroup(
    FollowGroupsOwner opened,
    String listId,
  ) async {
    if (!isValidEditableGroupId(listId)) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    await _verifyWriteOwner(opened);
    final response = await _host.guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/destroyGroup'),
      {'list_id': listId},
      () => _guardBeforeSend(opened),
    );
    requireGroupWriteSuccess(response);
    _markGroupsDirty(opened);
    await _syncAfterGroupMutation(opened);
  }

  Future<void> updateGroupOrder(
    FollowGroupsOwner opened,
    List<String> orderedCustomListIds,
  ) async {
    await _verifyWriteOwner(opened);
    final currentGroups = await _reads.fetchEditableGroups(opened);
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
    final response = await _host.guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/updateGroupOrder'),
      {'list_ids': allIds.join(',')},
      () => _guardBeforeSend(opened),
    );
    requireGroupWriteSuccess(response);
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
        if (isPositiveNumericId(u) && u != opened.$1) u,
    ];
    if (validUids.isEmpty) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    final cleanTargetIds = [
      for (final id in listIds)
        if (isValidEditableGroupId(id)) id,
    ];
    final cleanOriginIds = [
      for (final id in originListIds)
        if (isValidEditableGroupId(id)) id,
    ];
    await _verifyWriteOwner(opened);
    final response = await _host.guardedPostJson!(
      Uri.https('weibo.com', '/ajax/profile/setGroup'),
      {
        'uids': validUids.join(','),
        'list_ids': cleanTargetIds.join(','),
        'list_name': '',
        'origin_list_ids': cleanOriginIds.join(','),
      },
      () => _guardBeforeSend(opened),
    );
    requireGroupWriteSuccess(response, requireDataResult: true);
    _markGroupsDirty(opened);
    await _syncAfterGroupMutation(opened);
  }

  Future<void> addMembersToGroup(
    FollowGroupsOwner opened,
    String listId,
    List<String> uids,
  ) async {
    if (!isValidEditableGroupId(listId)) {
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
    if (!isValidEditableGroupId(listId)) {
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
        if (isPositiveNumericId(u) && u != opened.$1) u,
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
          final response = await _host.guardedPostJson!(
            Uri.https('weibo.com', '/ajax/profile/setGroup'),
            {
              'uids': chunk.join(','),
              'list_ids': listIds.join(','),
              'list_name': '',
              'origin_list_ids': originListIds.join(','),
            },
            () => _guardBeforeSend(opened),
          );
          requireGroupWriteSuccess(response, requireDataResult: true);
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
    if (!isPositiveNumericId(targetUid) || targetUid == opened.$1) {
      throw const FeedException(Copy.unableToReadUserDetails);
    }
    if (_host.owner() != opened ||
        !_host.hasDesktopCredential() ||
        _host.guardedPostForm == null) {
      throw const FollowGroupsSessionUnavailable();
    }
    final api = _host.api(opened);
    await _host.verifyDesktop(opened, api);
    final response = await _host.guardedPostForm!(
      Uri.https(
        'weibo.com',
        enabled
            ? '/ajax/friendships/specialAdd'
            : '/ajax/friendships/specialDestory',
      ),
      {'touid': targetUid},
      () => _guardBeforeSend(opened),
    );
    requireGroupWriteSuccess(response);
    if (weiboFlag(response['result']) != true) {
      throw const FeedException(Copy.followGroupsActionFailed);
    }
    _markGroupsDirty(opened);
    if (_host.owner() == opened && !_host.isDisposed()) {
      _host.invalidateDirectory?.call();
      _host.onGroupsChanged?.call();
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
    if (_host.owner() != opened || _host.isDisposed()) return;
    _host.invalidateDirectory?.call();
    try {
      await _host.applyGroupMutation(opened, preferredCustomOrder);
    } catch (_) {
      // Keep mutation success even if background directory refresh fails transiently.
    }
    if (_host.owner() == opened && !_host.isDisposed()) {
      _host.onGroupsChanged?.call();
    }
  }
}
