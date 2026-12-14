import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import '../navigation/home_board_navigation.dart';
import 'dart:async';
import 'dart:math' as math;

import '../reading/cached_image.dart';
import '../messages/chat_links.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import '../navigation/tab_page_controller.dart';
import '../navigation/tab_swipe_pages.dart';
import '../navigation/top_tab_double_tap_settings.dart';
import '../l10n/app_localizations.dart';
import '../profile/profile_page.dart';
import '../widgets/auto_pagination.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/post_card.dart';
import '../identity/user_name.dart';
import 'advanced_search.dart';
import 'advanced_search_sheet.dart';
import 'hot_search_api.dart';
import 'hot_search_feed.dart';
import 'search_api.dart';
import 'search_controller.dart';
import 'search_history_store.dart';

class SearchPage extends StatefulWidget {
  const SearchPage(
      {super.key,
      required this.api,
      required this.detailApi,
      this.onOpenSession,
      this.onOpenUser,
      this.onOpenSuperTopic,
      this.sessionGeneration,
      this.isCurrentSession,
      this.historyStore,
      this.historyUid,
      this.readingHistoryRevision,
      this.initialQuery,
      this.initialKind,
      this.showHotSearch = false,
      this.embedded = false,
      this.tabController});
  final bool embedded;
  final TabPageController? tabController;
  final String? initialQuery;
  final SearchKind? initialKind;
  final bool showHotSearch;
  final SearchApi api;
  final PostDetailApi detailApi;
  final Future<void> Function()? onOpenSession;
  final Future<void> Function(String uid)? onOpenUser;
  final Future<void> Function(String containerId)? onOpenSuperTopic;
  final int Function()? sessionGeneration;
  final bool Function()? isCurrentSession;
  final SearchHistoryStore? historyStore;
  final String? historyUid;
  final ValueListenable<int>? readingHistoryRevision;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

// HotSearchFeed exposes a forced reload of its selected board through its tab
// controller. Run that reload inside the indicator so the spinner awaits it.
class _HotSearchRefreshController extends AppRefreshController {
  final tab = TabPageController();

  @override
  Future<void> runRefresh(Future<void> Function() action) =>
      super.runRefresh(tab.refresh);
}

class _SearchPageState extends State<SearchPage> {
  final _text = EmojiSafeTextEditingController();
  final _selectedTab = GlobalKey();
  final _scrolls = <SearchKind, ScrollController>{};
  final _tabPageProgress = ValueNotifier<double?>(null);
  final _hotScroll = ScrollController();
  final _suggestionScroll = ScrollController();
  Timer? _suggestionTimer;
  SearchSuggestions _suggestions = const SearchSuggestions();
  int _suggestionRequest = 0;
  int? _suggestionGeneration;
  late int? _observedGeneration = widget.sessionGeneration?.call();
  int _historyRead = 0;
  int? _historyGeneration;
  List<String> _recent = const [];
  bool _recentExpanded = false;
  bool _recentOverflows = false;

  bool get _sessionCurrent => widget.isCurrentSession?.call() != false;
  bool get _globalScope =>
      widget.api.profileUid == null &&
      _controller.kind != SearchKind.profile &&
      _controller.kind != SearchKind.history;
  ({String id, String slug})? get _sharedPost =>
      _sessionCurrent && _controller.kind != SearchKind.history
          ? firstSharedWeiboPost(_text.text)
          : null;
  bool _openingSharedPost = false;

  bool get _showSuggestions =>
      _globalScope &&
      _sessionCurrent &&
      _suggestionGeneration == widget.sessionGeneration?.call() &&
      !_suggestions.isEmpty;
  bool get _showRecent =>
      _globalScope &&
      _sessionCurrent &&
      _text.text.trim().isEmpty &&
      _historyGeneration == widget.sessionGeneration?.call() &&
      _recent.isNotEmpty;

  ScrollController get _activeScroll => _showSuggestions
      ? _suggestionScroll
      : _showHot
          ? _hotScroll
          : _resultScroll(_controller.kind);
  final _hotRefreshController = _HotSearchRefreshController();
  final _resultRefreshControllers = <SearchKind, AppRefreshController>{};
  AppRefreshController? _shellRefresh;

  AppRefreshController _resultRefresh(SearchKind kind) =>
      _resultRefreshControllers.putIfAbsent(kind, AppRefreshController.new);

  Future<void> _manualRefreshActive() async {
    if (!mounted || !_sessionCurrent || _showSuggestions) return;
    final active =
        _showHot ? _hotRefreshController : _resultRefresh(_controller.kind);
    await active.trigger();
  }

  ScrollController _resultScroll(SearchKind kind) =>
      _scrolls.putIfAbsent(kind, ScrollController.new);
  bool get _showHot =>
      widget.showHotSearch &&
      _controller.kind == SearchKind.posts &&
      !_controller.advancedFilter.isActive &&
      !_controller.hasSearch;
  void _bindTab() => widget.tabController?.attach(this,
      refresh: _manualRefreshActive,
      scroll: () => _activeScroll);

  late WeiboSearchController _controller =
      WeiboSearchController(api: widget.api);
  // Stable so HotSearchFeed's per-API board cache survives rebuilds; replaced
  // only when the underlying transport changes.
  late HotSearchApi _hotApi = HotSearchApi(widget.api.getJson);

