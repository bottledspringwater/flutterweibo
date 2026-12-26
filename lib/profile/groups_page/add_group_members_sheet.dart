import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../identity/user_name.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../follow_groups.dart';
import 'follow_group_errors.dart';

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
  final _search = EmojiSafeTextEditingController();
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
            child: AppSearchField(
                controller: _search,
                onChanged: (value) => setState(() => _query = value),
                hintText: strings.followGroupsSearchFollowingHint,
                clearTooltip: strings.clear),
          ),
          if (_inlineError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: AppInlineBanner(
                  message: _inlineError!, tone: AppInlineBannerTone.error),
            ),
          Expanded(
            child: AutoPagination(
              enabled: !_loading && _error == null && _hasMore,
              progress: _nextPage,
              onLoadMore: _load,
              child: ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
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
                  return AppRow(
                    padding: const EdgeInsets.symmetric(
                        horizontal: appPageGutter, vertical: 8),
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
                    titleWidget: UserName(
                      name: member.name,
                      identity: member.identity,
                    ),
                    subtitleWidget: member.bio.isEmpty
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
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                      foregroundColor: colors.onSurfaceVariant),
                  child: Text(ui(context, Copy.cancel)),
                ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('follow-group-add-submit'),
                  onPressed: _saving || _selectedUids.isEmpty ? null : _submit,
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
