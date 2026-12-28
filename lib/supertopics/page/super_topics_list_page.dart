import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../detail/post_detail_api.dart';
import '../../diagnostics/diagnostic_log.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../../navigation/tab_page_controller.dart';
import '../../navigation/tab_swipe_pages.dart';
import '../../reading/cached_image.dart';
import '../../ui/app_ui.dart';
import '../../widgets/auto_pagination.dart';
import '../../widgets/status_bar_scroll_to_top.dart';
import '../supertopic_actions.dart';
import '../supertopic_api.dart';
import '../supertopic_cache.dart';
import '../super_topic_preferences.dart';

import 'super_topic_detail_page.dart';
import 'topic_shared.dart';

class SuperTopicsPage extends StatefulWidget {
  const SuperTopicsPage({
    super.key,
    required this.api,
    this.uid,
    this.generation,
    this.detailApi,
    this.actions,
    this.cache,
    this.draftStoreForTopic,
    this.initialQuery = '',
    this.onOpenTopic,
    this.embedded = false,
    this.tabController,
  });

  final bool embedded;
  final TabPageController? tabController;
  final SuperTopicApi api;
  final String? uid;
  final Object? Function()? generation;
  final PostDetailApi? detailApi;
  final SuperTopicActionsApi? actions;
  final SuperTopicCache? cache;
  final SuperTopicDraftStoreFactory? draftStoreForTopic;
  final String initialQuery;
  final ValueChanged<SuperTopicSummary>? onOpenTopic;

  @override
  State<SuperTopicsPage> createState() => _SuperTopicsPageState();
}

class _SuperTopicsPageState extends State<SuperTopicsPage> {
  static const _scopeTabs = [false, true];
  final _tabPageProgress = ValueNotifier<double?>(null);
  final _scrolls = <String, ScrollController>{};
  ScrollController _scroll(String key) =>
      _scrolls.putIfAbsent(key, ScrollController.new);
  void _bindTab() => widget.tabController?.attach(this,
      refresh: () => _load(reset: true), scroll: () => _scroll(_key));
  late final _search =
      EmojiSafeTextEditingController(text: widget.initialQuery);
  late String _query = widget.initialQuery.trim();
  bool _followed = SuperTopicPreferences.followedTab.value;
  final _lists = <String, TopicListState>{};
  Object? _ownerGeneration;

  void _discardChangedAccount() {
    if (!mounted || _ownerGeneration == widget.generation?.call()) return;
    setState(() {
      for (final list in _lists.values) {
        list.revision++;
      }
      _lists.clear();
      _list.error = Copy.yourLoginHasChangedTryAgain2;
      _list.attempted = true;
    });
  }

  String get _key =>
      _query.isNotEmpty ? 'search:$_query' : _scopeKey(_followed);
  String _scopeKey(bool followed) => followed ? 'followed' : 'discovery';
  TopicListState get _list => _lists.putIfAbsent(_key, TopicListState.new);

  @override
  void initState() {
    super.initState();
    _bindTab();
    _ownerGeneration = widget.generation?.call();
    unawaited(_load(reset: true));
  }

