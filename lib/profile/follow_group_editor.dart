import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import 'follow_groups.dart';

/// Formats a follow-group read or write failure into concise user-facing text.
String followGroupErrorMessage(BuildContext context, Object error) {
  final strings = AppLocalizations.of(context)!;
  if (error is FollowGroupBatchPartialFailure) {
    return followGroupErrorMessage(context, error.cause);
  }
  return switch (error) {
    FollowGroupsSessionUnavailable() => strings.followGroupsMembersUnavailable,
    FeedException(:final displayMessage) => ui(context, displayMessage),
    _ => strings.followGroupsActionFailed,
  };
}

/// Prompts for a custom follow-group name (1..8 characters) and visibility.
Future<({String name, bool isPublic})?> showFollowGroupNameDialog(
  BuildContext context, {
  String? initialName,
  bool initialPublic = false,
  required bool editing,
}) =>
    showAppDialog<({String name, bool isPublic})>(
      context,
      builder: (_) => _FollowGroupNameDialog(
        initialName: initialName,
        initialPublic: initialPublic,
        editing: editing,
      ),
    );

class _FollowGroupNameDialog extends StatefulWidget {
  const _FollowGroupNameDialog({
    this.initialName,
    required this.initialPublic,
    required this.editing,
  });

  final String? initialName;
  final bool initialPublic;
  final bool editing;

  @override
  State<_FollowGroupNameDialog> createState() => _FollowGroupNameDialogState();
}

class _FollowGroupNameDialogState extends State<_FollowGroupNameDialog> {
  late final _controller =
      EmojiSafeTextEditingController(text: widget.initialName ?? '');
  late bool _isPublic = widget.initialPublic;
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validate(BuildContext context, String raw) {
    final strings = AppLocalizations.of(context)!;
    return switch (followGroupNameError(raw)) {
      null => null,
      FollowGroupNameError.empty => strings.followGroupsNameEmpty,
      FollowGroupNameError.tooLong => strings.followGroupsNameTooLong,
    };
  }

  void _submit() {
    final error = _validate(context, _controller.text);
    if (error != null) {
      setState(() => _errorText = error);
      return;
    }
    Navigator.of(context).pop((
      name: _controller.text.trim(),
      isPublic: _isPublic,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    return AppDialog(
      title: Text(
          widget.editing ? strings.followGroupsRename : strings.followGroupsCreate),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 8,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            textInputAction: TextInputAction.done,
            onChanged: (value) {
              if (_errorText != null || followGroupNameError(value) == FollowGroupNameError.tooLong) {
                setState(() => _errorText = _validate(context, value));
              }
            },
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: strings.followGroupsNameLabel,
              hintText: strings.followGroupsNameHint,
              errorText: _errorText,
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _isPublic,
            onChanged: (value) => setState(() => _isPublic = value),
            title: Text(strings.followGroupsPublicToggle),
            subtitle: Text(
              strings.followGroupsPublicHint,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(foregroundColor: colors.onSurfaceVariant),
          child: Text(ui(context, Copy.cancel)),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(strings.saveChanges),
        ),
      ],
    );
  }
}

/// Presents a bottom sheet to assign [targetUid] to custom groups and close-friends.
Future<({Set<String> memberListIds, bool? specialFollow, bool changed})?>
    showUserFollowGroupsSheet(
  BuildContext context, {
  required FollowGroups groups,
  required FollowGroupsOwner owner,
  required String targetUid,
  required String targetName,
}) async {
  // Membership committed by the sheet before a later step failed (e.g. groups
  // saved but special-follow failed). Reported even when the sheet is
  // dismissed so callers never keep stale membership.
  ({Set<String> memberListIds, bool? specialFollow, bool changed})? committed;
  final result = await showAppBottomSheet<
      ({Set<String> memberListIds, bool? specialFollow, bool changed})>(
    context,
    title: AppLocalizations.of(context)!.followGroupsSetGroup,
    subtitle: targetName,
    builder: (_) => _UserFollowGroupsSheet(
      groups: groups,
      owner: owner,
      targetUid: targetUid,
      onCommitted: (value) => committed = value,
    ),
  );
  if (result == null) return committed;
  if (result.changed && context.mounted) {
    showAppToast(
      context,
      AppLocalizations.of(context)!.followGroupsSaved,
      tone: AppToastTone.success,
    );
  }
  return result;
}

class _UserFollowGroupsSheet extends StatefulWidget {
  const _UserFollowGroupsSheet({
    required this.groups,
    required this.owner,
    required this.targetUid,
    this.onCommitted,
  });