  /// Parents rebuild SearchApi on every build; treat instances wrapping the
  /// same transport callbacks as the same API.
  static bool _sameApi(SearchApi a, SearchApi b) =>
      identical(a, b) ||
      (a.getJson == b.getJson &&
          a.getSearchHtml == b.getSearchHtml &&
          a.profileUid == b.profileUid &&
          a.readHistory == b.readHistory);

  void _rebindApi() {
    final previous = _controller;
    final kind = previous.kind;
    final online = previous.queryFor(SearchKind.posts);
    final filter = previous.advancedFilter;
    final next = WeiboSearchController(api: widget.api);
    _controller = next;
    // Let listeners (AnimatedBuilder) detach from the old controller first.
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    unawaited(() async {
      if (filter.isActive) await next.setAdvancedFilter(filter);
      if (online.isNotEmpty && kind != SearchKind.history) {
        await next.submit(online, target: kind);
      } else {
        await next.select(kind);
      }
    }());
  }
  @override
  void initState() {
    super.initState();
    _bindTab();
    widget.historyStore?.addListener(_readRecent);
    widget.readingHistoryRevision?.addListener(_onReadingHistoryChanged);
    _readRecent();
    if (_kinds.contains(widget.initialKind)) {
      unawaited(_controller.select(widget.initialKind!,
          localQuery: widget.initialQuery ?? ''));
      _revealSelectedTab();
    }
    if (widget.api.profileUid != null) _controller.select(SearchKind.profile);
    final query = widget.initialQuery?.trim();
    if (query != null && query.isNotEmpty) {
      _text.text = query;
      if (_controller.kind == SearchKind.history) return;
      if (_sharedPost == null) {
        _controller.submit(query);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _text.text == query) _submit();
        });
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final slot = AppRefreshSlot.maybeOf(context);
    if (identical(slot, _shellRefresh)) return;
    _shellRefresh?.setFallback(null);
    _shellRefresh = slot;
    slot?.setFallback(_manualRefreshActive);
  }

  @override
  void deactivate() {
    _shellRefresh?.setFallback(null);
    _shellRefresh = null;
    super.deactivate();
  }

