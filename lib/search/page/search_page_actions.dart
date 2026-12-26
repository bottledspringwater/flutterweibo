import 'dart:async';

import '../../profile/profile_page.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../detail/post_detail_page.dart';
import '../../feed/feed_data.dart';
import '../advanced_search_sheet.dart';
import '../search_api.dart';
import '../search_controller.dart';
import '../search_history_store.dart';
import 'search_page_base.dart';

mixin SearchPageActions on SearchPageStateBase {
  void rebindApi() {
    final previous = search;
    final kind = previous.kind;
    final online = previous.queryFor(SearchKind.posts);
    final filter = previous.advancedFilter;
    final next = WeiboSearchController(api: widget.api);
    search = next;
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

  void submit({SearchKind? target}) {
    if (!sessionCurrent) return;
    FocusScope.of(context).unfocus();
    setState(cancelSuggestions);
    final query = queryText.text.trim();
    if (sharedPost case final post?) {
      unawaited(openSharedPost(post.id));
      return;
    }
    if (globalScope && query.isNotEmpty) {
      unawaited(editRecent((store, uid) => store.record(uid, query)));
    }
    final filters = <String, String>{};
    if (widget.api.profileUid != null) {
      for (final type in profileTypes) {
        filters[type] = '1';
      }
      if (startDate case final date?) {
        filters['starttime'] = '${date.millisecondsSinceEpoch ~/ 1000}';
      }
      if (endDate case final date?) {
        final nextDay = DateTime(date.year, date.month, date.day + 1);
        filters['endtime'] = '${nextDay.millisecondsSinceEpoch ~/ 1000}';
      }
    }
    search.submit(queryText.text, profileFilters: filters, target: target);
  }

  Future<void> openSharedPost(String id) async {
    if (openingSharedPost || !sessionCurrent) return;
    openingSharedPost = true;
    try {
      await openPost(
          WeiboPost(id: id, author: ui(context, Copy.weiboUser), text: ''));
    } finally {
      openingSharedPost = false;
    }
  }

  void cancelSuggestions() {
    suggestionTimer?.cancel();
    suggestionTimer = null;
    suggestionRequest++;
    suggestionData = const SearchSuggestions();
  }

  void editQuery(String _) {
    setState(cancelSuggestions);
    if (!sessionCurrent) return;
    final composing = queryText.value.composing;
    if (composing.isValid && !composing.isCollapsed) return;
    final query = queryText.text.trim();
    if (search.kind == SearchKind.history) {
      unawaited(search.submit(query));
      return;
    }
    if (globalScope && sessionCurrent && query.isEmpty && search.hasSearch) {
      search.clear();
    }
    if (!globalScope ||
        !sessionCurrent ||
        query.isEmpty ||
        sharedPost != null ||
        query == search.query) return;
    final request = suggestionRequest;
    final api = widget.api;
    final uid = widget.historyUid;
    final generation = widget.sessionGeneration?.call();
    bool current() =>
        mounted &&
        sessionCurrent &&
        request == suggestionRequest &&
        queryText.text.trim() == query &&
        uid == widget.historyUid &&
        generation == widget.sessionGeneration?.call();
    suggestionTimer = Timer(const Duration(milliseconds: 450), () async {
      suggestionTimer = null;
      if (!current()) return;
      final result = await api.suggest(query, isCurrent: current);
      if (!current() || result.isEmpty) return;
      setState(() {
        suggestionGeneration = generation;
        suggestionData = result;
      });
    });
  }

  void onReadingHistoryChanged() {
    if (!mounted || !sessionCurrent) return;
    if (search.kind == SearchKind.history) {
      unawaited(search.refresh());
    } else {
      search.states[SearchKind.history]!.attempted = false;
    }
  }

  Future<void> readRecent() async {
    final request = ++historyRead;
    final store = widget.historyStore;
    if (store == null || !sessionCurrent) return;
    final generation = widget.sessionGeneration?.call();
    try {
      final recent = await store.read(widget.historyUid);
      if (mounted &&
          sessionCurrent &&
          request == historyRead &&
          generation == widget.sessionGeneration?.call()) {
        setState(() {
          historyGeneration = generation;
          recentTerms = recent;
          if (recent.isEmpty) {
            recentExpanded = false;
            recentOverflows = false;
          }
        });
      }
    } catch (_) {
      // Search stays available while local storage is unavailable.
    }
  }

  Future<void> editRecent(
      Future<void> Function(SearchHistoryStore, String?) edit) async {
    final store = widget.historyStore;
    if (store == null || !sessionCurrent) return;
    final generation = widget.sessionGeneration?.call();
    try {
      await edit(store, widget.historyUid);
    } catch (_) {
      if (!mounted ||
          !sessionCurrent ||
          generation != widget.sessionGeneration?.call()) return;
      showAppToast(context, l10n(context).searchHistoryUpdateFailed,
          tone: AppToastTone.error);
    }
  }

  Future<void> confirmClearRecent() async {
    final strings = l10n(context);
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
        !sessionCurrent ||
        store != widget.historyStore ||
        uid != widget.historyUid ||
        generation != widget.sessionGeneration?.call()) return;
    await editRecent((store, uid) => store.clear(uid));
  }

  void submitKeyword(String query, {SearchKind? target}) {
    if (!sessionCurrent) return;
    queryText.value = TextEditingValue(
        text: query, selection: TextSelection.collapsed(offset: query.length));
    submit(target: target);
  }

  void clearQuery({bool unfocus = false}) {
    final keepFocus = !unfocus && searchFocus.hasFocus;
    queryText.clear();
    setState(cancelSuggestions);
    if (unfocus) {
      FocusScope.of(context).unfocus();
    } else if (keepFocus) {
      searchFocus.requestFocus();
    }
    search.clear();
  }

  void returnToDiscovery() {
    clearQuery(unfocus: true);
    if (search.kind != SearchKind.posts) {
      unawaited(search.select(SearchKind.posts));
    }
  }

  Future<void> openLogin() async {
    search.resetResults();
    await widget.onOpenSession?.call();
    if (mounted) await search.refresh();
  }

  Future<void> openUser(String uid) async {
    final generation = widget.sessionGeneration?.call();
    if (widget.onOpenUser case final open?) {
      await open(uid);
    } else {
      await Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => ProfilePage(uid: uid, getJson: widget.api.getJson)));
    }
    if (mounted && generation != widget.sessionGeneration?.call()) {
      search.resetResults();
      await search.refresh();
    }
  }

  Future<void> openSuperTopic(String containerId) async {
    final generation = widget.sessionGeneration?.call();
    await widget.onOpenSuperTopic?.call(containerId);
    if (mounted && generation != widget.sessionGeneration?.call()) {
      search.resetResults();
      await search.refresh();
    }
  }

  Future<void> openPost(WeiboPost post) async =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              PostDetailPage(initial: post, api: widget.detailApi)));

  void selectKind(SearchKind kind, {bool haptic = true}) {
    if (!sessionCurrent || kind == search.kind) return;
    if (haptic) unawaited(AppHaptics.selection(context));
    setState(cancelSuggestions);
    unawaited(search.select(kind, localQuery: queryText.text));
  }

  Future<void> openFilters() async {
    if (!sessionCurrent) return;
    final generation = widget.sessionGeneration?.call();
    FocusScope.of(context).unfocus();
    setState(cancelSuggestions);
    final filter =
        await showAdvancedSearchSheet(context, search.advancedFilter);
    if (!mounted ||
        !sessionCurrent ||
        widget.sessionGeneration?.call() != generation ||
        filter == null) return;
    final kind = search.kind;
    final term = queryText.text.trim();
    if (globalScope && term.isNotEmpty && term != search.query) {
      unawaited(editRecent((store, uid) => store.record(uid, term)));
    }
    unawaited(search.setAdvancedFilter(filter, keyword: term));
    if (search.kind != kind) revealSelectedTab();
  }

  void searchHotWord(String query) {
    if (!sessionCurrent) return;
    submitKeyword(query, target: SearchKind.posts);
    revealSelectedTab();
  }
}
