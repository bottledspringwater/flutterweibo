import '../diagnostics/diagnostic_log.dart';
import '../feed/media_viewer_surface.dart';
import '../reading/cached_image.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import '../navigation/tab_page_controller.dart';
import '../navigation/tab_swipe_pages.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/action_composer.dart';
import '../detail/original_post_draft.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/image_viewer.dart';
import '../feed/post_card.dart';
import '../l10n/ui_text.dart';
import '../widgets/auto_pagination.dart';
import 'supertopic_actions.dart';
import 'supertopic_api.dart';
import 'supertopic_cache.dart';
import '../ui/app_ui.dart';

typedef SuperTopicDraftStoreFactory = OriginalPostDraftStore Function(
    String containerId);

String _cursorKey(FeedCursor cursor) {
  final keys = cursor.parameters.keys.toList()..sort();
  return Uri(queryParameters: {
    for (final key in keys) key: cursor.parameters[key]!,
  }).query;
}

Object _actionMessage(Object error) {
  if (error is FeedException) return error.displayMessage;
  if (error is! SuperTopicActionException)
    return Copy.superTopicActionUnavailable;
  final serverMessage = plainText(error.serverMessage ?? '').trim();
  if (error.error == SuperTopicActionFailure.permissionDenied &&
      serverMessage.isNotEmpty) {
    return serverMessage;
  }
  if (error.submitted ||
      error.error == SuperTopicActionFailure.resultUnconfirmed ||
      error.error == SuperTopicActionFailure.previousAction) {
    return Copy.actionFailedCheckTheResultBeforeTrying;
  }
  if (error.error == SuperTopicActionFailure.sessionChanged) {
    return Copy.yourLoginHasChangedReopenTheComposer;
  }
  if (serverMessage.isNotEmpty) return serverMessage;
  return Copy.superTopicActionUnavailable;
}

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

class _TopicListState {
  final topics = <String, SuperTopicSummary>{};
  final seenCursors = <String>{};
  FeedCursor? next;
  bool loading = false, attempted = false, offline = false;
  bool retryReset = true;
  int revision = 0;
  Object? error;
  String? errorDiagnosticTag;
}

