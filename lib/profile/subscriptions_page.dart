import '../reading/cached_image.dart';
import '../reading/reading_store.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import 'dart:async';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../navigation/tab_page_controller.dart';
import '../widgets/auto_pagination.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import '../feed/post_card.dart';
import '../identity/user_identity.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../search/search_api.dart';
import '../session/app_mutation_bus.dart';
import 'subscriptions_api.dart';
import 'subscription_store.dart';
import 'subscription_feed.dart';
import '../ui/app_ui.dart';

export 'subscriptions_api.dart' show SubscriptionsApi, SubscriptionUser;

class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage(
      {super.key,
      required this.api,
      this.embedded = false,
      this.scrollController,
      this.topContentInset = 0,
      this.bottomContentInset = 0,
      this.tabController,
      this.isCurrentSession,
      this.store,
      this.reading,
      this.detailApi,
      this.autoRefreshOnInit = true});
  final SubscriptionsApi api;
  final bool embedded;
  final ScrollController? scrollController;
  final double topContentInset, bottomContentInset;
  final TabPageController? tabController;
  final bool Function()? isCurrentSession;
  final SubscriptionStore? store;
  final ReadingStore? reading;
  final PostDetailApi? detailApi;
  final bool autoRefreshOnInit;
  @override
  State<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends State<SubscriptionsPage> {
  static const _revisitRefreshInterval = Duration(minutes: 5);
  DateTime? _lastSyncedAt;
  bool _wasVisible = false, _didInitialMount = false;
  String get _scope => 'subscriptions:${widget.api.uid}';

  late final _store = widget.store ?? SubscriptionStore(uid: widget.api.uid);
  // The parent keys the page by account and both session generations.
  late final _sourceApi = widget.api;
  bool _revalidateSpecial = true;
  late final _feed = SubscriptionFeedController(
      loadUser: (uid, cursor) => widget.api.authorPosts(uid, cursor),
      loadSpecial: (cursor) =>
          _sourceApi.specialPosts(cursor, revalidate: _revalidateSpecial));
  final _feedScroll = ScrollController(), _accountScroll = ScrollController();
  ScrollController get _timelineScroll =>
      widget.scrollController ?? _feedScroll;
  ScrollController get _managementScroll =>
      widget.scrollController ?? _accountScroll;
  ScrollController get _activeScroll =>
      _managing ? _managementScroll : _timelineScroll;

  EdgeInsets? get _listPadding => widget.embedded
      ? EdgeInsets.only(
          top: widget.topContentInset, bottom: widget.bottomContentInset)
      : null;

  final _search = EmojiSafeTextEditingController();
  final _searchFocus = FocusNode();
  final _following = <String, SubscriptionUser>{},
      _results = <String, SubscriptionUser>{};
  // An observation applies until the shared selection snapshot changes.
  final _latestIdentities =
      <String, ({UserIdentity identity, UserIdentity? saved})>{};
  List<String> _feedUserIds = const [];
  bool? _feedIncludesSpecial;
  bool _initializing = true, _managing = false, _feedStale = true;
  Future<void>? _activeFeedRefresh;
  bool _indicatorRefreshing = false;
  bool _accountsLoading = false,
      _accountsAttempted = false,
      _accountsMore = true,
      _retryReset = true;
  String? _followCursor, _savingId;
  int _accountPage = 1, _request = 0;
  Object? _accountError, _initialError;
  Timer? _debounce;
  String get _query => _search.text.trim();
  bool get _isCurrent => mounted && widget.isCurrentSession?.call() != false;

  void _bindTab() => widget.tabController?.attach(this,
      refresh: () =>
          _managing ? _loadAccounts(reset: true) : _refreshTimeline(),
      scroll: () => _activeScroll);

  Future<void> _runFeedRefresh() async {
    if (!_isCurrent) return;
    if (_activeFeedRefresh case final active?) return active;
    if (_feed.loading) return;
    final completion = Completer<void>();
    final refresh = completion.future;
    _activeFeedRefresh = refresh;
    completion.complete(_refreshFeed());
    try {
      await refresh;
    } finally {
      if (identical(_activeFeedRefresh, refresh)) _activeFeedRefresh = null;
    }
  }

  static const _index = 'subscriptions:local:v1';

  Future<void> _restoreLocal() async {
    final store = widget.reading, users = _feedUserIds, owner = widget.api.uid;
    if (store == null || users.isEmpty) return;
    final generation = store.generation;
    try {
      final snapshots = await Future.wait([
        store.loadSharedSnapshot(owner, _index),
        store.loadTimeline(owner, 'latest'),
      ]);
      if (!_isCurrent ||
          !identical(users, _feedUserIds) ||
          !store.isCurrent(owner, generation)) return;
      _feed.seedLocal(
          snapshots.expand((data) => ReadingStore.decodePosts(data['posts'])));
    } catch (_) {
      // An unavailable cache must not block an explicit reload.
    }
  }

  Future<void> _saveLocal(int? generation) async {
    final store = widget.reading, owner = widget.api.uid;
    if (!_isCurrent ||
        store == null ||
        generation == null ||
        !store.isCurrent(owner, generation)) return;
    final local = _feedUserIds.toSet();
    final posts =
        _feed.posts.where((p) => local.contains(p.authorUid)).take(100);
    try {
      await store.saveSharedSnapshot(
          owner, _index, {'posts': posts.map(postToSnapshot).toList()},
          expectedGeneration: generation);
    } catch (_) {
      // Persistence is optional.
    }
  }

  Future<void> _loadMore() async {
    final generation = widget.reading?.generation;
    final users = _feedUserIds;
    await _feed.loadMore();
    if (_isCurrent && identical(users, _feedUserIds) && _feed.error == null)
      await _saveLocal(generation);
  }

  Future<void> _refreshFeed() async {
    final generation = widget.reading?.generation;
    final users = _feedUserIds;
    final uid = widget.api.uid;
    final startedAt = clock.now();
    _feedStale = false;
    await _feed.refresh();
    if (!_isCurrent ||
        uid != widget.api.uid ||
        !identical(users, _feedUserIds)) {
      return;
    }
    final bus = AppMutationBus.instance;
    if (_feed.error?.rateLimited == true) {
      bus.recordRateLimit(_scope);
    } else if (_feed.error == null) {
      final changedDuringLoad = bus.isDirty(AppMutationDomain.subscriptions,
          since: startedAt, ownerUid: uid);
      _lastSyncedAt = changedDuringLoad ? startedAt : clock.now();
      bus.recordSuccess(_scope);
      if (!changedDuringLoad) {
        unawaited(_saveLocal(generation));
        bus.clearDirty(AppMutationDomain.subscriptions, ownerUid: uid);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    final revisit = _didInitialMount && visible && !_wasVisible;
    _didInitialMount = true;
    _wasVisible = visible;
    if (revisit && !_initializing && !_managing && _isCurrent) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncOnVisible());
    }
  }

  void _syncOnVisible() {
    if (!_isCurrent ||
        !_wasVisible ||
        _initializing ||
        _managing ||
        _feed.loading) return;
    final bus = AppMutationBus.instance;
    final dirty = bus.isDirty(AppMutationDomain.subscriptions,
        since: _lastSyncedAt, ownerUid: widget.api.uid);
    _revalidateSpecial = dirty;
    final nearTop =
        !_timelineScroll.hasClients || _timelineScroll.offset <= 120.0;
    final stale = nearTop &&
        (_lastSyncedAt == null ||
            clock.now().difference(_lastSyncedAt!) >= _revisitRefreshInterval);
    if (dirty ||
        (!bus.isBackedOff(_scope) &&
            (_initialError != null ||
                _feed.error != null ||
                _feedStale ||
                stale))) {
      unawaited(_refreshTimeline(automatic: true));
    }
  }

  Future<void> _refreshTimeline({bool automatic = false}) async {
    if (!automatic) _revalidateSpecial = true;
    if (_initializing || !_isCurrent) return;
    if (_initialError != null) {
      await _initialize();
    } else {
      await _runFeedRefresh();
    }
  }

  Future<void> _refreshFromIndicator() async {
    setState(() => _indicatorRefreshing = true);
    try {
      await _refreshTimeline();
    } finally {
      if (mounted) setState(() => _indicatorRefreshing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _bindTab();
    _feed.addListener(_changed);
    _store.addListener(_preferencesChanged);
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    if (mounted)
      setState(() {
        _initializing = true;
        _initialError = null;
      });
    try {
      await _store.initialize();
      if (!_isCurrent) return;
      setState(() {
        _initializing = false;
        _initialError = null;
      });
      _configure();
      if (widget.reading != null) await _restoreLocal();
      if (!_isCurrent) return;
      if (widget.autoRefreshOnInit) {
        await _runFeedRefresh();
      } else {
        _feedStale = true;
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _initializing = false;
          _initialError = Copy.unableToLoadPleaseTryAgainLater;
        });
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool _configure() {
    final userIds = _store.users.map((user) => user.id).toList();
    final includeSpecial = _store.includeSpecial;
    if (_feedIncludesSpecial == includeSpecial &&
        listEquals(userIds, _feedUserIds)) return false;
    _revalidateSpecial = true;
    _feedUserIds = userIds;
    _feedIncludesSpecial = includeSpecial;
    _activeFeedRefresh = null;
    _feed.configure(userIds, includeSpecial: includeSpecial);
    _feedStale = true;
    return true;
  }

  void _preferencesChanged() {
    if (!mounted || _initializing) return;
    final sourcesChanged = _configure();
    final saved = {for (final user in _store.users) user.id: user.identity};
    _latestIdentities
        .removeWhere((id, observed) => !identical(observed.saved, saved[id]));
    setState(() {});
    if (sourcesChanged) {
      AppMutationBus.instance
          .markDirty(AppMutationDomain.subscriptions, ownerUid: widget.api.uid);
      if (_wasVisible && !_managing) unawaited(_runFeedRefresh());
    }
  }

  @override
  void didUpdateWidget(covariant SubscriptionsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabController != widget.tabController) {
      oldWidget.tabController?.detach(this);
      _bindTab();
    }
  }

  @override
  void dispose() {
    _request++;
    _debounce?.cancel();
    widget.tabController?.detach(this);
    _feed.removeListener(_changed);
    _feed.dispose();
    _store.removeListener(_preferencesChanged);
    if (widget.store == null) _store.dispose();
    _feedScroll.dispose();
    _accountScroll.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _manage() {
    if (_initializing || _managing) return;
    setState(() => _managing = true);
    if (!_accountsAttempted) unawaited(_loadAccounts(reset: true));
  }

  void _finishManaging() {
    _debounce?.cancel();
    _request++;
    _search.clear();
    _searchFocus.unfocus();
    setState(() {
      _managing = false;
      _accountsLoading = false;
      _accountError = null;
      _following.clear();
      _results.clear();
      _followCursor = null;
      _accountPage = 1;
      _accountsMore = true;
      _accountsAttempted = false;
    });
    if (_feedStale || !_feed.attempted) {
      unawaited(_runFeedRefresh());
    }
  }

  void _queryChanged(String _) {
    _debounce?.cancel();
    _request++;
    setState(() {
      _managing = true;
      _results.clear();
      _accountsMore = true;
      _accountPage = 1;
      _accountsLoading = false;
      _accountError = null;
      _followCursor = null;
      if (_query.isEmpty) _following.clear();
    });
    if (_managementScroll.hasClients) _managementScroll.jumpTo(0);
    _debounce = Timer(
        const Duration(milliseconds: 300), () => _loadAccounts(reset: true));
  }

  void _submitQuery() {
    _debounce?.cancel();
    _searchFocus.unfocus();
    _manage();
    unawaited(_loadAccounts(reset: true));
  }

  Future<void> _loadAccounts({bool reset = false}) async {
    if (_accountsLoading || (!reset && !_accountsMore)) return;
    final query = _query, revision = ++_request;
    final page = reset ? 1 : _accountPage;
    final cursor = reset ? null : _followCursor;
    setState(() {
      _accountsLoading = true;
      _accountError = null;
      _retryReset = reset;
    });
    try {
      List<SubscriptionUser> users;
      bool more;
      String? next;
      if (query.isEmpty) {
        final result = await widget.api.following(page, cursor);
        users = result.users;
        next = result.cursor;
        more = next != null;
      } else {
        final result = await SearchApi(getJson: widget.api.getJson)
            .search(query, SearchKind.users, page: page);
        users = [
          for (final u in result.users)
            (
              id: u.uid,
              name: u.name,
              avatar: u.avatar,
              special: null,
              identity: u.identity,
            ),
        ];
        more = result.hasMore;
      }
      if (!_isCurrent || revision != _request || query != _query || !_managing)
        return;
      final saved = {for (final user in _store.users) user.id: user.identity};
      setState(() {
        final target = query.isEmpty ? _following : _results;
        final oldIds = target.keys.toSet();
        if (reset) target.clear();
        for (final user in users) {
          if (user.id == widget.api.uid) continue;
          if (user.identity.known) {
            final cached = saved[user.id];
            _latestIdentities[user.id] = (
              identity: user.identity.supplementFrom(
                _observedIdentity(user.id, cached),
              ),
              saved: cached,
            );
          }
          target[user.id] = user;
        }
        _accountsMore =
            more && (reset || target.keys.any((id) => !oldIds.contains(id)));
        _followCursor = next;
        _accountPage = page + 1;
        _accountsAttempted = true;
      });
      final identities = {
        for (final user in users)
          if (user.id != widget.api.uid && user.identity.known)
            user.id: user.identity,
      };
      try {
        await _store.updateIdentities(identities,
            isCurrent: () => _isCurrent && revision == _request);
      } catch (_) {
        if (mounted && revision == _request) _showSaveFailure();
      }
    } catch (error) {
      if (mounted && revision == _request)
        setState(() => _accountError = error is FeedException
            ? error.displayMessage
            : Copy.unableToLoadUsers);
    } finally {
      if (mounted && revision == _request)
        setState(() => _accountsLoading = false);
    }
  }

  void _showSaveFailure() {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    showAppToast(context, strings.subscriptionSaveFailed,
        tone: AppToastTone.error);
  }

  Future<void> _toggleUser(SubscriptionUser user, bool enabled) async {
    if (!_isCurrent || _savingId != null) return;
    setState(() => _savingId = user.id);
    try {
      await _store.setSubscribed(user, enabled);
    } catch (_) {
      if (mounted) _showSaveFailure();
    } finally {
      if (mounted) setState(() => _savingId = null);
    }
  }

  Future<void> _includeSpecial(bool enabled) async {
    if (!_isCurrent) return;
    try {
      await _store.setIncludeSpecial(enabled);
    } catch (_) {
      if (mounted) _showSaveFailure();
    }
  }

  UserIdentity? _observedIdentity(String id, UserIdentity? saved) {
    final observed = _latestIdentities[id];
    return identical(observed?.saved, saved) ? observed?.identity : null;
  }

  List<SubscriptionUser> get _visibleUsers {
    final query = _query.toLowerCase();
    bool matches(SubscriptionUser user) =>
        query.isEmpty ||
        user.name.toLowerCase().contains(query) ||
        user.id.contains(query);
    final saved = {for (final user in _store.users) user.id: user};
    final users = <String, SubscriptionUser>{
      for (final user in saved.values.where(matches)) user.id: user,
      for (final user in _following.values.where(matches)) user.id: user,
      for (final user in _results.values) user.id: user,
    };
    return [
      for (final user in users.values)
        (
          id: user.id,
          name: user.name,
          avatar: user.avatar,
          special: user.special,
          identity: _observedIdentity(user.id, saved[user.id]?.identity)
                  ?.supplementFrom(saved[user.id]?.identity) ??
              saved[user.id]?.identity ??
              user.identity,
        ),
    ];
  }

  void _openPost(WeiboPost post) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PostDetailPage(
              initial: post,
              api: widget.detailApi ??
                  PostDetailApi(getJson: widget.api.getJson))));

  Widget _accountList(AppLocalizations strings, {Widget? header}) {
    final users = _visibleUsers;
    final subscribed = _store.users.map((u) => u.id).toSet();
    final leading = [
      if (header != null) header,
      if (_query.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: appPageGutter, vertical: 8),
          child: AppSection(children: [
            AppSwitchRow(
              title: strings.subscriptionIncludeSpecial,
              value: _store.includeSpecial,
              onChanged: _includeSpecial,
            ),
          ]),
        ),
    ];
    // Keep the inline search field mounted as its query changes.
    final listKey = widget.embedded ? '' : _query;
    return AppRefreshIndicator(
        key: ValueKey(('subscription-accounts', widget.api.uid, listKey)),
        onRefresh: () => _loadAccounts(reset: true),
        edgeOffset: widget.topContentInset,
        child: AutoPagination(
            enabled: !_accountsLoading &&
                _accountError == null &&
                _accountsMore &&
                _debounce?.isActive != true,
            progress: (_query, _accountPage, _followCursor, users.length),
            onLoadMore: _loadAccounts,
            child: ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                key: PageStorageKey(
                    'subscription-accounts:${widget.api.uid}:$listKey'),
                controller: _managementScroll,
                padding: _listPadding,
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: leading.length + users.length + 1,
                itemBuilder: (context, index) {
                  if (index < leading.length) return leading[index];
                  index -= leading.length;
                  if (index == users.length)
                    return PaginationFooter(
                        loading:
                            _accountsLoading || _debounce?.isActive == true,
                        hasMore: _accountsMore,
                        error: _accountError,
                        onLoadMore: _loadAccounts,
                        onRetry: () => _loadAccounts(reset: _retryReset),
                        endLabel: users.isEmpty
                            ? (_query.isEmpty
                                ? strings.subscriptionsEmpty
                                : strings.noResultsFound)
                            : Copy.youReAllCaughtUp);
                  final user = users[index];
                  return AppRow(
                      padding: const EdgeInsets.symmetric(
                          horizontal: appPageGutter, vertical: 8),
                      leading: CachedAvatar(
                          url: user.avatar,
                          child: const Icon(Icons.person_outline)),
                      titleWidget:
                          UserName(name: user.name, identity: user.identity),
                      trailing: _savingId == user.id
                          ? const SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : TextButton(
                              onPressed: _savingId != null
                                  ? null
                                  : () => _toggleUser(
                                      user, !subscribed.contains(user.id)),
                              child: Text(subscribed.contains(user.id)
                                  ? strings.subscriptionRemove
                                  : strings.subscriptionAdd)));
                })));
  }

  Widget _timeline({Widget? header}) => AppRefreshIndicator(
      key: ValueKey(('subscription-feed', widget.api.uid)),
      onRefresh: _refreshFromIndicator,
      edgeOffset: widget.topContentInset,
      child: Stack(children: [
        AutoPagination(
            enabled: !_initializing &&
                !_feed.loading &&
                _feed.attempted &&
                _feed.error == null &&
                _feed.hasMore,
            progress: (_feed.pages, _feed.posts.length),
            onLoadMore: _loadMore,
            child: ListView.builder(
                key: PageStorageKey('subscription-timeline:${widget.api.uid}'),
                controller: _timelineScroll,
                padding: _listPadding,
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: _feed.posts.length + (header == null ? 1 : 2),
                itemBuilder: (context, index) {
                  if (header != null) {
                    if (index == 0) return header;
                    index--;
                  }
                  if (index < _feed.posts.length) {
                    final post = _feed.posts[index];
                    return PostCard(
                        post: post,
                        getJson: widget.api.getJson,
                        showFullTextLink: true,
                        timelineImages: true,
                        onOpen: () => _openPost(post),
                        onOpenRetweet: _openPost);
                  }
                  if (!_initializing &&
                      !_feed.loading &&
                      !_feed.attempted &&
                      _initialError == null &&
                      _feed.error == null &&
                      _feed.posts.isEmpty) {
                    return AppStateView(
                      icon: Icons.view_timeline_outlined,
                      title: Copy.readyToBrowse,
                      detail: Copy.pullDownToLoadNewPosts,
                      actions: [
                        TextButton.icon(
                          onPressed: _refreshTimeline,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const UiText(Copy.refresh),
                        ),
                      ],
                    );
                  }
                  return PaginationFooter(
                      loading: _initializing || _feed.loading,
                      hasMore: _feed.hasMore,
                      error: _initialError ?? _feed.error?.displayMessage,
                      onLoadMore: _loadMore,
                      onRetry:
                          _initialError == null ? _feed.retry : _initialize,
                      endLabel: _feed.posts.isEmpty
                          ? Copy.noPostsAvailable
                          : Copy.youReAllCaughtUp);
                })),
        if (_feed.loading && _feed.posts.isNotEmpty && !_indicatorRefreshing)
          Positioned(
            top: widget.topContentInset,
            left: 0,
            right: 0,
            child: const IgnorePointer(
              child: LinearProgressIndicator(
                key: ValueKey('subscriptions-top-refresh-bar'),
                minHeight: 2,
              ),
            ),
          ),
      ]));

  Widget _searchField(AppLocalizations strings) {
    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: appPageGutter, vertical: 8),
      child: AppSearchField(
          controller: _search,
          focusNode: _searchFocus,
          capsule: true,
          onChanged: _queryChanged,
          onSubmitted: (_) => _submitQuery(),
          hintText: strings.subscriptionSearchHint,
          clearTooltip: ui(context, Copy.clear),
          clearIcon: Icons.clear),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final enabled = !_initializing && _initialError == null;
    if (widget.embedded) {
      if (_managing) {
        return _accountList(strings,
            header: Row(children: [
              CloseButton(onPressed: _finishManaging),
              Expanded(child: _searchField(strings)),
            ]));
      }
      return _timeline(
          header: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton.icon(
          onPressed: enabled ? _manage : null,
          icon: const Icon(Icons.manage_accounts_outlined),
          label: Text(strings.subscriptionManage),
        ),
      ));
    }

    return StatusBarScrollToTop(
      controller: () => _activeScroll,
      child: Scaffold(
        appBar: AppBar(
          leading: _managing ? CloseButton(onPressed: _finishManaging) : null,
          title: Text(
              _managing ? strings.subscriptionManage : strings.subscriptions),
          actions: [
            if (!_managing)
              IconButton(
                tooltip: strings.subscriptionManage,
                icon: const Icon(Icons.manage_accounts_outlined),
                onPressed: enabled ? _manage : null,
              ),
          ],
        ),
        body: Column(children: [
          if (_managing) _searchField(strings),
          Expanded(child: _managing ? _accountList(strings) : _timeline()),
        ]),
      ),
    );
  }
}