  final FollowGroups groups;
  final FollowGroupsOwner owner;
  final String targetUid;
  final ValueChanged<
          ({Set<String> memberListIds, bool? specialFollow, bool changed})>?
      onCommitted;

  @override
  State<_UserFollowGroupsSheet> createState() => _UserFollowGroupsSheetState();
}

class _UserFollowGroupsSheetState extends State<_UserFollowGroupsSheet> {
  List<EditableFollowGroup> _groups = [];
  Set<String> _initialIds = {};
  Set<String> _selectedIds = {};
  bool? _initialSpecial;
  bool? _specialFollow;
  bool _loading = true;
  bool _saving = false;
  Object? _loadError;
  String? _inlineError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _inlineError = null;
    });
    try {
      final state =
          await widget.groups.loadUserGroups(widget.owner, widget.targetUid);
      if (!mounted) return;
      setState(() {
        _groups = List<EditableFollowGroup>.of(state.groups);
        _initialIds = Set<String>.of(state.memberListIds);
        _selectedIds = Set<String>.of(state.memberListIds);
        _initialSpecial = state.isSpecialFollow;
        _specialFollow = state.isSpecialFollow;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _loadError = error);
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _createGroup() async {
    if (_saving) return;
    final input = await showFollowGroupNameDialog(context, editing: false);
    if (input == null || !mounted) return;
    setState(() {
      _saving = true;
      _inlineError = null;
    });
    try {
      final created = await widget.groups.createGroup(
        widget.owner,
        input.name,
        isPublic: input.isPublic,
      );
      if (!mounted) return;
      setState(() {
        if (!_groups.any((g) => g.listId == created.listId)) {
          _groups = [..._groups, created];
        }
        _selectedIds.add(created.listId);
      });
    } catch (error) {
      if (mounted) {
        setState(() => _inlineError = followGroupErrorMessage(context, error));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  bool get _hasChanges =>
      !_sameSet(_selectedIds, _initialIds) ||
      (_specialFollow != null &&
          _initialSpecial != null &&
          _specialFollow != _initialSpecial);

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.every(b.contains);

  Future<void> _save() async {
    if (_saving || _loading) return;
    final groupsChanged = !_sameSet(_selectedIds, _initialIds);
    final specialChanged = _specialFollow != null &&
        _initialSpecial != null &&
        _specialFollow != _initialSpecial;
    if (!groupsChanged && !specialChanged) {
      Navigator.of(context).pop((
        memberListIds: Set<String>.unmodifiable(_selectedIds),
        specialFollow: _specialFollow,
        changed: false,
      ));
      return;
    }
    setState(() {
      _saving = true;
      _inlineError = null;
    });
    try {
      if (groupsChanged) {
        await widget.groups.setUserGroups(
          widget.owner,
          uids: [widget.targetUid],
          listIds: _selectedIds.toList(),
          originListIds: _initialIds.toList(),
        );
        _initialIds = Set<String>.of(_selectedIds);
        widget.onCommitted?.call((
          memberListIds: Set<String>.unmodifiable(_initialIds),
          specialFollow: _initialSpecial,
          changed: true,
        ));
      }
      if (specialChanged) {
        await widget.groups.setSpecialFollow(
          widget.owner,
          widget.targetUid,
          _specialFollow!,
        );
        _initialSpecial = _specialFollow;
        widget.onCommitted?.call((
          memberListIds: Set<String>.unmodifiable(_initialIds),
          specialFollow: _initialSpecial,
          changed: true,
        ));
      }
      if (!mounted) return;
      Navigator.of(context).pop((
        memberListIds: Set<String>.unmodifiable(_selectedIds),
        specialFollow: _specialFollow,
        changed: true,
      ));
    } catch (error) {
      if (mounted) {
        setState(() => _inlineError = followGroupErrorMessage(context, error));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_inlineError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Material(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline,
                          size: 18, color: colors.onErrorContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _inlineError!,
                          style: TextStyle(color: colors.onErrorContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_loadError != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    followGroupErrorMessage(context, _loadError!),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _load,
                    child: Text(ui(context, Copy.retry)),
                  ),
                ],
              ),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  if (_specialFollow != null &&
                      widget.groups.canEditSpecialFollow)
                    SwitchListTile.adaptive(
                      key: const ValueKey('follow-group-special-toggle'),
                      value: _specialFollow!,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _specialFollow = v),
                      secondary: const Icon(Icons.star_outline_rounded),
                      title: Text(strings.followGroupsSpecialFollow),
                    ),
                  if (_specialFollow != null &&
                      widget.groups.canEditSpecialFollow)
                    const Divider(height: 1),
                  if (_groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 24),
                      child: Text(
                        strings.followGroupsNoCustomYet,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                      ),
                    ),
                  for (final group in _groups)
                    CheckboxListTile(
                      key: ValueKey('follow-group-check-${group.listId}'),
                      value: _selectedIds.contains(group.listId),
                      onChanged: _saving
                          ? null
                          : (checked) {
                              setState(() {
                                if (checked == true) {
                                  _selectedIds.add(group.listId);
                                } else {
                                  _selectedIds.remove(group.listId);
                                }
                              });
                            },
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Row(
                        children: [
                          Flexible(
                            child: SafeEmojiText(
                              group.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (group.isPublic) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: colors.secondaryContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                strings.followGroupsPublicBadge,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: colors.onSecondaryContainer,
                                    ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      secondary: group.memberCount != null
                          ? Text(
                              '${group.memberCount}',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            )
                          : null,
                    ),
                ],
              ),
            ),
          if (!_loading && _loadError == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  TextButton.icon(
                    key: const ValueKey('follow-group-sheet-create'),
                    onPressed: _saving ? null : _createGroup,
                    icon: const Icon(Icons.add),
                    label: Text(strings.followGroupsCreate),
                  ),
                  const Spacer(),
                  FilledButton(
                    key: const ValueKey('follow-group-sheet-save'),
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            _hasChanges
                                ? strings.saveChanges
                                : strings.homeBoardsDone,
                          ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Presents a searchable, paginated sheet to batch-add followed accounts to [listId].
Future<List<FollowGroupMember>?> showAddGroupMembersSheet(
  BuildContext context, {
  required FollowGroups groups,
  required FollowGroupsOwner owner,
  required String listId,
  required String groupName,
  required Set<String> existingMemberUids,
}) async {
  // Members committed by earlier chunks of a partially failed batch. Returned
  // even when the sheet is cancelled/dismissed so the caller stays in sync.
  final committed = <String, FollowGroupMember>{};
  final added = await showAppBottomSheet<List<FollowGroupMember>>(
    context,
    title: AppLocalizations.of(context)!.followGroupsAddMembers,
    subtitle: groupName,
    builder: (_) => _AddGroupMembersSheet(
      groups: groups,
      owner: owner,
      listId: listId,
      existingMemberUids: existingMemberUids,
      onCommitted: (members) {
        for (final member in members) {
          committed[member.uid] = member;
        }
      },
    ),
  );
  if (added == null) {
    return committed.isEmpty ? null : List.unmodifiable(committed.values);
  }
  if (added.isNotEmpty && context.mounted) {
    showAppToast(
      context,
      AppLocalizations.of(context)!.followGroupsMembersAdded,
      tone: AppToastTone.success,
    );
  }
  return added;
}

class _AddGroupMembersSheet extends StatefulWidget {
  const _AddGroupMembersSheet({
    required this.groups,
    required this.owner,
    required this.listId,
    required this.existingMemberUids,
    this.onCommitted,
  });

  final FollowGroups groups;
  final FollowGroupsOwner owner;
  final String listId;
  final Set<String> existingMemberUids;
  final ValueChanged<List<FollowGroupMember>>? onCommitted;

  @override
  State<_AddGroupMembersSheet> createState() => _AddGroupMembersSheetState();
}

class _AddGroupMembersSheetState extends State<_AddGroupMembersSheet> {
  final _search = TextEditingController();
  final _loaded = <String, FollowGroupMember>{};
  final _selectedUids = <String>{};
  final _committedUids = <String>{};
  int _nextPage = 1;
  bool _loading = false;
  bool _hasMore = true;
  bool _saving = false;
  Object? _error;
  String? _inlineError;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || !_hasMore || widget.groups.owner != widget.owner) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page =
          await widget.groups.allFollowingMembers(widget.owner, _nextPage);
      if (!mounted || widget.groups.owner != widget.owner) return;
      final before = _loaded.length;
      for (final member in page.members) {
        _loaded.putIfAbsent(member.uid, () => member);
      }
      _hasMore = page.hasMore && _loaded.length > before;
      _nextPage++;
    } catch (error) {
      if (mounted && widget.groups.owner == widget.owner) {
        _error = error;
      }
    } finally {
      if (mounted && widget.groups.owner == widget.owner) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _submit() async {
    if (_saving || _selectedUids.isEmpty) return;
    setState(() {
      _saving = true;
      _inlineError = null;
    });
    try {
      final uids = _selectedUids.toList();
      await widget.groups.addMembersToGroup(widget.owner, widget.listId, uids);
      _recordCommitted(uids);
      if (!mounted) return;
      Navigator.of(context).pop([
        for (final uid in _committedUids)
          if (_loaded[uid] case final member?) member,
      ]);
    } catch (error) {
      if (error is FollowGroupBatchPartialFailure) {
        _recordCommitted(error.committedUids);
      }
      if (mounted) {
        setState(() => _inlineError = followGroupErrorMessage(context, error));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _recordCommitted(Iterable<String> uids) {
    final fresh = [
      for (final uid in uids)
        if (_committedUids.add(uid)) uid,
    ];
    _selectedUids.removeAll(fresh);
    if (fresh.isEmpty) return;
    widget.onCommitted?.call([
      for (final uid in fresh)
        if (_loaded[uid] case final member?) member,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final q = _query.trim().toLowerCase();
    final filtered = [
      for (final member in _loaded.values)
        if (q.isEmpty ||
            member.name.toLowerCase().contains(q) ||
            member.bio.toLowerCase().contains(q))
          member,
    ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.78,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _search,
              textAlignVertical: TextAlignVertical.center,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: strings.followGroupsSearchFollowingHint,
                isDense: true,
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
            ),
          ),
          if (_inlineError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Material(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline,
                          size: 18, color: colors.onErrorContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _inlineError!,
                          style: TextStyle(color: colors.onErrorContainer),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: AutoPagination(
              enabled: !_loading && _error == null && _hasMore,
              progress: _nextPage,
              onLoadMore: _load,
              child: ListView.builder(
                itemCount: filtered.length + 1,
                itemBuilder: (context, index) {
                  if (index == filtered.length) {
                    return PaginationFooter(
                      loading: _loading,
                      hasMore: _hasMore,
                      error: _error == null
                          ? null
                          : followGroupErrorMessage(context, _error!),
                      onLoadMore: _load,
                      onRetry: _load,
                      endLabel: _loaded.isEmpty
                          ? strings.followGroupsEmptyMembers
                          : Copy.youReAllCaughtUp,
                    );
                  }
                  final member = filtered[index];
                  final alreadyIn =
                      widget.existingMemberUids.contains(member.uid) ||
                          _committedUids.contains(member.uid);
                  final checked =
                      alreadyIn || _selectedUids.contains(member.uid);
                  return ListTile(
                    key: ValueKey('add-member-row-${member.uid}'),
                    onTap: alreadyIn || _saving
                        ? null
                        : () {
                            setState(() {
                              if (checked) {
                                _selectedUids.remove(member.uid);
                              } else {
                                _selectedUids.add(member.uid);
                              }
                            });
                          },
                    leading: CachedAvatar(
                      url: member.avatar,
                      child: const Icon(Icons.person_outline),
                    ),
                    title: UserName(
                      name: member.name,
                      identity: member.identity,
                    ),
                    subtitle: member.bio.isEmpty
                        ? null
                        : SafeEmojiText(
                            member.bio,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (alreadyIn)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Text(
                              strings.followGroupsAlreadyInGroup,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ),
                        Checkbox(
                          value: checked,
                          onChanged: alreadyIn || _saving
                              ? null
                              : (value) {
                                  setState(() {
                                    if (value == true) {
                                      _selectedUids.add(member.uid);
                                    } else {
                                      _selectedUids.remove(member.uid);
                                    }
                                  });
                                },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                TextButton(
                  onPressed:
                      _saving ? null : () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                      foregroundColor: colors.onSurfaceVariant),
                  child: Text(ui(context, Copy.cancel)),
                ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('follow-group-add-submit'),
                  onPressed:
                      _saving || _selectedUids.isEmpty ? null : _submit,
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(strings
                          .followGroupsAddMembersAction(_selectedUids.length)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