class _SuperTopicsPageState extends State<SuperTopicsPage> {
  static const _scopeTabs = [false, true];
  final _tabPageProgress = ValueNotifier<double?>(null);
  final _scrolls = <String, ScrollController>{};
  ScrollController _scroll(String key) =>
      _scrolls.putIfAbsent(key, ScrollController.new);
  void _bindTab() => widget.tabController?.attach(this,
      refresh: () => _load(reset: true), scroll: () => _scroll(_key));
  late final _search = EmojiSafeTextEditingController(text: widget.initialQuery);
  late String _query = widget.initialQuery.trim();
  bool _followed = false;
  final _lists = <String, _TopicListState>{};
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
  _TopicListState get _list => _lists.putIfAbsent(_key, _TopicListState.new);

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
                state.seenCursors.add(_cursorKey(result.next!))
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
              : AppBar(title: const UiText(Copy.superTopics)),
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
    final state = _lists.putIfAbsent(key, _TopicListState.new);
    final topics = state.topics.values.toList();
    final active = key == _key;
    return Column(children: [
      if (state.offline) const _OfflineBanner(),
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

class SuperTopicDetailPage extends StatefulWidget {
  const SuperTopicDetailPage({
    super.key,
    required this.containerId,
    required this.api,
    this.uid,
    this.generation,
    this.detailApi,
    this.actions,
    this.cache,
    this.draftStoreForTopic,
  });

  final String containerId;
  final SuperTopicApi api;
  final String? uid;
  final Object? Function()? generation;
  final PostDetailApi? detailApi;
  final SuperTopicActionsApi? actions;
  final SuperTopicCache? cache;
  final SuperTopicDraftStoreFactory? draftStoreForTopic;

  @override
  State<SuperTopicDetailPage> createState() => _SuperTopicDetailPageState();
}

class _TopicFeedState {
  SuperTopicPage? page;
  final posts = <String, WeiboPost>{};
  final images = <String, PostImage>{};
  final seenCursors = <String>{};
  FeedCursor? next;
  bool loading = false, attempted = false, offline = false;
  bool retryReset = true;
  int revision = 0;
  Object? error;
  String? errorDiagnosticTag;
}

class _SuperTopicDetailPageState extends State<SuperTopicDetailPage> {
  final _channelPageProgress = ValueNotifier<double?>(null);
  final _activeChannelPill = GlobalKey();
  final _feeds = <String, _TopicFeedState>{};
  final _filterParents = <String, String>{};
  late String _selected = widget.containerId;
  SuperTopicPage? _metadata;
  SuperTopicActionState? _actionState;
  bool _acting = false;
  Object? _ownerGeneration;
  int _actionRevision = 0;
  _TopicFeedState get _feed =>
      _feeds.putIfAbsent(_selected, _TopicFeedState.new);

  void _discardChangedAccount() {
    if (!mounted || _ownerGeneration == widget.generation?.call()) return;
    setState(() {
      for (final feed in _feeds.values) {
        feed.revision++;
      }
      _feeds.clear();
      _filterParents.clear();
      _metadata = null;
      _actionState = null;
      _actionRevision++;
      _acting = false;
      _feed.error = Copy.yourLoginHasChangedTryAgain2;
      _feed.attempted = true;
    });
  }

  @override
  void initState() {
    super.initState();
    _ownerGeneration = widget.generation?.call();
    unawaited(_load(reset: true));
  }

  @override
  void didUpdateWidget(covariant SuperTopicDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid ||
        oldWidget.api != widget.api ||
        oldWidget.containerId != widget.containerId ||
        _ownerGeneration != widget.generation?.call()) {
      for (final feed in _feeds.values) {
        feed.revision++;
      }
      _actionRevision++;
      _feeds.clear();
      _filterParents.clear();
      _metadata = null;
      _actionState = null;
      _acting = false;
      _selected = widget.containerId;
      _ownerGeneration = widget.generation?.call();
      unawaited(_load(reset: true));
    }
  }

  @override
  void dispose() {
    _actionRevision++;
    for (final feed in _feeds.values) {
      feed.revision++;
    }
    _channelPageProgress.dispose();
    super.dispose();
  }

  bool _sameScope(SuperTopicApi api, String? uid, Object? generation) =>
      mounted &&
      api == widget.api &&
      uid == widget.uid &&
      generation == widget.generation?.call();

  Future<void> _load({bool reset = false}) async {
    if (_ownerGeneration != widget.generation?.call()) {
      _discardChangedAccount();
      return;
    }
    final container = _selected;
    final state = _feed;
    if (state.loading || (!reset && state.next == null)) return;
    final api = widget.api;
    final uid = widget.uid;
    final generation = widget.generation?.call();
    final revision = ++state.revision;
    bool current() =>
        _sameScope(api, uid, generation) && revision == state.revision;
    final cursor = reset ? null : state.next;
    final storeGeneration = widget.cache?.store.generation;
    setState(() {
      state.loading = true;
      state.error = null;
      state.errorDiagnosticTag = null;
      state.retryReset = reset;
      // Secondary channel/filter switches keep the topic's action state until
      // `_loadActions` resolves; only a reload of the topic itself clears it.
      if (reset && !_acting && container == widget.containerId) {
        _actionState = null;
        _actionRevision++;
      }
    });
    try {
      if (!state.attempted && uid != null && widget.cache != null) {
        try {
          final saved = await widget.cache!.load(uid, container);
          if (!current()) return;
          if (saved != null) {
            setState(() {
              state.page = saved;
              for (final filter in saved.filters) {
                if (filter.containerId != container)
                  _filterParents[filter.containerId] = container;
              }
              state.posts
                  .addEntries(saved.feed.posts.map((p) => MapEntry(p.id, p)));
              state.images.addEntries(
                  saved.mediaImages.map((p) => MapEntry(p.fullUrl, p)));
              state.offline = true;
              if (container == widget.containerId) _metadata = saved;
            });
          }
        } catch (_) {
          // Live reads remain available if a saved copy cannot be decoded.
        }
      }
      if (!current()) return;
      final result = await api.fetch(container, cursor: cursor);
      if (!current()) return;
      setState(() {
        if (reset) {
          state.posts.clear();
          state.images.clear();
          state.seenCursors.clear();
        }
        for (final post in result.feed.posts) {
          state.posts[post.id] = post;
        }
        for (final image in result.mediaImages) {
          state.images[image.fullUrl] = image;
        }
        // A valid new cursor can lead past overlapping or pinned posts even
        // when this page does not increase the number of unique visible rows.
        state.next = result.feed.next != null &&
                !result.feed.next!.sameAs(cursor) &&
                state.seenCursors.add(_cursorKey(result.feed.next!))
            ? result.feed.next
            : null;
        final previous = state.page;
        state.page = SuperTopicPage(
          topic: result.topic.name.isNotEmpty
              ? result.topic
              : previous?.topic ?? result.topic,
          feed: result.feed,
          channels: !reset && result.channels.isEmpty
              ? previous?.channels ?? const []
              : result.channels,
          filters: !reset && result.filters.isEmpty
              ? previous?.filters ?? const []
              : result.filters,
          notice: result.notice ?? (!reset ? previous?.notice : null),
          rules: result.rules ?? (!reset ? previous?.rules : null),
          mediaImages: result.mediaImages,
        );
        for (final filter in result.filters) {
          if (filter.containerId != container)
            _filterParents[filter.containerId] = container;
        }
        state.offline = false;
        if (container == widget.containerId || _metadata == null) {
          _metadata = state.page;
        }
      });
      if (uid != null && widget.cache != null && current()) {
        try {
          await widget.cache!.saveAt(
              uid,
              container,
              SuperTopicPage(
                topic: state.page!.topic,
                feed: FeedPage(
                    posts: state.posts.values.toList(), next: state.next),
                channels: state.page!.channels,
                filters: state.page!.filters,
                notice: state.page!.notice,
                rules: state.page!.rules,
                rawPageInfo: result.rawPageInfo,
                mediaImages: state.images.values.toList(),
              ),
              expectedGeneration: storeGeneration);
        } catch (_) {
          // Cache failure does not turn a successful server read into an error.
        }
      }
      if (current() &&
          reset &&
          (_actionState == null || container == widget.containerId)) {
        unawaited(_loadActions());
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

  Future<void> _loadActions() async {
    if (_acting) return;
    final actions = widget.actions;
    final uid = widget.uid;
    if (actions == null || uid == null) return;
    final generation = widget.generation?.call();
    final revision = ++_actionRevision;
    try {
      final state =
          await actions.readState(widget.containerId, expectedUid: uid);
      if (mounted &&
          revision == _actionRevision &&
          actions == widget.actions &&
          uid == widget.uid &&
          generation == widget.generation?.call()) {
        setState(() => _actionState = state);
      }
    } catch (_) {
      // Unknown permission is represented by disabled actions, never success.
    } finally {
      _discardChangedAccount();
    }
  }

  void _select(String container) {
    setState(() => _selected = container);
    if (!_feed.attempted && !_feed.loading) unawaited(_load(reset: true));
  }

  Future<void> _toggleFollow() async {
    final state = _actionState;
    final actions = widget.actions;
    if (_acting || state == null || actions == null || !state.canFollow) return;
    final unfollowing = state.following == true;
    if (unfollowing) {
      final topicName = (_metadata?.topic.name ?? state.name).trim();
      final confirmed = await showAppConfirmDialog(
        context,
        title: ui(context, Copy.superTopicUnfollowQuestion),
        message: topicName.isEmpty ? null : topicName,
        cancelLabel: ui(context, Copy.cancel),
        confirmLabel: ui(context, Copy.unfollowUser),
        destructive: true,
      );
      if (!mounted || !confirmed) return;
    }
    await _act((s) => actions.setFollowing(s, !unfollowing));
    if (mounted && _actionState?.following == !unfollowing) {
      if (!unfollowing) unawaited(AppHaptics.light(context));
      showAppToast(
        context,
        ui(context,
            unfollowing ? Copy.superTopicUnfollowed : Copy.superTopicFollowing),
        tone: AppToastTone.success,
      );
    }
  }

  Future<void> _act(
      Future<SuperTopicActionResult> Function(SuperTopicActionState)
          action) async {
    final state = _actionState;
    if (_acting || state == null) return;
    final actions = widget.actions;
    final uid = widget.uid;
    final generation = widget.generation?.call();
    final revision = ++_actionRevision;
    bool current() =>
        mounted &&
        revision == _actionRevision &&
        actions == widget.actions &&
        uid == widget.uid &&
        generation == widget.generation?.call();
    setState(() => _acting = true);
    var failed = false;
    try {
      final result = await action(state);
      if (current()) setState(() => _actionState = result.state);
    } catch (error) {
      if (current()) {
        failed = true;
        setState(() => _actionState = null);
        showAppToast(context, ui(context, _actionMessage(error)),
            tone: AppToastTone.error);
      }
    } finally {
      _discardChangedAccount();
      if (current()) {
        setState(() => _acting = false);
        // Re-read the real permission/follow state so actions do not stay
        // disabled after a failed write.
        if (failed) unawaited(_loadActions());
      }
    }
  }

  Future<void> _compose() async {
    final state = _actionState;
    final actions = widget.actions;
    final factory = widget.draftStoreForTopic;
    if (_acting ||
        state == null ||
        !state.canPublish ||
        actions == null ||
        factory == null) return;
    final uid = widget.uid;
    final generation = widget.generation?.call();
    bool current() =>
        mounted && uid == widget.uid && generation == widget.generation?.call();
    void requireCurrent() {
      if (!current()) {
        throw const FeedException(Copy.yourLoginHasChangedReopenTheComposer);
      }
    }

    final store = factory(widget.containerId);
    setState(() => _acting = true);
    var reloaded = false;
    try {
      var draft = await store.load();
      var recoveredMotionPhoto = false;
      requireCurrent();
      try {
        final recovered = await store.recoverPicker(ImagePicker());
        requireCurrent();
        final photos = [...draft.photos];
        var strippedMotion = false;
        for (final photo
            in recovered.take(OriginalPostDraft.maxPhotos - photos.length)) {
          photos.add(await store.savePhoto(photo,
              onMotionPhotoStripped: () => strippedMotion = true));
          requireCurrent();
        }
        if (photos.length != draft.photos.length) {
          draft = draft.copyWith(photos: photos);
          recoveredMotionPhoto = strippedMotion;
          await store.save(draft);
          requireCurrent();
        }
      } catch (_) {
        requireCurrent();
        // An unavailable picker attachment does not discard the existing draft.
      }

      if (!mounted) return;
      Future<void> pendingSave = Future.value();
      var syncToProfile = state.canSyncToProfile;
      Future<void> save(OriginalPostDraft value) {
        final write = pendingSave.then((_) async {
          requireCurrent();
          await store.save(value);
          requireCurrent();
          await store.prune(value);
        });
        pendingSave = write.catchError((Object _) {});
        return write;
      }

      final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => StatefulBuilder(
            builder: (context, setOptionsState) => ActionComposer(
                  title: state.name,
                  submitLabel: Copy.superTopicPublish,
                  recoveredMotionPhoto: recoveredMotionPhoto,
                  original: draft,
                  store: store,
                  showVisibility: false,
                  hasUnsavedOptions: syncToProfile != state.canSyncToProfile,
                  extraOptions: state.canSyncToProfile
                      ? AppSwitchRow(
                          title: ui(context, Copy.superTopicSyncToProfile),
                          value: syncToProfile,
                          onChanged: (value) =>
                              setOptionsState(() => syncToProfile = value),
                        )
                      : null,
                  onDraftChanged: save,
                  onDiscardDraft: () => save(const OriginalPostDraft()),
                  isCurrent: current,
                  getEntitySuggestions: (uri) async {
                    requireCurrent();
                    final result = await actions.postActions.getJson(uri);
                    requireCurrent();
                    return result;
                  },
                  checkPhotoAccess: () async {
                    requireCurrent();
                    await actions.postActions
                        .checkPhotoAccess(expectedUid: state.ownerUid);
                    requireCurrent();
                  },
                  sendOriginal: (value) async {
                    requireCurrent();
                    await pendingSave;
                    requireCurrent();
                    try {
                      await actions.publish(state, value.text,
                          photos: value.photos,
                          syncToProfile: syncToProfile,
                          originalPhotos: value.originalPhotos);
                    } catch (error) {
                      throw FeedException(_actionMessage(error));
                    }
                    await store.save(const OriginalPostDraft());
                    await store.prune(const OriginalPostDraft());
                  },
                )),
      ));
      requireCurrent();
      if (sent == true) {
        reloaded = true;
        await _load(reset: true);
      }
    } catch (error) {
      if (mounted &&
          uid == widget.uid &&
          generation == widget.generation?.call()) {
        showAppToast(context, ui(context, _actionMessage(error)),
            tone: AppToastTone.error);
      }
    } finally {
      _discardChangedAccount();
      if (mounted &&
          uid == widget.uid &&
          generation == widget.generation?.call()) {
        setState(() => _acting = false);
        if (!reloaded) unawaited(_loadActions());
      }
    }
  }

  void _openPost(WeiboPost post) {
    final api = widget.detailApi;
    if (api == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PostDetailPage(initial: post, api: api)));
  }

  void _showText(Object title, String body) {
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
              appBar: AppBar(title: UiText(title)),
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SafeEmojiSelectableText(body),
              ),
            )));
  }

  Widget _topicHeader({
    required SuperTopicPage? page,
    required SuperTopicSummary topic,
    required SuperTopicActionState? action,
    required bool canAct,
  }) {
    final summary = [topic.description, ...topic.stats]
        .where((s) => s.isNotEmpty)
        .join(' · ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppRow(
          padding:
              const EdgeInsets.fromLTRB(appPageGutter, 10, appPageGutter, 8),
          leading: CachedAvatar(
            url: topic.avatar,
            child: const Icon(Icons.tag),
          ),
          titleWidget: SafeEmojiText(topic.name),
          subtitleWidget: summary.isEmpty
              ? null
              : SafeEmojiText(
                  summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
          showChevron: false,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            AppPillButton(
              onPressed:
                  !canAct || action?.canFollow != true ? null : _toggleFollow,
              haptic: false,
              label: UiText(action?.following == true
                  ? Copy.followingUser
                  : Copy.followUser),
            ),
            AppPillButton(
              onPressed: !canAct ||
                      action?.canCheckIn != true ||
                      action?.checkedIn == true
                  ? null
                  : () => _act(widget.actions!.checkIn),
              label: UiText(action?.checkedIn == true
                  ? Copy.superTopicCheckedIn
                  : Copy.superTopicCheckIn),
            ),
            if (page?.notice case final notice? when notice.isNotEmpty)
              AppPillButton(
                onPressed: () => _showText(Copy.superTopicNotice, notice),
                label: const UiText(Copy.superTopicNotice),
              ),
            if (page?.rules case final rules? when rules.isNotEmpty)
              AppPillButton(
                onPressed: () => _showText(Copy.superTopicRules, rules),
                label: const UiText(Copy.superTopicRules),
              ),
          ]),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _feed;
    final page = _metadata;
    final topic = page?.topic;
    final action = _actionState;
    final canAct = !_acting &&
        !state.offline &&
        state.error == null &&
        _ownerGeneration == widget.generation?.call();
    final channels = <String, SuperTopicChannel>{
      for (final c in [
        ...?page?.channels,
        ...?(state.page?.filters.isNotEmpty == true
            ? state.page?.filters
            : _feeds[_filterParents[_selected]]?.page?.filters)
      ])
        c.containerId: c,
    };
    final channelIds = channels.keys.toList();
    // A topic's entry container can be the default channel under a shorter ID.
    final defaultChannel = channelIds.firstOrNull;
    final selectedChannel =
        _selected == widget.containerId && !channels.containsKey(_selected)
            ? defaultChannel ?? _selected
            : _selected;
    if (!channelIds.contains(selectedChannel)) channelIds.add(selectedChannel);
    return Scaffold(
      appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: GlassCircleButton.maybeLeadingOf(context),
          title: topic == null || topic.name.isEmpty
              ? const UiText(Copy.superTopics)
              : SafeEmojiText(topic.name)),
      body: NestedScrollView(
        headerSliverBuilder: (context, _) => [
          if (topic != null)
            SliverToBoxAdapter(
              child: _topicHeader(
                page: page,
                topic: topic,
                action: action,
                canAct: canAct,
              ),
            ),
        ],
        body: Column(children: [
          if (channels.isNotEmpty)
            ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(children: [
                    for (final channel in channels.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: AppPillButton(
                          key: selectedChannel == channel.containerId
                              ? _activeChannelPill
                              : null,
                          label: SafeEmojiText(channel.name),
                          selected: selectedChannel == channel.containerId,
                          onPressed: () => _select(channel.containerId),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          Expanded(
            child: channels.length > 1
                ? SwipeableTabPages<String>(
                    tabs: channelIds,
                    selected: selectedChannel,
                    pageProgress: _channelPageProgress,
                    onSelected: (channel) {
                      _select(channel);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (_activeChannelPill.currentContext
                            case final pill?) {
                          unawaited(Scrollable.ensureVisible(pill,
                              alignment: .5,
                              duration: appReduceMotion(pill)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 220)));
                        }
                      });
                    },
                    pageBuilder: (context, channel) => _channelList(
                      context,
                      channel == defaultChannel && !_feeds.containsKey(channel)
                          ? widget.containerId
                          : channel,
                    ),
                  )
                : _channelList(context, _selected),
          ),
        ]),
      ),
      floatingActionButton: topic == null
          ? null
          : AppPillButton(
              prominent: true,
              onPressed: !canAct ||
                      action?.canPublish != true ||
                      widget.draftStoreForTopic == null
                  ? null
                  : _compose,
              icon: Icons.edit_outlined,
              label: const UiText(Copy.superTopicPublish),
            ),
    );
  }

  Widget _channelList(BuildContext context, String container) {
    final state = _feeds[container] ?? _TopicFeedState();
    final posts = state.posts.values.toList();
    final images = state.images.values.toList();
    final active = container == _selected;
    return Column(children: [
      if (state.offline) const _OfflineBanner(),
      Expanded(
          child: AppRefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: AutoPagination(
          enabled: active &&
              !state.loading &&
              state.error == null &&
              state.next != null,
          progress: (container, posts.length, images.length, state.next),
          onLoadMore: _load,
          child: ListView.builder(
            key: PageStorageKey('supertopic:${widget.uid}:$container'),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: posts.length + 1 + (images.isEmpty ? 0 : 1),
            itemBuilder: (context, index) {
              if (images.isNotEmpty && index == 0) {
                return GridView.builder(
                  primary: false,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 4,
                      mainAxisSpacing: 4),
                  itemCount: images.length,
                  itemBuilder: (context, imageIndex) => InkWell(
                    key: ValueKey(
                        'supertopic-image-${images[imageIndex].fullUrl}'),
                    onTap: () => Navigator.of(context).push(
                        MediaViewerRoute<void>(
                            builder: (_) => ImageViewer(
                                images: images, initialIndex: imageIndex))),
                    child: CachedImage(images[imageIndex].thumbnailUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.broken_image_outlined)),
                  ),
                );
              }
              final postIndex = index - (images.isEmpty ? 0 : 1);
              return postIndex == posts.length
                  ? PaginationFooter(
                      loading: state.loading,
                      hasMore: state.next != null,
                      error: state.error,
                      diagnosticTag: state.errorDiagnosticTag,
                      onLoadMore: _load,
                      onRetry: () => _load(reset: state.retryReset),
                      endLabel: posts.isEmpty && images.isEmpty
                          ? Copy.noPostsYet
                          : Copy.youReAllCaughtUp,
                    )
                  : PostCard(
                      key: ValueKey(posts[postIndex].id),
                      post: posts[postIndex],
                      timelineImages: true,
                      getJson: widget.detailApi?.getJson,
                      onOpen: widget.detailApi == null
                          ? null
                          : () => _openPost(posts[postIndex]),
                      onOpenRetweet:
                          widget.detailApi == null ? null : _openPost,
                    );
            },
          ),
        ),
      )),
    ]);
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();
  @override
  Widget build(BuildContext context) => const Padding(
      padding: EdgeInsets.all(8), child: UiText(Copy.superTopicOffline));
}
