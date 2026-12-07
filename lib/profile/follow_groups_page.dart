import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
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

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final directory = widget.groups;
    final groups = directory.groups ?? const <FollowGroup>[];

    List<Widget> rows(bool isDefault) => [
          for (final group in groups)
            if (group.isDefault == isDefault)
              AppRow(
                title: _groupLabel(context, group),
                onTap: () => _open(group, members: false),
                trailing: TextButton(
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
      appBar: AppBar(title: Text(widget.title)),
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
          appBar: AppBar(title: Text(_groupLabel(context, widget.group))),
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
  bool _loading = false, _hasMore = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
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
      appBar: AppBar(title: Text(widget.title)),
      body: AutoPagination(
        enabled: !_loading && _error == null && _hasMore,
        progress: _nextPage,
        onLoadMore: _load,
        child: ListView.builder(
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
                  : Text(member.bio,
                      maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openProfile(member),
            );
          },
        ),
      ),
    );
  }
}
