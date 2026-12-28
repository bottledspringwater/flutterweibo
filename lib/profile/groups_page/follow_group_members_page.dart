import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../feed/home_boards.dart';
import '../../identity/user_name.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../follow_group_editor.dart';
import '../follow_groups.dart';
import '../profile_page.dart';

import 'group_account_view.dart';

class FollowGroupMembersPage extends StatelessWidget {
  const FollowGroupMembersPage(
      {super.key,
      required this.groups,
      required this.group,
      required this.owner});

  final FollowGroups groups;
  final FollowGroup group;
  final FollowGroupsOwner owner;

  @override
  Widget build(BuildContext context) {
    final title = AppLocalizations.of(context)!.followGroupsMembersTitle;
    return GroupAccountView(
      uid: owner.$1,
      groups: groups,
      title: title,
      builder: (owner) => _MembersList(
        key: ValueKey(owner),
        title: title,
        groups: groups,
        owner: owner,
        group: group,
      ),
    );
  }
}

class _MembersList extends StatefulWidget {
  const _MembersList(
      {super.key,
      required this.title,
      required this.groups,
      required this.owner,
      required this.group});

  final String title;
  final FollowGroups groups;
  final FollowGroupsOwner owner;
  final FollowGroup group;

  @override
  State<_MembersList> createState() => _MembersListState();
}

class _MembersListState extends State<_MembersList> {
  final _members = <String, FollowGroupMember>{};
  int _nextPage = 1;
  String? _listId;
  bool _loading = false, _hasMore = true, _mutating = false;
  Object? _error;

  bool get _canEditGroup => !widget.group.isDefault && widget.groups.canEdit;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _refresh() async {
    if (_loading || widget.groups.owner != widget.owner) return;
    _members.clear();
    _nextPage = 1;
    _hasMore = true;
    _error = null;
    await _load();
  }

  Future<String> _ensureListId() async {
    if (_listId case final id?) return id;
    final resolved =
        await widget.groups.resolveListId(widget.owner, widget.group);
    return _listId = resolved;
  }

