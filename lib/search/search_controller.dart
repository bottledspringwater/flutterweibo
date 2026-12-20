import 'dart:async';

import 'package:flutter/foundation.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../supertopics/supertopic_api.dart';
import 'advanced_search.dart';
import 'search_api.dart';

class SearchState {
  List<WeiboPost> posts = [];
  List<SearchUser> users = [];
  List<SuperTopicSummary> topics = [];
  bool loading = false, attempted = false, hasMore = false, retryRefresh = true;
  int page = 1;
  FeedException? error;
  FeedCursor? cursor;
  DateTime? filterTime;
}

class WeiboSearchController extends ChangeNotifier {
  WeiboSearchController({required this.api});
  final SearchApi api;
  final states = {for (final kind in SearchKind.values) kind: SearchState()};
  String _onlineQuery = '';
  String _localQuery = '';
  String get query => queryFor(kind);
  String queryFor(SearchKind target) =>
      target == SearchKind.history ? _localQuery : _onlineQuery;
  Map<String, String> _profileFilters = const {};
  AdvancedSearchFilter _advancedFilter = const AdvancedSearchFilter();
  AdvancedSearchFilter get advancedFilter => _advancedFilter;
  bool get hasSearch => _canSearch(kind);
  SearchKind kind = SearchKind.posts;
  bool _disposed = false;
  SearchState get current => states[kind]!;

  bool _canSearch(SearchKind target) =>
      target == SearchKind.history ||
      _onlineQuery.isNotEmpty ||
      (target == SearchKind.profile && _profileFilters.isNotEmpty);

  Future<void> submit(String keyword,
      {Map<String, String> profileFilters = const {},
      SearchKind? target}) async {
    final value = keyword.trim();
    final selected = target ?? kind;
    if (_disposed ||
        (selected != SearchKind.history &&
            value.isEmpty &&
            profileFilters.isEmpty)) {
      return;
    }
    kind = selected;
    if (kind == SearchKind.history) {
      _localQuery = value;
      states[kind] = SearchState();
    } else {
      _onlineQuery = value;
      _profileFilters = Map.unmodifiable(profileFilters);
      _resetOnlineResults();
    }
    await _load(kind, refresh: true);
  }

  Future<void> select(SearchKind value, {String? localQuery}) async {
    if (_disposed) return;
    kind = value;
    if (value == SearchKind.history && localQuery != null) {
      final draft = localQuery.trim();
      if (draft != _localQuery) {
        _localQuery = draft;
        states[value] = SearchState();
      }
    } else if (value == SearchKind.history && !current.attempted) {
      _localQuery = _onlineQuery;
    }
    if (value == SearchKind.history ||
        (_canSearch(value) && !current.attempted)) {
      await _load(value, refresh: true);
    } else {
      notifyListeners();
    }
  }

  Future<void> setAdvancedFilter(AdvancedSearchFilter filter,
      {String? keyword}) async {
    if (_disposed) return;
    final nextQuery = keyword?.trim() ?? query;
    final switchToPosts =
        filter.isActive && (kind == SearchKind.users || kind.showsTopics);
    if (!switchToPosts && filter == advancedFilter && nextQuery == query)
      return;
    _advancedFilter = filter;
    if (switchToPosts) kind = SearchKind.posts;
    if (kind == SearchKind.history) {
      _localQuery = nextQuery;
    } else {
      _onlineQuery = nextQuery;
    }
    resetResults();
    await _load(kind, refresh: true);
  }

  Future<void> refresh() => _load(kind, refresh: true);
  Future<void> loadMore() =>
      current.error == null ? _load(kind, refresh: false) : Future.value();
  Future<void> retry() => _load(kind, refresh: current.retryRefresh);

  void clear() {
    if (_disposed) return;
    if (kind == SearchKind.history) {
      unawaited(submit(''));
      return;
    }
    _onlineQuery = '';
    _profileFilters = const {};
    _resetOnlineResults();
    notifyListeners();
  }

  void _resetOnlineResults() {
    for (final key in SearchKind.values) {
      if (key != SearchKind.history) states[key] = SearchState();
    }
  }

  /// Invalidate every outstanding result before login can change identity.
  void resetResults() {
    if (_disposed) return;
    for (final key in SearchKind.values) {
      states[key] = SearchState();
    }
    notifyListeners();
  }

  Future<void> _load(SearchKind target, {required bool refresh}) async {
    final state = states[target]!;
    if (_disposed ||
        !_canSearch(target) ||
        state.loading ||
        (!refresh && !state.hasMore)) {
      return;
    }
    bool current() => !_disposed && identical(states[target], state);
    final keyword = queryFor(target);
    final filter = advancedFilter;
    state.loading = true;
    state.attempted = true;
    state.error = null;
    state.retryRefresh = refresh;
    if (refresh) state.filterTime = DateTime.now();
    final page = refresh ? 1 : state.page;
    notifyListeners();
    try {
      final result = await api.scopedSearch(keyword, target,
          page: page,
          cursor: refresh ? null : state.cursor,
          profileFilters:
              target == SearchKind.profile ? _profileFilters : const {},
          advancedFilter: filter,
          now: state.filterTime);
      if (!current()) return;
      final posts = <String, WeiboPost>{
        if (!refresh)
          for (final post in state.posts) post.id: post
      };
      final users = <String, SearchUser>{
        if (!refresh)
          for (final user in state.users) user.uid: user
      };
      final topics = <String, SuperTopicSummary>{
        if (!refresh)
          for (final topic in state.topics) topic.id: topic
      };
      int count() => switch (target) {
            SearchKind.users => users.length,
            SearchKind.topics ||
            SearchKind.superTopics =>
              topics.length + posts.length,
            _ => posts.length,
          };
      final before = count();
      for (final post in result.posts) {
        posts.putIfAbsent(post.id, () => post);
      }
      for (final user in result.users) {
        users.update(
            user.uid, (previous) => previous.withIdentity(user.identity),
            ifAbsent: () => user);
      }
      for (final topic in result.topics) {
        topics.putIfAbsent(topic.id, () => topic);
      }
      state.posts = posts.values.toList();
      state.users = users.values.toList();
      state.topics = topics.values.toList();
      final nextPage = integer(result.next?.parameters['page']) ?? page + 1;
      state.hasMore = result.hasMore && count() > before && nextPage > page;
      state.cursor = result.next;
      state.page = nextPage;
    } catch (error) {
      if (current()) {
        state.error = classifyUnexpectedError(
          error,
          fallbackMessage: Copy.searchFailedCheckYourConnectionAndTry,
          source: 'search',
          diagnostics: DiagnosticLog.app,
        );
      }
    } finally {
      if (current()) {
        state.loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
