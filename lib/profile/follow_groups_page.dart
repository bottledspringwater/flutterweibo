import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_controller.dart';
import '../feed/home_boards.dart';
import '../feed/feed_list.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../reading/cached_image.dart';
import '../reading/reading_store.dart';
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import 'follow_group_editor.dart';
import 'follow_groups.dart';
import 'profile_page.dart';

String _groupLabel(BuildContext context, FollowGroup group) =>
    group.isDefault ? ui(context, group.board.label) : group.board.label;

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
    return _GroupAccountView(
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
          : _FollowGroupTimeline(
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
    final label = _groupLabel(context, group);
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
    var initialName = _groupLabel(context, group);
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
    final label = _groupLabel(context, group);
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
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                              16, 4, 4, 4),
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
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: colors.secondaryContainer,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    strings.followGroupsPublicBadge,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSecondaryContainer,
                                    ),
                                  ),
                                ),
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
                title: _groupLabel(context, group),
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

class _GroupAccountView extends StatefulWidget {
  const _GroupAccountView({
    required this.groups,
    required this.uid,
    required this.title,
    required this.builder,
  });

  final FollowGroups groups;
  final String? uid;
  final String title;
  final Widget Function(FollowGroupsOwner) builder;

  @override
  State<_GroupAccountView> createState() => _GroupAccountViewState();
}

class _GroupAccountViewState extends State<_GroupAccountView> {
  bool _invalidated = false;

  @override
  void initState() {
    super.initState();
    widget.groups.addListener(_accountChanged);
  }

  void _accountChanged() {
    if (widget.groups.owner?.$1 != widget.uid) _invalidated = true;
    setState(() {});
  }

  @override
  void dispose() {
    widget.groups.removeListener(_accountChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final owner = widget.groups.owner;
    if (!_invalidated && owner != null && owner.$1 == widget.uid) {
      return widget.builder(owner);
    }
    return Scaffold(
      appBar: AppBar(title: SafeEmojiText(widget.title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            AppLocalizations.of(context)!.followGroupsAccountChanged,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

class _FollowGroupTimeline extends StatelessWidget {
  const _FollowGroupTimeline({
    required this.groups,
    required this.group,
    required this.owner,
    this.readingStore,
    this.timelineRefreshPageLimit = 1,
    this.detailApi,
  });

  final FollowGroups groups;
  final FollowGroup group;
  final FollowGroupsOwner owner;
  final ReadingStore? readingStore;
  final int timelineRefreshPageLimit;
  final PostDetailApi? detailApi;

  @override
  Widget build(BuildContext context) => _GroupAccountView(
        groups: groups,
        uid: owner.$1,
        title: _groupLabel(context, group),
        builder: (owner) => _TimelineBody(
          key: ValueKey(owner),
          groups: groups,
          owner: owner,
          group: group,
          readingStore: readingStore,
          timelineRefreshPageLimit: timelineRefreshPageLimit,
          detailApi: detailApi,
        ),
      );
}

class _TimelineBody extends StatefulWidget {
  const _TimelineBody({
    super.key,
    required this.groups,
    required this.owner,
    required this.group,
    this.readingStore,
    this.timelineRefreshPageLimit = 1,
    this.detailApi,
  });

  final FollowGroups groups;
  final FollowGroupsOwner owner;
  final FollowGroup group;
  final ReadingStore? readingStore;
  final int timelineRefreshPageLimit;
  final PostDetailApi? detailApi;

  @override
  State<_TimelineBody> createState() => _TimelineBodyState();
}

class _TimelineBodyState extends State<_TimelineBody> {
  final _scroll = ScrollController();
  late final _feed = FeedController(
      readingStore: widget.readingStore,
      readingKey: widget.group.board.key,
      load: (cursor) =>
          widget.groups.timeline(widget.owner, widget.group, cursor))
    ..timelineRefreshPageLimit = widget.timelineRefreshPageLimit;

  @override
  void initState() {
    super.initState();
    unawaited(_initTimeline());
  }

  Future<void> _initTimeline() async {
    if (widget.readingStore != null) {
      await _feed.restoreTimeline(widget.owner.$1).catchError((Object _) {});
      if (!mounted) return;
    }
    await _feed.refresh();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StatusBarScrollToTop(
        controller: () => _scroll,
        child: Scaffold(
          appBar:
              AppBar(title: SafeEmojiText(_groupLabel(context, widget.group))),
          body: FeedList(
            scrollController: _scroll,
            controller: _feed,
            storageKey: 'follow-group:${widget.owner}:${widget.group.board.key}',
            hasSession: true,
            onOpenSession: _feed.refresh,
            detailApi: widget.detailApi ??
                PostDetailApi(
                    getJson: (uri) =>
                        widget.groups.readForOwner(widget.owner, uri)),
            showFullTextLink: true,
          ),
        ),
      );
}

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
    return _GroupAccountView(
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
        groupName: _groupLabel(context, widget.group),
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
      await widget.groups
          .removeMembersFromGroup(opened, listId, [member.uid]);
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
      builder: (_) => _GroupAccountView(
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
      appBar: AppBar(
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
              return ListTile(
                leading: CachedAvatar(
                  url: member.avatar,
                  child: const Icon(Icons.person_outline),
                ),
                title: UserName(name: member.name, identity: member.identity),
                subtitle: member.bio.isEmpty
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
                    : const Icon(Icons.chevron_right),
                onTap: () => _openProfile(member),
              );
            },
          ),
        ),
      ),
    );
  }
}