  Future<void> _load() async {
    if (_loading || !_hasMore || widget.groups.owner != widget.owner) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.groups
          .members(widget.owner, widget.group, _nextPage, listId: _listId);
      if (!mounted || widget.groups.owner != widget.owner) return;
      final previousCount = _members.length;
      for (final member in result.members) {
        _members.putIfAbsent(member.uid, () => member);
      }
      _hasMore = result.hasMore && _members.length > previousCount;
      _listId = result.listId;
      _nextPage++;
    } catch (error) {
      if (mounted && widget.groups.owner == widget.owner) _error = error;
    } finally {
      if (mounted && widget.groups.owner == widget.owner) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _addMembers() async {
    if (_mutating || !_canEditGroup || widget.groups.owner != widget.owner) {
      return;
    }
    final opened = widget.owner;
    setState(() => _mutating = true);
    try {
      final listId = await _ensureListId();
      if (!mounted || widget.groups.owner != opened) return;
      final added = await showAddGroupMembersSheet(
        context,
        groups: widget.groups,
        owner: opened,
        listId: listId,
        groupName: followGroupLabel(context, widget.group),
        existingMemberUids: _members.keys.toSet(),
      );
      if (added == null ||
          added.isEmpty ||
          !mounted ||
          widget.groups.owner != opened) {
        return;
      }
      setState(() {
        for (final member in added) {
          _members.putIfAbsent(member.uid, () => member);
        }
      });
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          followGroupErrorMessage(context, error),
          tone: AppToastTone.error,
        );
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _openMemberActions(FollowGroupMember member) async {
    if (_mutating || !_canEditGroup || widget.groups.owner != widget.owner) {
      return;
    }
    final strings = AppLocalizations.of(context)!;
    final action = await showAppActionSheet<String>(
      context,
      title: member.name,
      actions: [
        AppSheetAction(
          value: 'setGroup',
          label: strings.followGroupsSetGroup,
          icon: Icons.folder_outlined,
        ),
        AppSheetAction(
          value: 'remove',
          label: strings.followGroupsRemoveMember,
          icon: Icons.person_remove_outlined,
          destructive: true,
        ),
      ],
    );
    if (!mounted || action == null || widget.groups.owner != widget.owner) {
      return;
    }
    switch (action) {
      case 'setGroup':
        await _editMemberGroups(member);
      case 'remove':
        await _removeMember(member);
    }
  }

  Future<void> _editMemberGroups(FollowGroupMember member) async {
    if (_mutating || widget.groups.owner != widget.owner) return;
    final opened = widget.owner;
    setState(() => _mutating = true);
    try {
      final listId = await _ensureListId();
      if (!mounted || widget.groups.owner != opened) return;
      final result = await showUserFollowGroupsSheet(
        context,
        groups: widget.groups,
        owner: opened,
        targetUid: member.uid,
        targetName: member.name,
      );
      if (!mounted || result == null || widget.groups.owner != opened) return;
      if (!result.memberListIds.contains(listId)) {
        setState(() => _members.remove(member.uid));
      }
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          followGroupErrorMessage(context, error),
          tone: AppToastTone.error,
        );
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _removeMember(FollowGroupMember member) async {
    if (_mutating || widget.groups.owner != widget.owner) return;
    final opened = widget.owner;
    final strings = AppLocalizations.of(context)!;
    final confirmed = await showAppConfirmDialog(
      context,
      title: strings.followGroupsRemoveMember,
      message: strings.followGroupsRemoveMemberConfirm(member.name),
      cancelLabel: ui(context, Copy.cancel),
      confirmLabel: strings.followGroupsRemoveMember,
      destructive: true,
    );
    if (!confirmed || !mounted || widget.groups.owner != opened) return;
    setState(() => _mutating = true);
    try {
      final listId = await _ensureListId();
      if (!mounted || widget.groups.owner != opened) return;
      await widget.groups.removeMembersFromGroup(opened, listId, [member.uid]);
      if (!mounted || widget.groups.owner != opened) return;
      setState(() => _members.remove(member.uid));
      showAppToast(
        context,
        AppLocalizations.of(context)!.followGroupsMemberRemoved,
        tone: AppToastTone.success,
      );
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          followGroupErrorMessage(context, error),
          tone: AppToastTone.error,
        );
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  void _openProfile(FollowGroupMember member) {
    if (widget.groups.owner != widget.owner) return;
    final groups = widget.groups, opened = widget.owner;
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => GroupAccountView(
        groups: groups,
        uid: opened.$1,
        title: member.name,
        builder: (owner) => ProfilePage(
          key: ValueKey(owner),
          uid: member.uid,
          initialName: member.name,
          initialAvatar: member.avatar,
          getJson: (uri) => groups.readForOwner(owner, uri),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final members = _members.values.toList();
    return Scaffold(
      appBar: AppPageBar(
        title: SafeEmojiText(widget.title),
        actions: [
          if (_canEditGroup)
            IconButton(
              key: const ValueKey('follow-group-add-members'),
              tooltip: strings.followGroupsAddMembers,
              onPressed: _mutating ? null : _addMembers,
              icon: const Icon(Icons.person_add_outlined),
            ),
        ],
      ),
      body: AppRefreshIndicator(
        onRefresh: _refresh,
        child: AutoPagination(
          enabled: !_loading && _error == null && _hasMore,
          progress: _nextPage,
          onLoadMore: _load,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(
                bottom: 12 + MediaQuery.paddingOf(context).bottom),
            itemCount: members.length + 1,
            itemBuilder: (context, index) {
              if (index == members.length) {
                return PaginationFooter(
                  loading: _loading,
                  hasMore: _hasMore,
                  error: switch (_error) {
                    null => null,
                    FollowGroupsSessionUnavailable() =>
                      strings.followGroupsMembersUnavailable,
                    _ => Copy.unableToLoadTryAgain,
                  },
                  onLoadMore: _load,
                  onRetry: _load,
                  endLabel: members.isEmpty
                      ? strings.followGroupsEmptyMembers
                      : Copy.youReAllCaughtUp,
                );
              }
              final member = members[index];
              return AppRow(
                padding: const EdgeInsets.symmetric(
                    horizontal: appPageGutter, vertical: 8),
                leading: CachedAvatar(
                  url: member.avatar,
                  child: const Icon(Icons.person_outline),
                ),
                titleWidget:
                    UserName(name: member.name, identity: member.identity),
                subtitleWidget: member.bio.isEmpty
                    ? null
                    : SafeEmojiText(member.bio,
                        maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: _canEditGroup
                    ? IconButton(
                        key: ValueKey('group-member-more-${member.uid}'),
                        tooltip: strings.followGroupsManage,
                        onPressed:
                            _mutating ? null : () => _openMemberActions(member),
                        icon: const Icon(Icons.more_horiz),
                      )
                    : null,
                onTap: () => _openProfile(member),
              );
            },
          ),
        ),
      ),
    );
  }
}