  @override
  void didUpdateWidget(covariant SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.historyStore != widget.historyStore) {
      oldWidget.historyStore?.removeListener(_readRecent);
      widget.historyStore?.addListener(_readRecent);
    }
    if (oldWidget.readingHistoryRevision != widget.readingHistoryRevision) {
      oldWidget.readingHistoryRevision
          ?.removeListener(_onReadingHistoryChanged);
      widget.readingHistoryRevision?.addListener(_onReadingHistoryChanged);
    }
    final generation = widget.sessionGeneration?.call();
    final apiChanged = !_sameApi(oldWidget.api, widget.api);
    if (widget.api.getJson != _hotApi.getJson) {
      _hotApi = HotSearchApi(widget.api.getJson);
    }
    if (apiChanged) _rebindApi();
    if (oldWidget.historyStore != widget.historyStore ||
        oldWidget.historyUid != widget.historyUid ||
        _observedGeneration != generation) {
      _observedGeneration = generation;
      _recent = const [];
      _recentExpanded = false;
      _recentOverflows = false;
      _cancelSuggestions();
      _readRecent();
      if (!apiChanged) {
        // Results fetched under the previous identity must not stay visible.
        _controller.resetResults();
        if (_controller.hasSearch) unawaited(_controller.refresh());
      }
    }
    if (oldWidget.tabController != widget.tabController) {
      oldWidget.tabController?.detach(this);
      _bindTab();
    }
    if (!_kinds.contains(_controller.kind)) {
      unawaited(_controller.select(_kinds.first));
    }
  }

  @override
  void dispose() {
    widget.tabController?.detach(this);
    for (final scroll in _scrolls.values) {
      scroll.dispose();
    }
    widget.historyStore?.removeListener(_readRecent);
    widget.readingHistoryRevision?.removeListener(_onReadingHistoryChanged);
    _cancelSuggestions();
    _suggestionScroll.dispose();
    _hotScroll.dispose();
    _hotRefreshController.tab.dispose();
    _tabPageProgress.dispose();
    _text.dispose();
    _controller.dispose();
    super.dispose();
  }

  final _types = <String>{};
  bool _showAdvanced = false;
  DateTime? _startDate;
  DateTime? _endDate;

  void _submit({SearchKind? target}) {
    if (!_sessionCurrent) return;
    FocusScope.of(context).unfocus();
    setState(_cancelSuggestions);
    final query = _text.text.trim();
    if (_sharedPost case final post?) {
      unawaited(_openSharedPost(post.id));
      return;
    }
    if (_globalScope && query.isNotEmpty) {
      unawaited(_editRecent((store, uid) => store.record(uid, query)));
    }
    final filters = <String, String>{};
    if (widget.api.profileUid != null) {
      for (final type in _types) {
        filters[type] = '1';
      }
      if (_startDate case final date?) {
        filters['starttime'] = '${date.millisecondsSinceEpoch ~/ 1000}';
      }
      if (_endDate case final date?) {
        final nextDay = DateTime(date.year, date.month, date.day + 1);
        filters['endtime'] = '${nextDay.millisecondsSinceEpoch ~/ 1000}';
      }
    }
    _controller.submit(_text.text, profileFilters: filters, target: target);
  }

  Future<void> _openSharedPost(String id) async {
    if (_openingSharedPost || !_sessionCurrent) return;
    _openingSharedPost = true;
    try {
      await _post(
          WeiboPost(id: id, author: ui(context, Copy.weiboUser), text: ''));
    } finally {
      _openingSharedPost = false;
    }
  }

  void _cancelSuggestions() {
    _suggestionTimer?.cancel();
    _suggestionRequest++;
    _suggestions = const SearchSuggestions();
  }

  void _editQuery(String _) {
    setState(_cancelSuggestions);
    if (!_sessionCurrent) return;
    final composing = _text.value.composing;
    if (composing.isValid && !composing.isCollapsed) return;
    final query = _text.text.trim();
    if (_controller.kind == SearchKind.history) {
      unawaited(_controller.submit(query));
      return;
    }
    if (_globalScope &&
        _sessionCurrent &&
        query.isEmpty &&
        _controller.hasSearch) {
      _controller.clear();
    }
    if (!_globalScope ||
        !_sessionCurrent ||
        query.isEmpty ||
        _sharedPost != null ||
        query == _controller.query) return;
    final request = _suggestionRequest;
    final api = widget.api;
    final uid = widget.historyUid;
    final generation = widget.sessionGeneration?.call();
    bool current() =>
        mounted &&
        _sessionCurrent &&
        request == _suggestionRequest &&
        _text.text.trim() == query &&
        uid == widget.historyUid &&
        generation == widget.sessionGeneration?.call();
    _suggestionTimer = Timer(const Duration(milliseconds: 450), () async {
      if (!current()) return;
      final result = await api.suggest(query, isCurrent: current);
      if (!current() || result.isEmpty) return;
      setState(() {
        _suggestionGeneration = generation;
        _suggestions = result;
      });
    });
  }

  void _onReadingHistoryChanged() {
    if (!mounted || !_sessionCurrent) return;
    if (_controller.kind == SearchKind.history) {
      unawaited(_controller.refresh());
    } else {
      _controller.states[SearchKind.history]!.attempted = false;
    }
  }

  Future<void> _readRecent() async {
    final request = ++_historyRead;
    final store = widget.historyStore;
    if (store == null || !_sessionCurrent) return;
    final generation = widget.sessionGeneration?.call();
    try {
      final recent = await store.read(widget.historyUid);
      if (mounted &&
          _sessionCurrent &&
          request == _historyRead &&
          generation == widget.sessionGeneration?.call()) {
        setState(() {
          _historyGeneration = generation;
          _recent = recent;
          if (recent.isEmpty) {
            _recentExpanded = false;
            _recentOverflows = false;
          }
        });
      }
    } catch (_) {
      // Search stays available while local storage is unavailable.
    }
  }

  Future<void> _editRecent(
      Future<void> Function(SearchHistoryStore, String?) edit) async {
    final store = widget.historyStore;
    if (store == null || !_sessionCurrent) return;
    final generation = widget.sessionGeneration?.call();
    try {
      await edit(store, widget.historyUid);
    } catch (_) {
      if (!mounted ||
          !_sessionCurrent ||
          generation != widget.sessionGeneration?.call()) return;
      showAppToast(context, _strings(context).searchHistoryUpdateFailed,
          tone: AppToastTone.error);
    }
  }

  AppLocalizations _strings(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  Future<void> _confirmClearRecent() async {
    final strings = _strings(context);
    final store = widget.historyStore;
    final uid = widget.historyUid;
    final generation = widget.sessionGeneration?.call();
    final confirmed = await showAppConfirmDialog(context,
        title: strings.searchClearRecentQuestion,
        cancelLabel: strings.cancel,
        confirmLabel: strings.clear,
        destructive: true);
    if (!confirmed ||
        !mounted ||
        !_sessionCurrent ||
        store != widget.historyStore ||
        uid != widget.historyUid ||
        generation != widget.sessionGeneration?.call()) return;
    await _editRecent((store, uid) => store.clear(uid));
  }

  void _submitKeyword(String query, {SearchKind? target}) {
    if (!_sessionCurrent) return;
    _text.value = TextEditingValue(
        text: query, selection: TextSelection.collapsed(offset: query.length));
    _submit(target: target);
  }

  Future<void> _pickDate({required bool start}) async {
    final now = DateUtils.dateOnly(DateTime.now());
    final first = start ? DateTime(2009) : _startDate ?? DateTime(2009);
    final last = start ? _endDate ?? now : now;
    final selected = start ? _startDate : _endDate;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    FocusScope.of(context).unfocus();
    final value = await showAppDatePicker(
      context,
      firstDate: first,
      lastDate: last,
      initialDate: selected ?? last,
      helpText: start ? strings.profileSearchStart : strings.profileSearchEnd,
    );
    if (!mounted || value == null) return;
    setState(() {
      if (start) {
        _startDate = value;
      } else {
        _endDate = value;
      }
    });
  }

  Widget _advancedSearch(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final options = {
      'hasori': strings.profileOriginalPosts,
      'hasret': strings.profileSearchReposts,
      'hastext': strings.profileSearchTextOnly,
      'haspic': strings.profileSearchImages,
      'hasvideo': strings.profileSearchVideos,
      'hasmusic': strings.profileSearchMusic,
    };
    final dates = MaterialLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: _showAdvanced,
            child: AppRow(
              icon: Icons.tune,
              title: strings.profileAdvancedSearch,
              trailing: Icon(
                _showAdvanced ? Icons.expand_less : Icons.expand_more,
                color: colors.onSurfaceVariant,
              ),
              onTap: () {
                FocusScope.of(context).unfocus();
                setState(() => _showAdvanced = !_showAdvanced);
              },
            ),
          ),
          if (_showAdvanced)
            Flexible(
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final option in options.entries)
                        AppPillButton(
                          label: Text(option.value),
                          selected: _types.contains(option.key),
                          onPressed: () => setState(() {
                            if (!_types.remove(option.key)) {
                              _types.add(option.key);
                            }
                          }),
                        ),
                    ]),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      _dateFilter(strings.profileSearchStart, _startDate, dates,
                          start: true),
                      _dateFilter(strings.profileSearchEnd, _endDate, dates,
                          start: false),
                      AppPillButton(
                        onPressed: () {
                          setState(() {
                            _types.clear();
                            _startDate = null;
                            _endDate = null;
                          });
                          _clearQuery();
                        },
                        label: Text(strings.profileSearchReset),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dateFilter(String label, DateTime? date, MaterialLocalizations dates,
          {required bool start}) =>
      AppPillButton(
        icon: Icons.calendar_today_outlined,
        label: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (date != null) Text(dates.formatCompactDate(date)),
          ],
        ),
        onPressed: () => _pickDate(start: start),
      );

  void _clearQuery() {
    _text.clear();
    _cancelSuggestions();
    FocusScope.of(context).unfocus();
    _controller.clear();
  }

  Future<void> _login() async {
    _controller.resetResults();
    await widget.onOpenSession?.call();
    if (mounted) await _controller.refresh();
  }

  Future<void> _user(String uid) async {
    final generation = widget.sessionGeneration?.call();
    if (widget.onOpenUser case final open?) {
      await open(uid);
    } else {
      await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => ProfilePage(uid: uid, getJson: widget.api.getJson)));
    }
    if (mounted && generation != widget.sessionGeneration?.call()) {
      _controller.resetResults();
      await _controller.refresh();
    }
  }

  Future<void> _superTopic(String containerId) async {
    final generation = widget.sessionGeneration?.call();
    await widget.onOpenSuperTopic?.call(containerId);
    if (mounted && generation != widget.sessionGeneration?.call()) {
      _controller.resetResults();
      await _controller.refresh();
    }
  }

  Future<void> _post(WeiboPost post) async =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              PostDetailPage(initial: post, api: widget.detailApi)));

  List<SearchKind> get _kinds => widget.api.profileUid != null
      ? const [SearchKind.profile]
      : [
          SearchKind.posts,
          SearchKind.realtime,
          SearchKind.users,
          SearchKind.images,
          SearchKind.videos,
          SearchKind.following,
          SearchKind.hot,
          SearchKind.topics,
          SearchKind.superTopics,
          if (widget.api.readHistory != null) SearchKind.history,
        ];

  void _revealSelectedTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_selectedTab.currentContext case final tab?) {
        unawaited(Scrollable.ensureVisible(tab, alignment: .35));
      }
    });
  }

  void _selectKind(SearchKind kind) {
    if (!_sessionCurrent || kind == _controller.kind) return;
    unawaited(AppHaptics.selection(context));
    setState(_cancelSuggestions);
    unawaited(_controller.select(kind, localQuery: _text.text));
  }

  Widget _scopeTabs(BuildContext context) {
    final strings = _strings(context);
    return Semantics(
      label: strings.searchScope,
      child: HomeStyleTabs<SearchKind>(
        id: 'search',
        compact: true,
        labels: {
          for (final kind in _kinds)
            kind: switch (kind) {
              SearchKind.posts ||
              SearchKind.profile =>
                strings.searchScopePosts,
              SearchKind.realtime => strings.searchScopeRealtime,
              SearchKind.users => strings.searchScopePeople,
              SearchKind.images => strings.searchScopeImages,
              SearchKind.videos => strings.searchScopeVideos,
              SearchKind.following => strings.searchScopeFollowing,
              SearchKind.hot => strings.searchScopeHot,
              SearchKind.topics => strings.searchScopeTopics,
              SearchKind.superTopics => strings.searchScopeSuperTopics,
              SearchKind.history => strings.searchScopeHistory,
            },
        },
        selected: _controller.kind,
        selectedTabKey: _selectedTab,
        onDoubleTapSelected: () => unawaited(performTopTabDoubleTap(
          scroll: _activeScroll,
          scrollToTop: () => scrollControllerToTop(_activeScroll),
          onRefresh: _manualRefreshActive,
        )),
        page: _tabPageProgress,
        onSelected: _selectKind,
      ),
    );
  }

  Future<void> _openFilters() async {
    if (!_sessionCurrent) return;
    final generation = widget.sessionGeneration?.call();
    FocusScope.of(context).unfocus();
    setState(_cancelSuggestions);
    final filter =
        await showAdvancedSearchSheet(context, _controller.advancedFilter);
    if (!mounted ||
        !_sessionCurrent ||
        widget.sessionGeneration?.call() != generation ||
        filter == null) return;
    final kind = _controller.kind;
    final term = _text.text.trim();
    if (_globalScope && term.isNotEmpty && term != _controller.query) {
      unawaited(_editRecent((store, uid) => store.record(uid, term)));
    }
    unawaited(_controller.setAdvancedFilter(filter, keyword: term));
    if (_controller.kind != kind) _revealSelectedTab();
  }

  Widget _filterButton(BuildContext context) {
    final filter = _controller.advancedFilter;
    final label = _strings(context).searchFilter;
    return AppPillButton(
      key: const ValueKey('search-filter'),
      icon: filter.isActive ? Icons.filter_alt : Icons.filter_alt_outlined,
      selected: filter.isActive,
      label: Text(filter.isActive ? '$label·${filter.activeCount}' : label,
          maxLines: 1, overflow: TextOverflow.ellipsis),
      onPressed: _openFilters,
    );
  }

  Widget _activeFilters(BuildContext context, AdvancedSearchFilter filter) {
    final strings = _strings(context);
    Widget removable(String label, AdvancedSearchFilter updated) =>
        AppPillButton(
          label: Text('$label ×'),
          selected: true,
          onPressed: () => _controller.setAdvancedFilter(updated),
        );

    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(8, 3, 8, 3),
      children: [
        Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (filter.type != AdvancedSearchType.all)
              removable(filter.type.label(strings),
                  filter.copyWith(type: AdvancedSearchType.all)),
            if (filter.media != AdvancedSearchMedia.all)
              removable(filter.media.label(strings),
                  filter.copyWith(media: AdvancedSearchMedia.all)),
            if (filter.timePreset != AdvancedSearchTimePreset.any)
              removable(filter.timePreset.label(strings),
                  filter.copyWith(timePreset: AdvancedSearchTimePreset.any)),
            AppPillButton(
              label: Text(strings.searchClearFilters),
              onPressed: () =>
                  _controller.setAdvancedFilter(const AdvancedSearchFilter()),
            ),
          ],
        ),
      ],
    );
  }

  void _searchHotWord(String query) {
    if (!_sessionCurrent) return;
    _submitKeyword(query, target: SearchKind.posts);
    _revealSelectedTab();
  }

  PreferredSizeWidget _searchBanner(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final shell = widget.embedded ? Scaffold.maybeOf(context) : null;
    final textHeight = MediaQuery.textScalerOf(context).scale(16);
    final toolbarHeight = (textHeight + 24).clamp(kToolbarHeight, 96.0);
    final leading = shell?.hasDrawer == true
        ? _iconAction(
            tooltip: ui(context, Copy.openNavigationMenu),
            onPressed: shell!.openDrawer,
            icon: const Icon(Icons.menu),
          )
        : null;
    final field = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(toolbarHeight / 2),
      ),
      child: Row(children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 12, end: 8),
          child: Icon(Icons.search,
              color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        Expanded(
          child: TextField(
            controller: _text,
            autofocus: !widget.embedded &&
                !widget.showHotSearch &&
                widget.initialQuery?.isNotEmpty != true,
            style: Theme.of(context).textTheme.bodyLarge,
            textAlignVertical: TextAlignVertical.center,
            textInputAction: TextInputAction.search,
            onChanged: _editQuery,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: ui(context, Copy.keywordsNameOrUserId),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: _text,
          builder: (context, value, _) =>
              value.text.isEmpty && _controller.query.isEmpty
                  ? const SizedBox.shrink()
                  : _iconAction(
                      tooltip: ui(context, Copy.clear),
                      onPressed: _clearQuery,
                      icon: const Icon(Icons.clear, size: 20),
                    ),
        ),
        _iconAction(
          tooltip: ui(context, Copy.search),
          onPressed: _submit,
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ]),
    );
    if (_kinds.length == 1) {
      return AppBar(
        automaticallyImplyLeading: !widget.embedded,
        leading: leading,
        centerTitle: false,
        titleSpacing: 8,
        toolbarHeight: toolbarHeight,
        title: field,
      );
    }
    final filter = _controller.advancedFilter;
    final chipHeight =
        filter.isActive ? (textHeight + 22).clamp(50.0, 88.0) : 0.0;
    return HomeStyleTopBar(
      tabs: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: field,
      ),
      toolbarHeight: toolbarHeight,
      automaticallyImplyLeading: !widget.embedded,
      leading: leading,
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(kToolbarHeight + chipHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
                builder: (context, constraints) => Row(
                      children: [
                        Expanded(child: _scopeTabs(context)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth * .45),
                            child: _filterButton(context),
                          ),
                        ),
                      ],
                    )),
            if (filter.isActive)
              SizedBox(
                  height: chipHeight, child: _activeFilters(context, filter)),
          ],
        ),
      ),
    );
  }

  Widget _iconAction({
    required String tooltip,
    required VoidCallback onPressed,
    required Icon icon,
  }) =>
      Tooltip(
        message: tooltip,
        child: AppPressable(
          onPressed: onPressed,
          borderRadius: BorderRadius.circular(24),
          child: SizedBox.square(dimension: 44, child: Center(child: icon)),
        ),
      );

  void _setRecentOverflow(bool overflows) {
    if (!mounted) return;
    if (_recentOverflows == overflows && (overflows || !_recentExpanded)) {
      return;
    }
    setState(() {
      _recentOverflows = overflows;
      if (!overflows) _recentExpanded = false;
    });
  }

  Widget _recentSearches(BuildContext context) {
    final strings = _strings(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.searchRecent,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (_recentOverflows) ...[
                Semantics(
                  expanded: _recentExpanded,
                  child: AppPillButton(
                    key: const ValueKey('search-recent-toggle'),
                    icon: _recentExpanded
                        ? Icons.expand_less
                        : Icons.expand_more,
                    label: Text(_recentExpanded
                        ? strings.searchCollapseRecent
                        : strings.searchExpandRecent),
                    onPressed: () {
                      unawaited(AppHaptics.selection(context));
                      setState(() => _recentExpanded = !_recentExpanded);
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
              AppPillButton(
                  onPressed: _confirmClearRecent, label: Text(strings.clear)),
            ],
          ),
          const SizedBox(height: 4),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _CollapsibleWrap(
              key: const ValueKey('search-recent-wrap'),
              spacing: 8,
              runSpacing: 6,
              collapseRuns: 2,
              expanded: _recentExpanded,
              textDirection: Directionality.of(context),
              onOverflowChanged: _setRecentOverflow,
              children: [
                for (final term in _recent)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: AppPillButton(
                            label: SafeEmojiText(term,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            onPressed: () => _submitKeyword(term),
                          ),
                        ),
                        _iconAction(
                          tooltip: strings.searchRemoveRecent(term),
                          onPressed: () => _editRecent(
                              (store, uid) => store.remove(uid, term)),
                          icon: const Icon(Icons.close, size: 16),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _suggestionList(BuildContext context) {
    final suggestions = _suggestions;
    return ListView.builder(
      controller: _suggestionScroll,
      padding: EdgeInsets.fromLTRB(8, 4, 8, _bottomPadding(context)),
      itemCount: suggestions.users.length + suggestions.keywords.length,
      itemBuilder: (context, index) {
        if (index < suggestions.users.length) {
          final user = suggestions.users[index];
          return _userRow(user, onTap: () {
            if (!_showSuggestions || !identical(suggestions, _suggestions))
              return;
            FocusScope.of(context).unfocus();
            unawaited(_user(user.uid));
          });
        }
        final keyword = suggestions.keywords[index - suggestions.users.length];
        return AppRow(
          icon: Icons.search,
          title: keyword,
          onTap: () {
            if (_showSuggestions && identical(suggestions, _suggestions)) {
              _submitKeyword(keyword);
            }
          },
        );
      },
    );
  }

  double _bottomPadding(BuildContext context) =>
      12 + (widget.embedded ? MediaQuery.paddingOf(context).bottom : 0);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => StatusBarScrollToTop(
          controller: () => _activeScroll,
          enabled: !widget.embedded,
          child: Scaffold(
            appBar: _searchBanner(context),
            body: SafeArea(
                top: false,
                bottom: !widget.embedded,
                child: LayoutBuilder(
                    builder: (context, constraints) => Column(children: [
                          if (widget.api.profileUid != null)
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxHeight: constraints.maxHeight * .65),
                              child: _advancedSearch(context),
                            ),
                          if (_sharedPost case final post?)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                              child: AppSection(children: [
                                AppRow(
                                  icon: Icons.link,
                                  title: AppLocalizations.of(context)!
                                      .searchOpenSharedPost,
                                  value: post.slug,
                                  haptic: false,
                                  onTap: _submit,
                                ),
                              ]),
                            ),
                          if (!_showSuggestions &&
                              _controller.query.isNotEmpty &&
                              (_controller.query != _text.text.trim() ||
                                  _controller.kind == SearchKind.profile))
                            Padding(
                                padding: const EdgeInsets.all(8),
                                child: UiText(Copy.searchResultsFor0,
                                    args: [_controller.query],
                                    style:
                                        Theme.of(context).textTheme.bodySmall)),
                          Expanded(
                              child: Stack(fit: StackFit.expand, children: [
                            Offstage(
                              offstage: _showSuggestions,
                              child: _showHot
                                  ? AppRefreshSlot(
                                      controller: _hotRefreshController,
                                      child: HotSearchFeed(
                                        api: _hotApi,
                                        onSearch: _searchHotWord,
                                        scrollController: _hotScroll,
                                        tabController: _hotRefreshController.tab,
                                        leading: _showRecent
                                            ? _recentSearches(context)
                                            : null,
                                      ),
                                    )
                                  : SwipeableTabPages<SearchKind>(
                                      tabs: _kinds,
                                      selected: _controller.kind,
                                      onSelected: _selectKind,
                                      pageProgress: _tabPageProgress,
                                      pageBuilder: (context, kind) =>
                                          _results(kind),
                                    ),
                            ),
                            if (_showSuggestions) _suggestionList(context),
                          ])),
                        ]))),
          )));

  Widget _userRow(SearchUser user, {required VoidCallback onTap}) {
    final theme = Theme.of(context);
    return AppPressable(
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          spacing: 12,
          children: [
            CachedAvatar(url: user.avatar),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UserName(name: user.name, identity: user.identity),
                  SafeEmojiText(
                    user.description.isEmpty
                        ? 'UID ${user.uid}'
                        : user.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _relatedUsers(List<SearchUser> users) {
    final theme = Theme.of(context);
    final labelHeight = MediaQuery.textScalerOf(context)
        .scale(theme.textTheme.labelMedium?.fontSize ?? 12);
    return SizedBox(
      height: 66 + labelHeight * 1.3,
      child: ListView.separated(
        key: const ValueKey('search-related-users'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: users.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final user = users[index];
          return Semantics(
            button: true,
            child: AppPressable(
              onPressed: () => _user(user.uid),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: SizedBox(
                  width: 64 + labelHeight,
                  child: Column(
                    spacing: 4,
                    children: [
                      CachedAvatar(url: user.avatar, radius: 22),
                      SafeEmojiText(user.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _results(SearchKind kind) {
    final state = _controller.states[kind]!;
    final query = _controller.queryFor(kind);
    final count = switch (kind) {
      SearchKind.users => state.users.length,
      SearchKind.topics ||
      SearchKind.superTopics =>
        state.topics.length + state.posts.length,
      _ => state.posts.length,
    };
    final isCurrent = kind == _controller.kind;
    final showRecent = _showRecent && isCurrent;
    final showRelated = kind == SearchKind.posts && state.users.isNotEmpty;
    return AppRefreshIndicator(
        controller: _resultRefresh(kind),
        attachToSlot: false,
        onRefresh: _controller.refresh,
        child: AutoPagination(
            enabled: !_showSuggestions &&
                isCurrent &&
                state.attempted &&
                !state.loading &&
                state.error == null &&
                state.hasMore,
            progress: (state, state.filterTime, state.page),
            onLoadMore: _controller.loadMore,
            child: ListView.builder(
                controller: _resultScroll(kind),
                key: kind == SearchKind.history
                    ? ValueKey((kind, query, _controller.advancedFilter))
                    : PageStorageKey((kind, query, _controller.advancedFilter)),
                physics: const AlwaysScrollableScrollPhysics(),
                padding:
                    EdgeInsets.only(top: 12, bottom: _bottomPadding(context)),
                itemCount:
                    count + 1 + (showRecent ? 1 : 0) + (showRelated ? 1 : 0),
                itemBuilder: (context, index) {
                  if (showRecent) {
                    if (index == 0) return _recentSearches(context);
                    index--;
                  }
                  if (showRelated) {
                    if (index == 0) return _relatedUsers(state.users);
                    index--;
                  }
                  if (index == count) return _footer(kind, state, count);
                  if (kind == SearchKind.users) {
                    final user = state.users[index];
                    return _userRow(user, onTap: () => _user(user.uid));
                  }
                  if (kind.showsTopics && index < state.topics.length) {
                    final topic = state.topics[index];
                    return AppRow(
                      leading: CachedAvatar(
                          url: topic.avatar,
                          child: const Icon(Icons.forum_outlined)),
                      title: topic.name,
                      subtitle:
                          topic.description.isEmpty ? null : topic.description,
                      onTap: kind == SearchKind.topics
                          ? () => _searchHotWord(topic.name)
                          : widget.onOpenSuperTopic == null
                              ? null
                              : () => _superTopic(topic.id),
                    );
                  }
                  final post = state.posts[index - state.topics.length];
                  return PostCard(
                      post: post,
                      getJson: widget.api.getJson,
                      onOpen: () => _post(post),
                      onOpenRetweet: _post);
                })));
  }

  Widget _footer(SearchKind kind, SearchState state, int count) {
    if (kind != SearchKind.history &&
        !state.attempted &&
        !state.loading &&
        state.error == null) {
      return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: UiText(Copy.enterASearchTerm)));
    }
    return PaginationFooter(
      loading: state.loading,
      hasMore: state.hasMore,
      error: state.error?.displayMessage,
      diagnosticTag: state.error?.diagnosticTag,
      onLoadMore: _controller.loadMore,
      onRetry: _controller.retry,
      endLabel: count == 0 ? Copy.noResultsFound : Copy.youReAllCaughtUp,
      actions: [
        if (state.error?.needsSession == true && widget.onOpenSession != null)
          AppPillButton(
              onPressed: _login, label: const UiText(Copy.logInOrVerify))
      ],
    );
  }
}

class _CollapsibleWrapParentData extends ContainerBoxParentData<RenderBox> {
  bool visible = true;
}

class _CollapsibleWrap extends MultiChildRenderObjectWidget {
  const _CollapsibleWrap({
    super.key,
    required this.spacing,
    required this.runSpacing,
    required this.collapseRuns,
    required this.expanded,
    required this.textDirection,
    required this.onOverflowChanged,
    super.children,
  });

  final double spacing;
  final double runSpacing;
  final int collapseRuns;
  final bool expanded;
  final TextDirection textDirection;
  final ValueChanged<bool> onOverflowChanged;

  @override
  _CollapsibleWrapRenderBox createRenderObject(BuildContext context) =>
      _CollapsibleWrapRenderBox(
        spacing: spacing,
        runSpacing: runSpacing,
        collapseRuns: collapseRuns,
        expanded: expanded,
        textDirection: textDirection,
        onOverflowChanged: onOverflowChanged,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _CollapsibleWrapRenderBox renderObject,
  ) {
    renderObject
      ..spacing = spacing
      ..runSpacing = runSpacing
      ..collapseRuns = collapseRuns
      ..expanded = expanded
      ..textDirection = textDirection
      ..onOverflowChanged = onOverflowChanged;
  }
}

class _CollapsibleWrapRenderBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CollapsibleWrapParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _CollapsibleWrapParentData> {
  _CollapsibleWrapRenderBox({
    required double spacing,
    required double runSpacing,
    required int collapseRuns,
    required bool expanded,
    required TextDirection textDirection,
    ValueChanged<bool>? onOverflowChanged,
  })  : _spacing = spacing,
        _runSpacing = runSpacing,
        _collapseRuns = collapseRuns,
        _expanded = expanded,
        _textDirection = textDirection,
        _onOverflowChanged = onOverflowChanged;

  double _spacing;
  double get spacing => _spacing;
  set spacing(double value) {
    if (_spacing == value) return;
    _spacing = value;
    markNeedsLayout();
  }

  double _runSpacing;
  double get runSpacing => _runSpacing;
  set runSpacing(double value) {
    if (_runSpacing == value) return;
    _runSpacing = value;
    markNeedsLayout();
  }

  int _collapseRuns;
  int get collapseRuns => _collapseRuns;
  set collapseRuns(int value) {
    if (_collapseRuns == value) return;
    _collapseRuns = value;
    markNeedsLayout();
  }

  bool _expanded;
  bool get expanded => _expanded;
  set expanded(bool value) {
    if (_expanded == value) return;
    _expanded = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  ValueChanged<bool>? _onOverflowChanged;
  set onOverflowChanged(ValueChanged<bool>? value) {
    _onOverflowChanged = value;
  }

  bool? _lastReportedOverflow;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CollapsibleWrapParentData) {
      child.parentData = _CollapsibleWrapParentData();
    }
  }

  ({Size size, bool overflows}) _measureLayout(
    BoxConstraints constraints, {
    required bool applyChildLayout,
  }) {
    final maxWidth =
        constraints.hasBoundedWidth ? constraints.maxWidth : double.infinity;
    final childConstraints = BoxConstraints(maxWidth: maxWidth);
    var x = 0.0;
    var y = 0.0;
    var runHeight = 0.0;
    var run = 1;
    var visibleHeight = 0.0;
    var usedWidth = 0.0;

    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _CollapsibleWrapParentData;
      final childSize = applyChildLayout
          ? (child..layout(childConstraints, parentUsesSize: true)).size
          : child.getDryLayout(childConstraints);

      if (x > 0 && x + childSize.width > maxWidth) {
        run++;
        y += runHeight + _runSpacing;
        x = 0;
        runHeight = 0;
      }

      final isVisible = _expanded || run <= _collapseRuns;
      runHeight = math.max(runHeight, childSize.height);
      if (applyChildLayout) {
        data.visible = isVisible;
        if (isVisible) {
          final dx = _textDirection == TextDirection.rtl && maxWidth.isFinite
              ? maxWidth - x - childSize.width
              : x;
          data.offset = Offset(dx, y);
        }
      }
      if (isVisible) {
        visibleHeight = math.max(visibleHeight, y + runHeight);
        usedWidth = math.max(usedWidth, x + childSize.width);
      }
      x += childSize.width + _spacing;
      child = data.nextSibling;
    }

    final resolvedWidth =
        constraints.hasBoundedWidth ? constraints.maxWidth : usedWidth;
    return (
      size: constraints.constrain(Size(resolvedWidth, visibleHeight)),
      overflows: run > _collapseRuns,
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _measureLayout(constraints, applyChildLayout: false).size;

  @override
  void performLayout() {
    final measured = _measureLayout(constraints, applyChildLayout: true);
    size = measured.size;
    if (_lastReportedOverflow != measured.overflows) {
      _lastReportedOverflow = measured.overflows;
      final callback = _onOverflowChanged;
      if (callback != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          callback(measured.overflows);
        });
      }
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _CollapsibleWrapParentData;
      if (data.visible) {
        context.paintChild(child, data.offset + offset);
      }
      child = data.nextSibling;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var child = lastChild;
    while (child != null) {
      final data = child.parentData! as _CollapsibleWrapParentData;
      if (data.visible) {
        final isHit = result.addWithPaintOffset(
          offset: data.offset,
          position: position,
          hitTest: (result, transformed) =>
              child!.hitTest(result, position: transformed),
        );
        if (isHit) return true;
      }
      child = data.previousSibling;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _CollapsibleWrapParentData;
      if (data.visible) {
        visitor(child);
      }
      child = data.nextSibling;
    }
  }
}
