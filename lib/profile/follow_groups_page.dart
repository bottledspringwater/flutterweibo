import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/home_boards.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/reading_store.dart';
import '../ui/app_theme_data.dart' show appInputRadius;
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import 'follow_group_editor.dart';
import 'follow_groups.dart';
import 'groups_page/follow_group_members_page.dart';
import 'groups_page/follow_group_timeline.dart';
import 'groups_page/group_account_view.dart';

export 'groups_page/follow_group_members_page.dart' show FollowGroupMembersPage;

class FollowGroupsPage extends StatefulWidget {
  const FollowGroupsPage({
    super.key,
    required this.groups,
    this.uid,
    this.readingStore,
    this.timelineRefreshPageLimit = 1,
    this.detailApi,
  });

  final FollowGroups groups;
  final String? uid;
  final ReadingStore? readingStore;
  final int timelineRefreshPageLimit;
  final PostDetailApi? detailApi;

  @override
  State<FollowGroupsPage> createState() => _FollowGroupsPageState();
}

class _FollowGroupsPageState extends State<FollowGroupsPage> {
  late final _uid = widget.uid ?? widget.groups.owner?.$1;

  @override
  Widget build(BuildContext context) {
    final title = AppLocalizations.of(context)!.followGroupsTitle;
    return GroupAccountView(
      groups: widget.groups,
      uid: _uid,
      title: title,
      builder: (owner) => _FollowGroupsList(
        key: ValueKey(owner),
        groups: widget.groups,
        owner: owner,
        readingStore: widget.readingStore,
        timelineRefreshPageLimit: widget.timelineRefreshPageLimit,
        detailApi: widget.detailApi,
      ),
    );
  }
}

class _FollowGroupsList extends StatefulWidget {
  const _FollowGroupsList({
    super.key,
    required this.groups,
    required this.owner,
    this.readingStore,
    this.timelineRefreshPageLimit = 1,
    this.detailApi,
  });

  final FollowGroups groups;
  final FollowGroupsOwner owner;
  final ReadingStore? readingStore;
  final int timelineRefreshPageLimit;
  final PostDetailApi? detailApi;

  @override
  State<_FollowGroupsList> createState() => _FollowGroupsListState();
}

