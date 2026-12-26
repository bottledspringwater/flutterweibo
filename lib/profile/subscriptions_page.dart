import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/navigation/tab_page_controller.dart';
import 'package:flutterweibo/profile/subscription_feed.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/profile/subscriptions/subscription_accounts_helper.dart';
import 'package:flutterweibo/profile/subscriptions/subscription_manage_controller.dart';
import 'package:flutterweibo/profile/subscriptions/subscriptions_manage_view.dart';
import 'package:flutterweibo/profile/subscriptions/subscriptions_timeline_view.dart';
import 'package:flutterweibo/profile/subscriptions_api.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/app_mutation_bus.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';

export 'subscriptions_api.dart' show SubscriptionsApi, SubscriptionUser;

class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage({
    super.key,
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
    this.autoRefreshOnInit = true,
  });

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
        _sourceApi.specialPosts(cursor, revalidate: _revalidateSpecial),
  );
  late final _accounts = SubscriptionManageController(
    api: widget.api,
    store: _store,
    isMounted: () => mounted,
    isCurrent: () => _isCurrent,
    notify: _changed,
    onSaveFailure: _showSaveFailure,
  );
  final _feedScroll = ScrollController(), _accountScroll = ScrollController();
  ScrollController get _timelineScroll =>
      widget.scrollController ?? _feedScroll;
  ScrollController get _managementScroll =>
      widget.scrollController ?? _accountScroll;
  ScrollController get _activeScroll =>
      _accounts.managing ? _managementScroll : _timelineScroll;

  EdgeInsets? get _listPadding => widget.embedded
      ? EdgeInsets.only(
          top: widget.topContentInset, bottom: widget.bottomContentInset)
      : null;

  List<String> _feedUserIds = const [];
  bool? _feedIncludesSpecial;
  bool _initializing = true, _feedStale = true;
  Future<void>? _activeFeedRefresh;
  bool _indicatorRefreshing = false;
  Object? _initialError;
  bool get _isCurrent => mounted && widget.isCurrentSession?.call() != false;

  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  void _bindTab() => widget.tabController?.attach(
        this,
        refresh: () => _accounts.managing
            ? _accounts.loadAccounts(reset: true)
            : _refreshTimeline(),
        scroll: () => _activeScroll,
      );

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

  Future<void> _restoreLocal() async {
    final store = widget.reading, users = _feedUserIds, owner = widget.api.uid;
    if (store == null || users.isEmpty) return;
    await restoreSubscriptionFeedCache(
      store: store,
      owner: owner,
      feed: _feed,
      isStillValid: () => _isCurrent && identical(users, _feedUserIds),
    );
  }

  Future<void> _saveLocal(int? generation) => saveSubscriptionFeedCache(
        store: widget.reading,
        owner: widget.api.uid,
        generation: generation,
        userIds: _feedUserIds,
        feed: _feed,
        isCurrent: () => _isCurrent,
      );

  Future<void> _loadMore() async {
    final generation = widget.reading?.generation;
    final users = _feedUserIds;
    await _feed.loadMore();
    if (_isCurrent && identical(users, _feedUserIds) && _feed.error == null) {
      await _saveLocal(generation);
    }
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
    if (revisit && !_initializing && !_accounts.managing && _isCurrent) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncOnVisible());
    }
  }

  void _syncOnVisible() {
    if (!_isCurrent ||
        !_wasVisible ||
        _initializing ||
        _accounts.managing ||
        _feed.loading) {
      return;
    }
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
    if (mounted) {
      setState(() {
        _initializing = true;
        _initialError = null;
      });
    }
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
      if (mounted) {
        setState(() {
          _initializing = false;
          _initialError = Copy.unableToLoadPleaseTryAgainLater;
        });
      }
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool _configure() {
    final userIds = _store.users.map((user) => user.id).toList();
    final includeSpecial = _store.includeSpecial;
    if (_feedIncludesSpecial == includeSpecial &&
        listEquals(userIds, _feedUserIds)) {
      return false;
    }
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
    _accounts.pruneObservedIdentities(saved);
    setState(() {});
    if (sourcesChanged) {
      AppMutationBus.instance
          .markDirty(AppMutationDomain.subscriptions, ownerUid: widget.api.uid);
      if (_wasVisible && !_accounts.managing) unawaited(_runFeedRefresh());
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
    _accounts.dispose();
    widget.tabController?.detach(this);
    _feed.removeListener(_changed);
    _feed.dispose();
    _store.removeListener(_preferencesChanged);
    if (widget.store == null) _store.dispose();
    _feedScroll.dispose();
    _accountScroll.dispose();
    super.dispose();
  }

  void _showSaveFailure() => showAppToast(
        context,
        _strings.subscriptionSaveFailed,
        tone: AppToastTone.error,
      );

  void _finishManaging() => _accounts.close(onClosed: () {
        if (_feedStale || !_feed.attempted) {
          unawaited(_runFeedRefresh());
        }
      });

  void _openPost(WeiboPost post) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PostDetailPage(
            initial: post,
            api:
                widget.detailApi ?? PostDetailApi(getJson: widget.api.getJson),
          ),
        ),
      );

  Widget _accountList(AppLocalizations strings, {Widget? header}) {
    final resolved = _accounts.resolveVisible();
    return SubscriptionsManageView(
      uid: widget.api.uid,
      embedded: widget.embedded,
      query: _accounts.query,
      topContentInset: widget.topContentInset,
      padding: _listPadding,
      scrollController: _managementScroll,
      accountsLoading: _accounts.accountsLoading,
      debounceActive: _accounts.debounceActive,
      accountsMore: _accounts.accountsMore,
      accountError: _accounts.accountError,
      accountPage: _accounts.accountPage,
      followCursor: _accounts.followCursor,
      users: resolved.users,
      savedById: resolved.savedById,
      savingId: _accounts.savingId,
      includeSpecial: _store.includeSpecial,
      strings: strings,
      header: header,
      onRefresh: () => _accounts.loadAccounts(reset: true),
      onLoadMore: _accounts.loadAccounts,
      onRetry: () => _accounts.loadAccounts(reset: _accounts.retryReset),
      onToggleIncludeSpecial: _accounts.includeSpecial,
      onToggleUser: _accounts.toggleUser,
    );
  }

  Widget _timeline({Widget? header}) => SubscriptionsTimelineView(
        uid: widget.api.uid,
        topContentInset: widget.topContentInset,
        padding: _listPadding,
        scrollController: _timelineScroll,
        initializing: _initializing,
        initialError: _initialError,
        indicatorRefreshing: _indicatorRefreshing,
        feed: _feed,
        getJson: widget.api.getJson,
        header: header,
        onRefresh: _refreshFromIndicator,
        onLoadMore: _loadMore,
        onRetry: _initialError == null ? _feed.retry : _initialize,
        onOpenPost: _openPost,
      );

  Widget _searchField(AppLocalizations strings) => SubscriptionSearchField(
        controller: _accounts.search,
        focusNode: _accounts.searchFocus,
        hintText: strings.subscriptionSearchHint,
        clearTooltip: ui(context, Copy.clear),
        onChanged: (_) => _accounts.onQueryChanged(scroll: _managementScroll),
        onSubmitted: (_) => _accounts.onSubmitted(),
      );

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final enabled = !_initializing && _initialError == null;
    final managing = _accounts.managing;
    if (widget.embedded) {
      if (managing) {
        return _accountList(
          strings,
          header: Row(children: [
            CloseButton(onPressed: _finishManaging),
            Expanded(child: _searchField(strings)),
          ]),
        );
      }
      return _timeline(
        header: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            onPressed: enabled
                ? () => _accounts.open(initializing: _initializing)
                : null,
            icon: const Icon(Icons.manage_accounts_outlined),
            label: Text(strings.subscriptionManage),
          ),
        ),
      );
    }

    return StatusBarScrollToTop(
      controller: () => _activeScroll,
      child: Scaffold(
        appBar: AppBar(
          leading: managing ? CloseButton(onPressed: _finishManaging) : null,
          title: Text(
              managing ? strings.subscriptionManage : strings.subscriptions),
          actions: [
            if (!managing)
              IconButton(
                tooltip: strings.subscriptionManage,
                icon: const Icon(Icons.manage_accounts_outlined),
                onPressed: enabled
                    ? () => _accounts.open(initializing: _initializing)
                    : null,
              ),
          ],
        ),
        body: Column(children: [
          if (managing) _searchField(strings),
          Expanded(child: managing ? _accountList(strings) : _timeline()),
        ]),
      ),
    );
  }
}