  @override
  void didUpdateWidget(covariant SuperTopicsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabController != widget.tabController) {
      oldWidget.tabController?.detach(this);
      _bindTab();
    }
    if (oldWidget.uid != widget.uid ||
        oldWidget.api != widget.api ||
        _ownerGeneration != widget.generation?.call()) {
      for (final list in _lists.values) {
        list.revision++;
      }
      _lists.clear();
      _ownerGeneration = widget.generation?.call();
      unawaited(_load(reset: true));
    }
  }

  @override
  void dispose() {
    for (final list in _lists.values) {
      list.revision++;
    }
    widget.tabController?.detach(this);
    for (final scroll in _scrolls.values) {
      scroll.dispose();
    }
    _search.dispose();
    _tabPageProgress.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_ownerGeneration != widget.generation?.call()) {
      _discardChangedAccount();
      return;
    }
    final key = _key;
    final state = _list;
    if (state.loading || (!reset && state.next == null)) return;
    final api = widget.api;
    final uid = widget.uid;
    final generation = widget.generation?.call();
    final revision = ++state.revision;
    bool current() =>
        mounted &&
        revision == state.revision &&
        api == widget.api &&
        uid == widget.uid &&
        generation == widget.generation?.call();
    final query = _query;
    final followed = _followed;
    final cursor = reset ? null : state.next;
    final storeGeneration = widget.cache?.store.generation;
    setState(() {
      state.loading = true;
      state.error = null;
      state.errorDiagnosticTag = null;
      state.retryReset = reset;
    });
    try {
      if (!state.attempted && uid != null && widget.cache != null) {
        try {
          final saved = await widget.cache!.loadList(uid, key);
          if (!current()) return;
          if (saved != null) {
            setState(() {
              state.topics
                  .addEntries(saved.topics.map((t) => MapEntry(t.id, t)));
              state.offline = true;
            });
          }
        } catch (_) {
          // A damaged saved copy must not prevent a live request.
        }
      }
      if (!current()) return;
      final result = query.isNotEmpty
          ? await api.search(query, cursor: cursor)
          : followed
              ? await api.followed(cursor: cursor)
              : await api.discovery(cursor: cursor);
      if (!current()) return;
      setState(() {
        if (reset) {
          state.topics.clear();
          state.seenCursors.clear();
        }
        for (final topic in result.topics) {
          state.topics[topic.id] = topic;
        }
        // Overlapping server pages can contain only already-seen topics.
        // Cursor progress, rather than the deduplicated row count, governs paging.
        state.next = result.next != null &&
                !result.next!.sameAs(cursor) &&
                state.seenCursors.add(cursorKey(result.next!))
            ? result.next
            : null;
        state.offline = false;
      });
      if (uid != null && widget.cache != null && current()) {
        try {
          await widget.cache!.saveListAt(
              uid,
              key,
              SuperTopicListPage(
                  topics: state.topics.values.toList(), next: state.next),
              expectedGeneration: storeGeneration);
        } catch (_) {
          // The server result remains usable if local storage is unavailable.
        }
      }
    } catch (error) {
      if (current()) {
        final classified = classifyUnexpectedError(
          error,
          fallbackMessage: Copy.unableToLoadCheckYourConnectionAnd,
          diagnostics: DiagnosticLog.app,
        );
        setState(() {
          state.error = classified.displayMessage;
          state.errorDiagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      _discardChangedAccount();
      if (current()) {
        setState(() {
          state.loading = false;
          state.attempted = true;
        });
      }
    }
  }

  void _select({bool? followed, String? query}) {
    setState(() {
      if (followed != null) _followed = followed;
      if (query != null) _query = query.trim();
    });
    if (followed != null) {
      unawaited(
          SuperTopicPreferences.setFollowedTab(followed).catchError((Object _) {}));
    }
    if (!_list.attempted && !_list.loading) unawaited(_load(reset: true));
  }

  void _open(SuperTopicSummary topic) {
    if (widget.onOpenTopic case final callback?) {
      callback(topic);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => SuperTopicDetailPage(
              containerId: topic.id,
              api: widget.api,
              uid: widget.uid,
              generation: widget.generation,
              detailApi: widget.detailApi,
              actions: widget.actions,
              cache: widget.cache,
              draftStoreForTopic: widget.draftStoreForTopic,
            )));
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarScrollToTop(
        controller: () => _scroll(_key),
        enabled: !widget.embedded,
        child: Scaffold(
          appBar: widget.embedded
              ? null
              : AppPageBar(title: const UiText(Copy.superTopics)),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(children: [
                Expanded(
                    child: AppSearchField(
                        controller: _search,
                        showClear: _query.isNotEmpty,
                        onSubmitted: (value) => _select(query: value),
                        hintText: ui(context, Copy.superTopicSearchHint),
                        clearTooltip: ui(context, Copy.clear),
                        clearIcon: Icons.clear,
                        onClear: () => _select(query: ''))),
                TextButton(
                    onPressed: () => _select(query: _search.text),
                    child: const UiText(Copy.search)),
              ]),
            ),
            if (_query.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AppSegmentedControl<bool>(
                    value: _followed,
                    page: _tabPageProgress,
                    segments: {
                      false: ui(context, Copy.superTopicDiscover),
                      true: ui(context, Copy.superTopicFollowing),
                    },
                    onChanged: (followed) => _select(followed: followed),
                  ),
                ),
              ),
            Expanded(
              child: _query.isEmpty
                  ? SwipeableTabPages<bool>(
                      tabs: _scopeTabs,
                      selected: _followed,
                      onSelected: (followed) => _select(followed: followed),
                      pageProgress: _tabPageProgress,
                      pageBuilder: (context, followed) =>
                          _topicList(context, _scopeKey(followed)),
                    )
                  : _topicList(context, _key),
            ),
          ]),
        ));
  }

  Widget _topicList(BuildContext context, String key) {
    final state = _lists.putIfAbsent(key, TopicListState.new);
    final topics = state.topics.values.toList();
    final active = key == _key;
    return Column(children: [
      if (state.offline) const OfflineBanner(),
      Expanded(
          child: AppRefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: AutoPagination(
          enabled: active &&
              !state.loading &&
              state.error == null &&
              state.next != null,
          progress: (key, topics.length, state.next),
          onLoadMore: _load,
          child: ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            controller: _scroll(key),
            key: PageStorageKey('supertopics:${widget.uid}:$key'),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: topics.length + 1,
            itemBuilder: (context, index) {
              if (index == topics.length) {
                return PaginationFooter(
                  loading: state.loading,
                  hasMore: state.next != null,
                  error: state.error,
                  diagnosticTag: state.errorDiagnosticTag,
                  onLoadMore: _load,
                  onRetry: () => _load(reset: state.retryReset),
                  endLabel: topics.isEmpty
                      ? Copy.superTopicEmpty
                      : Copy.youReAllCaughtUp,
                );
              }
              final topic = topics[index];
              final summary = [topic.description, ...topic.stats]
                  .where((s) => s.isNotEmpty)
                  .join(' · ');
              return AppRow(
                padding: const EdgeInsets.symmetric(
                    horizontal: appPageGutter, vertical: 8),
                leading: CachedAvatar(
                  url: topic.avatar,
                  child: const Icon(Icons.tag),
                ),
                titleWidget: SafeEmojiText(topic.name),
                subtitleWidget: summary.isEmpty
                    ? null
                    : SafeEmojiText(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                onTap: () => _open(topic),
              );
            },
          ),
        ),
      )),
    ]);
  }
}