class _FollowGroupsListState extends State<_FollowGroupsList> {
  bool _reordering = false;
  bool _busy = false;
  List<EditableFollowGroup> _reorderItems = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.groups.owner == widget.owner) {
        widget.groups.refresh();
      }
    });
  }

  void _open(FollowGroup group, {required bool members}) {
    final groups = widget.groups, owner = widget.owner;
    if (groups.owner != owner) return;
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => members
          ? FollowGroupMembersPage(groups: groups, group: group, owner: owner)
          : FollowGroupTimeline(
              groups: groups,
              group: group,
              owner: owner,
              readingStore: widget.readingStore,
              timelineRefreshPageLimit: widget.timelineRefreshPageLimit,
              detailApi: widget.detailApi,
            ),
    ));
  }

  Future<void> _createGroup() async {
    if (_busy || widget.groups.owner != widget.owner) return;
    final opened = widget.owner;
    setState(() => _busy = true);
    try {
      final input = await showFollowGroupNameDialog(context, editing: false);
      if (input == null || !mounted || widget.groups.owner != opened) return;
      await widget.groups.createGroup(
        opened,
        input.name,
        isPublic: input.isPublic,
      );
      if (!mounted) return;
      showAppToast(
        context,
        AppLocalizations.of(context)!.followGroupsCreated,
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openGroupActions(FollowGroup group) async {
    if (_busy || widget.groups.owner != widget.owner) return;
    final strings = AppLocalizations.of(context)!;
    final label = followGroupLabel(context, group);
    final action = await showAppActionSheet<String>(
      context,
      title: strings.followGroupsEdit,
      subtitle: label,
      actions: [
        AppSheetAction(
          value: 'rename',
          label: strings.followGroupsRename,
          icon: Icons.edit_outlined,
        ),
        AppSheetAction(
          value: 'members',
          label: strings.followGroupsViewMembers,
          icon: Icons.people_outline,
        ),
        AppSheetAction(
          value: 'delete',
          label: strings.followGroupsDelete,
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (!mounted || action == null || widget.groups.owner != widget.owner) {
      return;
    }
    switch (action) {
      case 'rename':
        await _renameGroup(group);
      case 'members':
        _open(group, members: true);
      case 'delete':
        await _deleteGroup(group);
    }
  }

  Future<void> _renameGroup(FollowGroup group) async {
    if (_busy || widget.groups.owner != widget.owner) return;
    final opened = widget.owner;
    var listId = group.memberId ?? group.board.target;
    var initialName = followGroupLabel(context, group);
    var initialPublic = false;
    setState(() => _busy = true);
    try {
      try {
        final editable = await widget.groups.fetchEditableGroups(opened);
        EditableFollowGroup? match;
        for (final item in editable) {
          if (item.listId == group.memberId ||
              item.listId == group.board.target ||
              item.name == group.board.label) {
            match = item;
            break;
          }
        }
        if (match != null) {
          listId = match.listId;
          initialName = match.name;
          initialPublic = match.isPublic;
        } else {
          listId = await widget.groups.resolveListId(opened, group);
        }
      } catch (_) {
        listId = await widget.groups.resolveListId(opened, group);
      }
      if (!mounted || widget.groups.owner != opened) return;
      final input = await showFollowGroupNameDialog(
        context,
        initialName: initialName,
        initialPublic: initialPublic,
        editing: true,
      );
      if (input == null || !mounted || widget.groups.owner != opened) return;
      await widget.groups.updateGroup(
        opened,
        listId,
        input.name,
        isPublic: input.isPublic,
      );
      if (!mounted) return;
      showAppToast(
        context,
        AppLocalizations.of(context)!.followGroupsUpdated,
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteGroup(FollowGroup group) async {
    if (_busy || widget.groups.owner != widget.owner) return;
    final opened = widget.owner;
    final strings = AppLocalizations.of(context)!;
    final label = followGroupLabel(context, group);
    final confirmed = await showAppConfirmDialog(
      context,
      title: strings.followGroupsDelete,
      message: strings.followGroupsDeleteConfirm(label),
      cancelLabel: ui(context, Copy.cancel),
      confirmLabel: strings.followGroupsDelete,
      destructive: true,
    );
    if (!confirmed || !mounted || widget.groups.owner != opened) return;
    setState(() => _busy = true);
    try {
      final listId = await widget.groups.resolveListId(opened, group);
      if (!mounted || widget.groups.owner != opened) return;
      await widget.groups.destroyGroup(opened, listId);
      if (!mounted) return;
      showAppToast(
        context,
        AppLocalizations.of(context)!.followGroupsDeleted,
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startReorder() async {
    if (_busy || widget.groups.owner != widget.owner) return;
    final opened = widget.owner;
    setState(() => _busy = true);
    try {
      final all = await widget.groups.fetchEditableGroups(opened);
      if (!mounted || widget.groups.owner != opened) return;
      final editable = [
        for (final g in all)
          if (g.isEditable) g,
      ];
      if (editable.length < 2) return;
      setState(() {
        _reorderItems = editable;
        _reordering = true;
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveReorder() async {
    if (_busy || widget.groups.owner != widget.owner) return;
    final opened = widget.owner;
    setState(() => _busy = true);
    try {
      await widget.groups.updateGroupOrder(
        opened,
        [for (final item in _reorderItems) item.listId],
      );
      if (!mounted) return;
      setState(() {
        _reordering = false;
        _reorderItems = const [];
      });
      showAppToast(
        context,
        AppLocalizations.of(context)!.followGroupsReorderSaved,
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
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final directory = widget.groups;
    if (_reordering) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: ui(context, Copy.cancel),
            onPressed: _busy
                ? null
                : () => setState(() {
                      _reordering = false;
                      _reorderItems = const [];
                    }),
            icon: const Icon(Icons.close),
          ),
          title: Text(strings.followGroupsReorder),
          actions: [
            TextButton(
              key: const ValueKey('follow-groups-reorder-save'),
              onPressed: _busy ? null : _saveReorder,
              child: Text(strings.saveChanges),
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                strings.followGroupsReorderHint,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            Expanded(
              child: ReorderableListView(
                padding: EdgeInsets.fromLTRB(
                    16, 4, 16, 16 + MediaQuery.paddingOf(context).bottom),
                buildDefaultDragHandles: false,
                onReorderStart: (_) => unawaited(AppHaptics.medium(context)),
                onReorderItem: (from, to) {
                  if (from == to ||
                      from < 0 ||
                      from >= _reorderItems.length ||
                      to < 0 ||
                      to >= _reorderItems.length) {
                    return;
                  }
                  unawaited(AppHaptics.medium(context));
                  setState(() {
                    final moved = _reorderItems.removeAt(from);
                    _reorderItems.insert(to, moved);
                  });
                },
                children: [
                  for (final (index, item) in _reorderItems.indexed)
                    Padding(
                      key: ValueKey('follow-group-reorder-${item.listId}'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: colors.surfaceContainer,
                        borderRadius: BorderRadius.circular(appInputRadius),
                        child: Padding(
                          padding:
                              const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: SafeEmojiText(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyLarge,
                                ),
                              ),
                              if (item.isPublic) ...[
                                const SizedBox(width: 8),
                                AppBadge(
                                    label: strings.followGroupsPublicBadge),
                              ],
                              ReorderableDragStartListener(
                                index: index,
                                child: SizedBox(
                                  width: 44,
                                  height: 48,
                                  child: Icon(Icons.drag_handle_rounded,
                                      color: colors.onSurfaceVariant),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final groups = directory.groups ?? const <FollowGroup>[];
    final customCount = groups.where((g) => !g.isDefault).length;

    List<Widget> rows(bool isDefault) => [
          for (final group in groups)
            if (group.isDefault == isDefault)
              AppRow(
                title: followGroupLabel(context, group),
                onTap: () => _open(group, members: false),
                trailing: directory.canEdit && !isDefault
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () => _open(group, members: true),
                            child: Text(strings.followGroupsViewMembers),
                          ),
                          IconButton(
                            key: ValueKey(
                                'follow-group-more-${group.board.target}'),
                            tooltip: strings.followGroupsManage,
                            onPressed:
                                _busy ? null : () => _openGroupActions(group),
                            icon: const Icon(Icons.more_horiz),
                          ),
                        ],
                      )
                    : TextButton(
                        onPressed: () => _open(group, members: true),
                        child: Text(strings.followGroupsViewMembers),
                      ),
              ),
        ];

    final defaults = rows(true), custom = rows(false);
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.followGroupsTitle),
        actions: [
          if (directory.canEdit) ...[
            IconButton(
              key: const ValueKey('follow-groups-create'),
              tooltip: strings.followGroupsCreate,
              onPressed: _busy ? null : _createGroup,
              icon: const Icon(Icons.add),
            ),
            if (customCount >= 2)
              IconButton(
                key: const ValueKey('follow-groups-reorder'),
                tooltip: strings.followGroupsReorder,
                onPressed: _busy ? null : _startReorder,
                icon: const Icon(Icons.swap_vert_rounded),
              ),
          ],
          IconButton(
            tooltip: strings.refresh,
            onPressed: directory.loading ? null : directory.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: AppRefreshIndicator(
        onRefresh: directory.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
              16, 12, 16, 16 + MediaQuery.paddingOf(context).bottom),
          children: [
            if (defaults.isNotEmpty)
              AppSection(
                  title: strings.followGroupsDefault, children: defaults),
            if (defaults.isNotEmpty && custom.isNotEmpty)
              const SizedBox(height: 16),
            if (custom.isNotEmpty)
              AppSection(title: strings.followGroupsCustom, children: custom),
            if (directory.failed ||
                (groups.isEmpty &&
                    (directory.loading || directory.groups != null)))
              PaginationFooter(
                loading: directory.loading,
                hasMore: false,
                error: directory.failed ? Copy.unableToLoadTryAgain : null,
                onLoadMore: directory.refresh,
                onRetry: directory.refresh,
                endLabel: strings.followGroupsEmpty,
              ),
          ],
        ),
      ),
    );
  }
}
