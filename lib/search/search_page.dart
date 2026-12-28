import 'package:flutter/foundation.dart' show ValueListenable;
import 'dart:async';

import '../widgets/status_bar_scroll_to_top.dart';
import '../navigation/tab_page_controller.dart';
import '../navigation/tab_swipe_pages.dart';
import '../l10n/ui_text.dart';
import '../ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../detail/post_detail_api.dart';
import 'hot_search_api.dart';
import 'hot_search_feed.dart';
import 'hot_search_preferences.dart';
import 'search_api.dart';
import 'search_history_store.dart';
import 'page/search_page_actions.dart';
import 'page/search_page_banner.dart';
import 'page/search_page_base.dart';
import 'page/search_page_results.dart';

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

class _SearchPageState extends SearchPageStateBase
    with SearchPageActions, SearchPageBanner, SearchPageResults {
  @override
  void initState() {
    super.initState();
    bindTab();
    widget.historyStore?.addListener(readRecent);
    widget.readingHistoryRevision?.addListener(onReadingHistoryChanged);
    readRecent();
    if (kinds.contains(widget.initialKind)) {
      unawaited(search.select(widget.initialKind!,
          localQuery: widget.initialQuery ?? ''));
      revealSelectedTab();
    }
    if (widget.api.profileUid != null) search.select(SearchKind.profile);
    final query = widget.initialQuery?.trim();
    if (query != null && query.isNotEmpty) {
      queryText.text = query;
      if (search.kind == SearchKind.history) return;
      if (sharedPost == null) {
        search.submit(query);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && queryText.text == query) submit();
        });
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final slot = AppRefreshSlot.maybeOf(context);
    if (identical(slot, shellRefresh)) return;
    shellRefresh?.setFallback(null);
    shellRefresh = slot;
    slot?.setFallback(manualRefreshActive);
  }

  @override
  void deactivate() {
    shellRefresh?.setFallback(null);
    shellRefresh = null;
    super.deactivate();
  }

  @override
  void didUpdateWidget(covariant SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.historyStore != widget.historyStore) {
      oldWidget.historyStore?.removeListener(readRecent);
      widget.historyStore?.addListener(readRecent);
    }
    if (oldWidget.readingHistoryRevision != widget.readingHistoryRevision) {
      oldWidget.readingHistoryRevision?.removeListener(onReadingHistoryChanged);
      widget.readingHistoryRevision?.addListener(onReadingHistoryChanged);
    }
    final generation = widget.sessionGeneration?.call();
    final apiChanged = !sameSearchApi(oldWidget.api, widget.api);
    if (widget.api.getJson != hotApi.getJson) {
      hotApi = HotSearchApi(widget.api.getJson);
    }
    if (apiChanged) rebindApi();
    if (oldWidget.historyStore != widget.historyStore ||
        oldWidget.historyUid != widget.historyUid ||
        observedGeneration != generation) {
      observedGeneration = generation;
      recentTerms = const [];
      recentExpanded = false;
      recentOverflows = false;
      cancelSuggestions();
      readRecent();
      if (!apiChanged) {
        // Results fetched under the previous identity must not stay visible.
        search.resetResults();
        if (search.hasSearch) unawaited(search.refresh());
      }
    }
    if (oldWidget.tabController != widget.tabController) {
      oldWidget.tabController?.detach(this);
      bindTab();
    }
    if (!kinds.contains(search.kind)) {
      unawaited(search.select(kinds.first));
    }
  }

  @override
  void dispose() {
    widget.tabController?.detach(this);
    for (final scroll in scrolls.values) {
      scroll.dispose();
    }
    widget.historyStore?.removeListener(readRecent);
    widget.readingHistoryRevision?.removeListener(onReadingHistoryChanged);
    cancelSuggestions();
    suggestionScroll.dispose();
    hotScroll.dispose();
    hotRefreshController.tab.dispose();
    tabPageProgress.dispose();
    searchFocus.dispose();
    queryText.dispose();
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: search,
      builder: (context, _) {
        final interceptBack =
            !widget.embedded && canReturnToDiscovery && search.hasSearch;
        final scaffold = StatusBarScrollToTop(
            controller: () => activeScroll,
            enabled: !widget.embedded,
            child: Scaffold(
              appBar: searchBanner(context),
              body: SafeArea(
                  top: false,
                  bottom: !widget.embedded,
                  child: LayoutBuilder(
                      builder: (context, constraints) => Column(children: [
                            if (widget.api.profileUid != null)
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                    maxHeight: constraints.maxHeight * .65),
                                child: advancedSearch(context),
                              ),
                            if (sharedPost case final post?)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                    appPageGutter, 6, appPageGutter, 8),
                                child: AppSection(children: [
                                  AppRow(
                                    icon: Icons.link,
                                    title: l10n(context).searchOpenSharedPost,
                                    value: post.slug,
                                    haptic: false,
                                    onTap: submit,
                                  ),
                                ]),
                              ),
                            if (!suggestionsVisible &&
                                search.query.isNotEmpty &&
                                (search.query != queryText.text.trim() ||
                                    search.kind == SearchKind.profile))
                              Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: appPageGutter, vertical: 8),
                                  child: UiText(Copy.searchResultsFor0,
                                      args: [search.query],
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall)),
                            Expanded(
                                child: Stack(fit: StackFit.expand, children: [
                              Offstage(
                                offstage: suggestionsVisible,
                                child: hotVisible
                                    ? AppRefreshSlot(
                                        controller: hotRefreshController,
                                        child: HotSearchFeed(
                                          api: hotApi,
                                          onSearch: searchHotWord,
                                          scrollController: hotScroll,
                                          tabController:
                                              hotRefreshController.tab,
                                          initialCategory: hotBoard,
                                          onCategoryChanged: (board) {
                                            hotBoard = board;
                                            unawaited(
                                                HotSearchPreferences.setBoard(
                                                        board)
                                                    .catchError((Object _) {}));
                                          },
                                          leading: recentVisible
                                              ? recentSearches(context)
                                              : null,
                                        ),
                                      )
                                    : SwipeableTabPages<SearchKind>(
                                        tabs: kinds,
                                        selected: search.kind,
                                        onSelected: (kind) =>
                                            selectKind(kind, haptic: false),
                                        pageProgress: tabPageProgress,
                                        pageBuilder: (context, kind) =>
                                            resultsFor(kind),
                                      ),
                              ),
                              if (suggestionsVisible) suggestionList(context),
                            ])),
                          ]))),
            ));
        if (widget.embedded) return scaffold;
        return PopScope<void>(
          canPop: !interceptBack,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && interceptBack) returnToDiscovery();
          },
          child: scaffold,
        );
      });
}
