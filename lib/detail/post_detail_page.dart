import '../sharing/share_content.dart';
import '../sharing/share_menu.dart';
import '../identity/user_name.dart';
import '../profile/profile_navigation.dart';
import '../reading/cached_image.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../ui/app_glass.dart';
import '../widgets/auto_pagination.dart';
import '../feed/keyword_filters.dart';
import '../feed/filtered_content.dart';
import 'dart:async';
import '../reading/reading_history.dart';
import '../l10n/ui_text.dart';
import '../l10n/app_localizations.dart';
import '../reading/reading_store.dart';
import '../reading/media_cache.dart';
import '../reading/offline_library.dart';
import '../emoji/emoji_text.dart';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';
import 'text_translation.dart';
import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import '../feed/post_card.dart';
import 'post_detail_api.dart';
import 'comment_images.dart';
import 'entry_meta_line.dart';
import 'detail_reading.dart';
import '../reading/reading_position.dart';
import '../feed/feed_list.dart' show ReadingFeedButton;
import 'post_actions.dart';
import 'original_post_draft.dart';
import 'post_visibility.dart';
import 'post_action_button.dart';
import 'detail_action_bar_settings.dart';
import 'action_composer.dart';
import 'comment_like_menu.dart';
import '../ui/app_ui.dart';
import '../ui/app_theme_data.dart'
    show appCardDividerColor, appCardDividerThickness, appInputRadius;
import '../navigation/home_board_navigation.dart' show HomeStyleTabs;

class DetailNotificationTarget {
  const DetailNotificationTarget({
    required this.tab,
    required this.entry,
  });

  final DetailTab tab;
  final DetailEntry entry;
}

class PostDetailPage extends StatefulWidget {
  const PostDetailPage({
    super.key,
    required this.initial,
    required this.api,
    this.notificationTarget,
    this.focusCommentId,
    this.focusParentCommentId,
    this.focusParent,
  });
  final WeiboPost initial;
  final PostDetailApi api;
  final DetailNotificationTarget? notificationTarget;

  /// A sub-comment (楼中楼) to reveal inline under [focusParentCommentId].
  final String? focusCommentId;
  final String? focusParentCommentId;

  /// Optional seed for the parent comment while the comment list loads.
  final DetailEntry? focusParent;
  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

enum _PostMenuAction {
  favorite,
  edit,
  pin,
  visibility,
  delete,
  saveOffline,
  removeOffline,
  translate,
}

class _EntryState {
  final entries = <DetailEntry>[];
  bool loading = false, attempted = false, hasMore = true;
  bool retryRefresh = false;
  int page = 1;
  DetailOrder order = DetailOrder.hot;
  FeedCursor? cursor;
  int requestVersion = 0;
  double offset = 0;
  ReadingPosition? returnPosition;
  ReadingPosition? upwardAnchor;
  bool returnDismissed = false;
  double? dismissedAtPixels;
  Object? error;
}

class _PostDetailPageState extends State<PostDetailPage>
    with WidgetsBindingObserver {
  static const _upwardReturnThreshold = 120.0;
  static const _returnClearTolerance = 40.0;
  static const _persistMinPixels = 120.0;

  final _scroll = ScrollController();
  final _readingViewport = ReadingViewport();
  final _lists = {for (final tab in DetailTab.values) tab: _EntryState()};
  late DetailTab _selected = widget.focusParentCommentId != null
      ? DetailTab.comments
      : widget.notificationTarget?.tab ?? DetailTab.comments;
  final _notificationKey = GlobalKey();
  // Bumped on every user-driven scroll so an inline seek can stand down.
  final _userScrolls = ValueNotifier<int>(0);
  Timer? _notificationHighlight;
  bool _highlightNotification = true;
  bool _revealingNotification = false;
  PostDetail? _detail;
  bool _loading = false;
  bool _mutating = false;
  bool _menuActionInProgress = false;
  bool? _likedOverride;
  int _likeWriteVersion = 0;
  bool? _favoriteOverride;
  bool get _favorited => _favoriteOverride ?? _detail?.favorited ?? false;
  bool? get _liked =>
      _likedOverride ?? _detail?.liked ?? _post.liked ?? widget.initial.liked;
  Object? _error;
  WeiboPost get _post {
    final post = _detail?.post ?? widget.initial;
    final audience = _localStore?.audiences.value[post.id];
    var value = audience != null &&
            audience.observedAt > (post.visibilityObservedAt ?? 0)
        ? applyPostAudience(post, audience)
        : post;
    final pin = _localStore?.pins.value[value.id];
    if (pin != null && pin.observedAt > (value.pinnedObservedAt ?? 0)) {
      value = applyPostPin(value, pin);
    }
    return value;
  }

  bool _historyRecorded = false;
  String? _ownerUid;
  bool _ownerChecked = false;
  bool _openingPostMenu = false;
  String? _localOwner;
  ReadingStore? _localStore;
  DetailReading? _detailReading;
  Map<String, DetailReadingEntry> _offeredReading = {};
  final _resumeDismissedScopes = <String>{};
  DetailReadingEntry? _pendingReading;
  Timer? _readingTimer;
  int _readingRevision = 0;
  bool _restoringReading = false,
      _returning = false,
      _readingGesture = false,
      _hasBrowsed = false,
      _jumpingProgrammatically = false;
  double? _lastScrollPixels;

  void _pinChanged() {
    if (mounted) setState(() {});
  }

  AppLocalizations _strings(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

  bool _supportsReadingMemory(DetailTab tab) =>
      tab == DetailTab.reposts || tab == DetailTab.comments;

  String _entryViewportId(DetailTab tab, String id) => '${tab.name}:$id';

  String? _focusedIdFor(DetailTab tab) {
    final parentId = tab == DetailTab.comments ? widget.focusParentCommentId : null;
    final target = parentId != null ? null : widget.notificationTarget;
    final focused = target != null && target.tab == tab ? target : null;
    return parentId ?? focused?.entry.id;
  }

  List<DetailEntry> _rowsFor(DetailTab tab) {
    final state = _lists[tab]!;
    final focusedId = _focusedIdFor(tab);
    return focusedId == null
        ? state.entries
        : state.entries.where((entry) => entry.id != focusedId).toList();
  }

  List<String> _rowIdsFor(DetailTab tab) => [
        for (final entry in _rowsFor(tab)) _entryViewportId(tab, entry.id),
      ];

  ReadingPosition? _captureCurrentReadingPosition([DetailTab? tab]) {
    final target = tab ?? _selected;
    if (!_supportsReadingMemory(target) || !_scroll.hasClients) return null;
    final state = _lists[target]!;
    if (state.entries.isEmpty) return null;
    return _readingViewport.capture(_scroll, _rowIdsFor(target));
  }

  DetailReadingEntry? get _resumeEntry {
    if (!_supportsReadingMemory(_selected) ||
        _restoringReading ||
        _returning ||
        _lists[_selected]!.returnPosition != null ||
        _focusedIdFor(_selected) != null) {
      return null;
    }
    if (_selected == DetailTab.reposts) {
      final entry = _offeredReading['reposts'];
      if (entry == null || _resumeDismissedScopes.contains(entry.scope)) {
        return null;
      }
      return entry;
    }
    final order = _lists[DetailTab.comments]!.order;
    final currentScope = DetailReadingEntry.scopeFor(DetailTab.comments, order);
    final preferred = _offeredReading[currentScope];
    if (preferred != null && !_resumeDismissedScopes.contains(preferred.scope)) {
      return preferred;
    }
    final altOrder =
        order == DetailOrder.hot ? DetailOrder.time : DetailOrder.hot;
    final altScope = DetailReadingEntry.scopeFor(DetailTab.comments, altOrder);
    final fallback = _offeredReading[altScope];
    if (fallback != null && !_resumeDismissedScopes.contains(fallback.scope)) {
      return fallback;
    }
    return null;
  }

  Future<void> _loadDetailReading(DetailReading reading) async {
    await reading.load();
    if (!mounted || !identical(_detailReading, reading) || !reading.isCurrent) {
      return;
    }
    final browsedScope = _hasBrowsed &&
            _supportsReadingMemory(_selected) &&
            _scroll.hasClients &&
            _scroll.position.hasContentDimensions &&
            _scroll.position.pixels > _persistMinPixels
        ? DetailReadingEntry.scopeFor(_selected, _lists[_selected]!.order)
        : null;
    setState(() {
      _offeredReading = {
        for (final entry in reading.entries.entries)
          if (entry.value.entries.isNotEmpty &&
              entry.value.position.pixels > _persistMinPixels &&
              entry.key != browsedScope &&
              !_resumeDismissedScopes.contains(entry.key))
            entry.key: entry.value,
      };
    });
  }

  void _captureReading({bool fromDispose = false}) {
    final reading = _detailReading;
    if (reading == null ||
        !reading.isCurrent ||
        !_supportsReadingMemory(_selected) ||
        _restoringReading ||
        _returning ||
        _revealingNotification ||
        _jumpingProgrammatically ||
        (!fromDispose && ModalRoute.of(context)?.isCurrent == false)) {
      return;
    }
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    if (_scroll.position.pixels <= _persistMinPixels) return;
    final state = _lists[_selected]!;
    if (state.entries.isEmpty) return;
    final position = _captureCurrentReadingPosition(_selected);
    if (position == null) return;
    _pendingReading = DetailReadingEntry.bounded(
      scope: DetailReadingEntry.scopeFor(_selected, state.order),
      tab: _selected,
      order: _selected == DetailTab.comments ? state.order : null,
      position: position,
      entries: List<DetailEntry>.of(state.entries),
      page: state.page,
      hasMore: state.hasMore,
      cursor: state.cursor,
    );
  }

  void _commitReading() {
    _readingTimer?.cancel();
    final entry = _pendingReading;
    final reading = _detailReading;
    _pendingReading = null;
    if (entry != null && reading != null && reading.isCurrent) {
      unawaited(reading.remember(entry).catchError((Object _) {}));
    }
  }

  void _dismissResume(DetailReadingEntry entry) {
    unawaited(AppHaptics.selection(context));
    setState(() {
      _resumeDismissedScopes.add(entry.scope);
      _offeredReading.remove(entry.scope);
    });
  }

  Future<void> _resumeReading() async {
    final entry = _resumeEntry;
    if (entry == null || _restoringReading || _returning) return;
    unawaited(AppHaptics.light(context));
    _commitReading();
    final revision = ++_readingRevision;
    final state = _lists[entry.tab]!;
    state.requestVersion++;
    setState(() {
      _selected = entry.tab;
      _restoringReading = true;
      if (entry.tab == DetailTab.comments && entry.order != null) {
        state.order = entry.order!;
      }
      state.entries
        ..clear()
        ..addAll(entry.entries);
      state.page = entry.page;
      state.hasMore = entry.hasMore;
      state.cursor = entry.cursor;
      state.attempted = true;
      state.loading = false;
      state.error = null;
      state.returnPosition = null;
      state.upwardAnchor = null;
      state.returnDismissed = false;
      state.dismissedAtPixels = null;
    });
    final restored = await _readingViewport.restore(
      entry.position,
      _scroll,
      _rowIdsFor(entry.tab),
      isCurrent: () =>
          mounted && revision == _readingRevision && _selected == entry.tab,
    );
    if (!mounted) return;
    setState(() {
      _restoringReading = false;
      if (restored && revision == _readingRevision) {
        _offeredReading.remove(entry.scope);
      }
    });
    if (restored && revision == _readingRevision) {
      _hasBrowsed = true;
      if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
        state.offset = _scroll.offset;
        _lastScrollPixels = _scroll.offset;
        state.upwardAnchor = _captureCurrentReadingPosition(entry.tab);
      }
      _captureReading();
      _commitReading();
    }
  }

  void _dismissReturnToReading() {
    unawaited(AppHaptics.selection(context));
    final state = _lists[_selected]!;
    setState(() {
      state.returnPosition = null;
      state.upwardAnchor = null;
      state.returnDismissed = true;
      state.dismissedAtPixels = _scroll.hasClients &&
              _scroll.position.hasContentDimensions
          ? math.max(_scroll.position.pixels, _scroll.position.minScrollExtent)
          : null;
    });
  }

  Future<void> _returnToReading() async {
    final tab = _selected;
    if (!_supportsReadingMemory(tab) || _returning || _restoringReading) return;
    final state = _lists[tab]!;
    final saved = state.returnPosition;
    if (saved == null) return;
    unawaited(AppHaptics.light(context));
    final revision = ++_readingRevision;
    setState(() => _returning = true);
    final restored = await _readingViewport.restore(
      saved,
      _scroll,
      _rowIdsFor(tab),
      isCurrent: () =>
          mounted && revision == _readingRevision && _selected == tab,
    );
    if (!mounted) return;
    setState(() {
      _returning = false;
      if (restored && revision == _readingRevision) {
        state.returnPosition = null;
        state.upwardAnchor = null;
        state.returnDismissed = false;
        state.dismissedAtPixels = null;
      }
    });
    if (restored && revision == _readingRevision) {
      if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
        _lastScrollPixels = _scroll.position.pixels;
        state.offset = _scroll.position.pixels;
        state.upwardAnchor = _captureCurrentReadingPosition(tab);
      }
      _captureReading();
      _commitReading();
    }
  }

  void _updateScrollState() {
    if (!mounted || !_scroll.hasClients || !_scroll.position.hasContentDimensions) {
      return;
    }
    final position = _scroll.position;
    final pixels = position.pixels;
    final prev = _lastScrollPixels;
    _lastScrollPixels = pixels;
    final state = _lists[_selected]!;
    if (_returning ||
        _restoringReading ||
        _jumpingProgrammatically ||
        _revealingNotification ||
        !_supportsReadingMemory(_selected) ||
        state.entries.isEmpty) {
      return;
    }

    final clampedPixels = math.max(pixels, position.minScrollExtent);
    final saved = state.returnPosition;
    if (saved != null) {
      if (prev != null &&
          pixels > prev &&
          clampedPixels >= saved.pixels - _returnClearTolerance) {
        setState(() {
          state.returnPosition = null;
          state.upwardAnchor = null;
        });
      }
      return;
    }

    if (state.returnDismissed) {
      final baseline = state.dismissedAtPixels;
      if (baseline == null || clampedPixels < baseline) {
        state.dismissedAtPixels = clampedPixels;
      } else if (clampedPixels > baseline + 60) {
        state.returnDismissed = false;
        state.dismissedAtPixels = null;
      }
      return;
    }

    if (prev != null && pixels > prev + 1) {
      if (state.upwardAnchor != null &&
          clampedPixels > state.upwardAnchor!.pixels + 20) {
        state.upwardAnchor = null;
      }
      return;
    }

    if (prev != null && pixels < prev) {
      final anchor = state.upwardAnchor ??= _captureCurrentReadingPosition();
      if (anchor != null &&
          anchor.pixels - clampedPixels >= _upwardReturnThreshold) {
        setState(() {
          state.returnPosition = anchor;
          state.upwardAnchor = null;
        });
      }
    }
  }

  Future<void> _saveOffline(ReadingStore store, String uid) async {
    final strings = AppLocalizations.of(context)!;
    final generation = store.generation;
    final post = _post;
    showAppToast(context, strings.offlineDownloading,
        tone: AppToastTone.neutral);
    try {
      await store.library.download(uid, post,
          refresh: (id) async =>
              (await widget.api.fetchPost(id, initial: post)).post);
    } catch (error) {
      if (mounted && store.isCurrent(uid, generation)) {
        showAppToast(
            context,
            error is OfflineStorageFull
                ? strings.offlineStorageFull
                : strings.offlineSaveFailed,
            tone: AppToastTone.error);
      }
    }
  }

  Future<void> _removeOffline(
      ReadingStore store, String uid, bool Function() current) async {
    final strings = AppLocalizations.of(context)!;
    final id = _post.id;
    final generation = store.generation;
    final confirmed = await showAppConfirmDialog(context,
        title: strings.offlineRemoveDownload,
        message: strings.readingRemoveDownloadImpact,
        cancelLabel: strings.cancel,
        confirmLabel: strings.readingRemove,
        destructive: true);
    if (!confirmed || !current()) return;
    try {
      await store.library.removeDownload(uid, id, generation: generation);
      if (current()) {
        showAppToast(context, strings.readingRemoved,
            tone: AppToastTone.success);
      }
    } catch (_) {
      if (current()) {
        showAppToast(context, strings.readingRemoveFailed,
            tone: AppToastTone.error);
      }
    }
  }

  Future<void> _loadOwner(PostActionsApi actions) async {
    final generation = actions.generation?.call();
    try {
      final json =
          await actions.getJson(Uri.https('m.weibo.cn', '/api/config'));
      final data = asMap(json['data']);
      final uid = '${data['uid'] ?? ''}';
      if (mounted &&
          generation == actions.generation?.call() &&
          weiboFlag(data['login']) == true &&
          RegExp(r'^[1-9]\d*$').hasMatch(uid)) {
        setState(() => _ownerUid = uid);
      }
    } catch (_) {
      // Read-only and unknown-identity views never offer ownership actions.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final local = ReadingScope.of(context);
    if (!identical(_localStore, local)) {
      _localStore?.pins.removeListener(_pinChanged);
      _localStore = local;
      local?.pins.addListener(_pinChanged);
    }
    if (local?.owner.value case final uid?) _localOwner = uid;
    if (!_ownerChecked) {
      final actions = PostActions.maybeOf(context);
      if (actions != null) {
        _ownerChecked = true;
        unawaited(_loadOwner(actions));
      }
    }
    if (_localStore != null &&
        _localOwner != null &&
        widget.initial.id.isNotEmpty &&
        (_detailReading == null ||
            !identical(_detailReading!.store, _localStore) ||
            _detailReading!.owner != _localOwner)) {
      _detailReading?.dispose();
      final reading =
          DetailReading(_localStore!, _localOwner!, widget.initial.id);
      _detailReading = reading;
      _offeredReading = {};
      _resumeDismissedScopes.clear();
      unawaited(_loadDetailReading(reading));
    }
    if (!_historyRecorded) {
      final store = ReadingScope.of(context);
      if (store?.owner.value case final uid?) {
        _historyRecorded = true;
        if (widget.initial.authorUid?.trim() != uid) {
          unawaited(store!.record(uid, widget.initial));
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_updateScrollState);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.isCurrentOf(context) != false) {
        unawaited(AppHaptics.tap(context));
      }
    });
    final post = Future<void>.microtask(_loadPost);
    final entries = _loadEntries(_selected);
    if (widget.notificationTarget case final target?) {
      unawaited(_revealNotification(target, post, entries));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_hasBrowsed &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused)) {
      _captureReading();
      _commitReading();
    }
  }

  @override
  void dispose() {
    _captureReading(fromDispose: true);
    _commitReading();
    _readingTimer?.cancel();
    _detailReading?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _scroll.removeListener(_updateScrollState);
    _localStore?.pins.removeListener(_pinChanged);
    _notificationHighlight?.cancel();
    _userScrolls.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _revealNotification(DetailNotificationTarget target,
      Future<void> post, Future<void> entries) async {
    await Future.wait([post, entries]);
    if (!mounted || _selected != target.tab) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final context = _notificationKey.currentContext;
      if (!mounted || context == null || _selected != target.tab) return;
      _revealingNotification = true;
      await Scrollable.ensureVisible(context, alignment: .12);
      if (!mounted) return;
      _revealingNotification = false;
      _notificationHighlight = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _highlightNotification = false);
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _loadPost() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final localOwner = _localOwner;
    final likeWriteVersion = _likeWriteVersion;
    try {
      final detail =
          await widget.api.fetchPost(widget.initial.id, initial: _post);
      if (!mounted ||
          (_localStore != null && _localStore!.owner.value != localOwner))
        return;
      if (mounted) {
        final store = ReadingScope.of(context);
        if (store?.owner.value case final uid?) {
          if (!_historyRecorded) {
            _historyRecorded = true;
            if (detail.post.authorUid?.trim() != uid) {
              unawaited(store!.record(uid, detail.post));
            } else {
              unawaited(
                  store!.updatePost(uid, detail.post).catchError((Object _) {}));
            }
          } else {
            unawaited(
                store!.updatePost(uid, detail.post).catchError((Object _) {}));
          }
        }
      }
      if (mounted)
        setState(() {
          _detail = detail;
          if (!_mutating) {
            // An in-flight detail read may predate a successful like action.
            if (detail.liked != null && _likeWriteVersion == likeWriteVersion) {
              _likedOverride = null;
            }
            if (detail.favorited != null) _favoriteOverride = null;
          }
        });
    } catch (error) {
      if (mounted)
        setState(() => _error = error is FeedException
            ? error.displayMessage
            : Copy.unableToLoadThisPostTryAgain);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadEntries(DetailTab tab, {bool refresh = false}) async {
    final state = _lists[tab]!;
    if (!refresh && (state.loading || !state.hasMore)) return;
    // A refresh supersedes older pages, including a request started before a write.
    final version = ++state.requestVersion;
    setState(() {
      state.loading = true;
      state.error = null;
      state.retryRefresh = refresh;
    });
    final page = refresh ? 1 : state.page;
    try {
      final result = await widget.api.fetchEntries(widget.initial.id, tab,
          page: page,
          order: tab == DetailTab.comments ? state.order : null,
          cursor: refresh ? null : state.cursor,
          authorUid: _post.authorUid);
      if (!mounted || version != state.requestVersion) return;
      setState(() {
        if (refresh) state.entries.clear();
        final ids = state.entries.map((e) => e.id).toSet();
        final fresh = result.entries.where((e) => ids.add(e.id)).toList();
        state.entries.addAll(fresh);
        state.hasMore =
            result.hasMore && (result.cursor != null || fresh.isNotEmpty);
        state.cursor = result.cursor;
        state.page = page + 1;
        state.attempted = true;
      });
    } catch (error) {
      if (mounted && version == state.requestVersion)
        setState(() => state.error = error is FeedException
            ? error.displayMessage
            : Copy.unableToLoadTheListTryAgain);
    } finally {
      if (mounted && version == state.requestVersion)
        setState(() => state.loading = false);
    }
  }

  Future<void> _refresh() async {
    if (_mutating) return;
    final state = _lists[_selected]!;
    state.returnPosition = null;
    state.upwardAnchor = null;
    state.returnDismissed = false;
    state.dismissedAtPixels = null;
    await Future.wait([_loadPost(), _loadEntries(_selected, refresh: true)]);
  }

  Future<void> _afterAction(DetailTab tab) async {
    await Future.wait([_loadPost(), _loadEntries(tab, refresh: true)]);
  }

  Future<void> _compose(PostActionsApi api, {required bool repost}) async {
    if (_mutating || _loading) return;
    setState(() => _mutating = true);
    final sent = await openInteractionComposer(
      context,
      actions: api,
      title: repost ? Copy.repost : Copy.comment,
      target: DraftTarget(
          postId: widget.initial.id, quote: ComposerQuote.post(_post)),
      quoteBelow: repost,
      allowEmpty: repost,
      send: (text, photo) => repost
          ? api.repost(widget.initial.id, text, photo: photo)
          : api.comment(widget.initial.id, text, photo: photo),
    );
    if (!mounted) return;
    if (sent == true) {
      showAppToast(
          context, ui(context, repost ? Copy.reposted : Copy.commentSent),
          tone: AppToastTone.success);
      await _afterAction(repost ? DetailTab.reposts : DetailTab.comments);
    }
    if (mounted) setState(() => _mutating = false);
  }

  Future<bool> _replyToComment(
      PostActionsApi actions, DetailEntry entry) async {
    if (_mutating) return false;
    setState(() => _mutating = true);
    try {
      final sent = await openInteractionComposer(
        context,
        actions: actions,
        title: CopyMessage(Copy.replyTo, [entry.author]),
        target: DraftTarget(
            postId: widget.initial.id,
            commentId: entry.id,
            quote: ComposerQuote.comment(entry)),
        send: (text, photo) =>
            actions.reply(widget.initial.id, entry.id, text, photo: photo),
      );
      if (sent != true || !mounted) return false;
      showAppToast(context, ui(context, Copy.replySent),
          tone: AppToastTone.success);
      await _afterAction(DetailTab.comments);
      return true;
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _toggleLike(PostActionsApi api) async {
    if (_mutating) return;
    final target = !(_liked ?? false);
    setState(() => _mutating = true);
    try {
      await api.setLiked(widget.initial.id, target);
      if (!mounted) return;
      setState(() {
        _likedOverride = target;
        _likeWriteVersion++;
      });
      await _afterAction(DetailTab.likes);
    } catch (error) {
      if (mounted)
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.actionFailedCheckTheResultBeforeTrying),
            tone: AppToastTone.error);
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _toggleFavorite(PostActionsApi api) async {
    if (_mutating || _loading) return;
    unawaited(AppHaptics.light(context));
    final target = !_favorited;
    setState(() => _mutating = true);
    try {
      await api.setFavorited(widget.initial.id, target);
      if (!mounted) return;
      setState(() => _favoriteOverride = target);
      showAppToast(
          context, ui(context, target ? Copy.bookmarked : Copy.bookmarkRemoved),
          tone: AppToastTone.success);
    } catch (error) {
      if (mounted) {
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.unableToUpdateBookmarkTryAgain),
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  void _actionError(Object error) {
    if (mounted)
      showAppToast(
          context,
          ui(
              context,
              error is FeedException
                  ? error.displayMessage
                  : Copy.actionFailedCheckTheResultBeforeTrying),
          tone: AppToastTone.error);
  }

  void _startMenuMutation({bool showProgress = true}) => setState(() {
        _mutating = true;
        _menuActionInProgress = showProgress;
      });

  void _finishMenuMutation() {
    if (!mounted) return;
    setState(() {
      _mutating = false;
      _menuActionInProgress = false;
    });
  }

  bool Function() _captureActionSession(PostActionsApi? actions) {
    final id = _post.id, owner = _ownerUid, store = _localStore;
    final localUid = store?.owner.value, cacheGeneration = store?.generation;
    final mobile = actions?.generation?.call();
    final desktop = actions?.desktopGeneration?.call();
    return () =>
        mounted &&
        _post.id == id &&
        _ownerUid == owner &&
        identical(_localStore, store) &&
        localUid == store?.owner.value &&
        cacheGeneration == store?.generation &&
        mobile == actions?.generation?.call() &&
        desktop == actions?.desktopGeneration?.call();
  }

  Future<void> _togglePin(PostActionsApi actions) async {
    final owner = _ownerUid;
    if (_mutating || owner == null || _post.authorUid != owner) return;
    final id = _post.id,
        store = _localStore,
        cacheGeneration = _localStore?.generation;
    final pinned = !(_post.pinned ?? widget.initial.pinned ?? false);
    final current = _captureActionSession(actions);
    _startMenuMutation();
    try {
      final result = await actions.setPinned(id, pinned, expectedUid: owner);
      if (!current() ||
          actions.generation?.call() != result.mobileGeneration ||
          actions.desktopGeneration?.call() != result.desktopGeneration ||
          store != null && !store.isCurrent(owner, cacheGeneration!)) return;
      final previous = _detail;
      final updated = applyPostPin(_post, result.post.pin!);
      setState(() {
        _detail = PostDetail(updated,
            visibility: updated.visibilityLabel,
            canRepost: updated.canRepost,
            liked: previous?.liked,
            favorited: previous?.favorited,
            warning: previous?.warning);
        _error = null;
      });
      if (store != null) {
        unawaited(store
            .updatePins(owner, result.pins, observedAt: result.observedAt)
            .catchError((Object _) {}));
        unawaited(store.updatePost(owner, updated).catchError((Object _) {}));
      }
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(
          context, pinned ? strings.postPinSaved : strings.postPinRemoved,
          tone: AppToastTone.success);
    } catch (error) {
      _actionError(error);
    } finally {
      _finishMenuMutation();
    }
  }

  Future<void> _edit(PostActionsApi actions) async {
    final owner = _ownerUid;
    if (_mutating || owner == null) return;
    final current = _captureActionSession(actions);
    _startMenuMutation();
    try {
      final draft = await actions.prepareEdit(_post.id, expectedUid: owner);
      if (!current()) return;
      setState(() => _menuActionInProgress = false);
      final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ActionComposer(
          title: Copy.editPost,
          submitLabel: Copy.saveChanges,
          editingLivePhoto: draft.hasLivePhoto ||
              _post.images.any((image) => image.isLivePhoto),
          initialText: draft.text,
          isCurrent: current,
          sessionChanges: _localStore?.cacheRevision,
          getEntitySuggestions: (uri) async {
            void requireCurrent() {
              if (draft.mobileGeneration != actions.generation?.call() ||
                  draft.desktopGeneration !=
                      actions.desktopGeneration?.call()) {
                throw const FeedException(
                    Copy.yourLoginHasChangedReopenTheComposer);
              }
            }

            requireCurrent();
            final result = await actions.getJson(uri);
            requireCurrent();
            return result;
          },
          send: (text) => actions.editPost(draft, text),
        ),
      ));
      if (sent == true && current()) {
        await _loadPost();
        if (current())
          showAppToast(context, ui(context, Copy.postSaved),
              tone: AppToastTone.success);
      }
    } catch (error) {
      _actionError(error);
    } finally {
      _finishMenuMutation();
    }
  }

  Future<void> _changeVisibility(PostActionsApi actions) async {
    final owner = _ownerUid;
    if (_mutating ||
        owner == null ||
        (_post.pinned ?? widget.initial.pinned) == true) return;
    final current = _captureActionSession(actions);
    _startMenuMutation();
    try {
      final state =
          await actions.prepareVisibility(_post.id, expectedUid: owner);
      if (!current()) return;
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      setState(() => _menuActionInProgress = false);
      final target = await showAppActionSheet<PostVisibility>(
        context,
        title: strings.composerVisibility,
        actions: [
          for (final value in PostVisibility.values)
            if (value == state.policy.current ||
                state.policy.targets.contains(value))
              AppSheetAction(
                value: value,
                label: postVisibilityLabel(strings, value),
                selected: value == state.policy.current,
                enabled: value != state.policy.current,
              ),
        ],
      );
      if (target == null || !current()) return;
      final confirmed = await showAppConfirmDialog(
        context,
        title:
            strings.postVisibilityConfirm(postVisibilityLabel(strings, target)),
        message: target == PostVisibility.everyone
            ? strings.postVisibilityPublicWarning
            : null,
        cancelLabel: strings.cancel,
        confirmLabel: strings.postVisibilityApply,
      );
      if (!confirmed || !current()) return;
      setState(() => _menuActionInProgress = true);
      final verified = await actions.changeVisibility(state, target);
      if (!current()) return;
      final updated = applyVerifiedVisibility(_post, verified),
          previous = _detail;
      setState(() {
        _detail = PostDetail(updated,
            visibility: verified.visibilityLabel,
            canRepost: verified.canRepost,
            liked: previous?.liked,
            favorited: previous?.favorited,
            warning: previous?.warning);
        _error = null;
      });
      final store = ReadingScope.of(context);
      if (store?.owner.value == owner)
        unawaited(store!.updatePost(owner, updated).catchError((Object _) {}));
      showAppToast(context, strings.postVisibilitySaved,
          tone: AppToastTone.success);
    } catch (error) {
      _actionError(error);
    } finally {
      _finishMenuMutation();
    }
  }

  Future<void> _delete(PostActionsApi actions) async {
    final owner = _ownerUid;
    if (_mutating || owner == null) return;
    final current = _captureActionSession(actions);
    final id = _post.id;
    _startMenuMutation(showProgress: false);
    try {
      final confirmed = await showAppConfirmDialog(
        context,
        title: ui(context, Copy.deletePostQuestion),
        message: ui(context, Copy.deletePostWarning),
        cancelLabel: ui(context, Copy.cancel),
        confirmLabel: ui(context, Copy.deletePost),
        destructive: true,
      );
      if (!confirmed || !current()) return;
      setState(() => _menuActionInProgress = true);
      await actions.deletePost(id, expectedUid: owner);
      if (current() && ModalRoute.isCurrentOf(context) == true) {
        showAppToast(context, ui(context, Copy.postDeleted),
            tone: AppToastTone.success);
        Navigator.of(context).pop();
      }
    } catch (error) {
      _actionError(error);
    } finally {
      _finishMenuMutation();
    }
  }

  Future<void> _openPostMenu(
    PostActionsApi? actions, {
    required bool enabled,
    required bool localEnabled,
  }) async {
    if (_openingPostMenu) return;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final pinned = (_post.pinned ?? widget.initial.pinned) == true;
    final current = _captureActionSession(actions);
    final store = localEnabled ? _localStore : null;
    final uid = store?.owner.value;
    var offlineState = OfflineDownloadState.none;
    if (store != null && uid != null) {
      _openingPostMenu = true;
      try {
        offlineState = await store.library.downloadState(uid, _post.id);
      } catch (_) {
        // Keep the rest of the menu available if local storage cannot be read.
      } finally {
        _openingPostMenu = false;
      }
      if (!current()) return;
    }
    final saved = offlineState == OfflineDownloadState.complete;
    final saving = offlineState == OfflineDownloadState.downloading;
    final action = await showAppActionSheet<_PostMenuAction>(
      context,
      title: ui(context, Copy.moreOptions),
      subtitle: saved ? strings.offlineDownloaded : null,
      actions: [
        if (_ownerUid != null && _ownerUid == _post.authorUid) ...[
          if (pinned || _post.visibilityType == 0)
            AppSheetAction(
              value: _PostMenuAction.pin,
              label: pinned ? strings.unpinPost : strings.pinPost,
              icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
              enabled: enabled,
            ),
          AppSheetAction(
            value: _PostMenuAction.edit,
            label: ui(context, Copy.editPost),
            icon: Icons.edit_outlined,
            enabled: enabled,
          ),
          if (!pinned && const {0, 1, 6, 10}.contains(_post.visibilityType))
            AppSheetAction(
              value: _PostMenuAction.visibility,
              label: strings.composerVisibility,
              icon: Icons.visibility_outlined,
              enabled: enabled,
            ),
          AppSheetAction(
            value: _PostMenuAction.delete,
            label: ui(context, Copy.deletePost),
            icon: Icons.delete_outline,
            enabled: enabled,
            destructive: true,
          ),
        ],
        AppSheetAction(
          value: _PostMenuAction.favorite,
          label: ui(context, _favorited ? Copy.removeBookmark : Copy.bookmark),
          icon: _favorited ? Icons.bookmark : Icons.bookmark_border,
          hapticOnSelect: false,
          enabled: enabled,
        ),
        if (_post.text.trim().isNotEmpty)
          AppSheetAction(
            value: _PostMenuAction.translate,
            label: strings.translateText,
            icon: Icons.translate,
          ),
        if (uid != null && !saved)
          AppSheetAction(
            value: _PostMenuAction.saveOffline,
            label:
                saving ? strings.offlineDownloading : strings.offlineDownload,
            icon: Icons.save_outlined,
            enabled: !saving,
          ),
        if (offlineState != OfflineDownloadState.none)
          AppSheetAction(
            value: _PostMenuAction.removeOffline,
            label: strings.offlineRemoveDownload,
            icon: Icons.delete_outline,
            destructive: true,
          ),
      ],
    );
    if (!current() || action == null) return;
    await switch (action) {
      _PostMenuAction.favorite => _toggleFavorite(actions!),
      _PostMenuAction.edit => _edit(actions!),
      _PostMenuAction.pin => _togglePin(actions!),
      _PostMenuAction.visibility => _changeVisibility(actions!),
      _PostMenuAction.delete => _delete(actions!),
      _PostMenuAction.saveOffline => _saveOffline(store!, uid!),
      _PostMenuAction.removeOffline => _removeOffline(store!, uid!, current),
      _PostMenuAction.translate => showTextTranslation(context, _post.text),
    };
  }

  void _changeOrder(DetailOrder order) {
    final tab = _selected;
    final state = _lists[tab]!;
    if (state.order == order || _mutating) return;
    _captureReading();
    _commitReading();
    _readingRevision++;
    setState(() {
      state.order = order;
      state.entries.clear();
      state.cursor = null;
      state.page = 1;
      state.hasMore = true;
      state.offset = 0;
      state.returnPosition = null;
      state.upwardAnchor = null;
      state.returnDismissed = false;
      state.dismissedAtPixels = null;
    });
    if (_scroll.hasClients) {
      _jumpingProgrammatically = true;
      _scroll.jumpTo(0);
      if (_scroll.position.hasContentDimensions) {
        _lastScrollPixels = _scroll.position.pixels;
      }
      _jumpingProgrammatically = false;
    }
    _loadEntries(tab, refresh: true);
  }

  void _select(DetailTab tab) {
    if (tab == _selected) return;
    unawaited(AppHaptics.selection(context));
    _captureReading();
    _commitReading();
    _readingRevision++;
    if (_scroll.hasClients) _lists[_selected]!.offset = _scroll.offset;
    setState(() => _selected = tab);
    final state = _lists[tab]!;
    if (!state.attempted && state.error == null) _loadEntries(tab);
    final targetTab = tab;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _selected == targetTab && _scroll.hasClients) {
        _jumpingProgrammatically = true;
        _scroll
            .jumpTo(math.min(state.offset, _scroll.position.maxScrollExtent));
        if (_scroll.position.hasContentDimensions) {
          _lastScrollPixels = _scroll.position.pixels;
        }
        _jumpingProgrammatically = false;
      }
    });
  }

  void _openPost(WeiboPost post) {
    _captureReading();
    _commitReading();
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PostDetailPage(initial: post, api: widget.api)));
  }

  int _count(DetailTab tab) => switch (tab) {
        DetailTab.reposts => _post.reposts,
        DetailTab.comments => _post.comments,
        DetailTab.likes => _post.likes,
      };

  Widget _buildTabs(BuildContext context) {
    final theme = Theme.of(context);
    final commentsState = _lists[DetailTab.comments]!;
    return DecoratedBox(
      key: const ValueKey('detail-tabs'),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: appCardDividerColor(theme),
            width: appCardDividerThickness,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: HomeStyleTabs<DetailTab>(
              id: 'detail',
              compact: true,
              labels: {
                for (final tab in DetailTab.values)
                  tab: resolveCopy(
                    Copy.labelWithValue,
                    AppLocalizations.of(context) ??
                        lookupAppLocalizations(Localizations.localeOf(context)),
                    [ui(context, tab.label), _count(tab)],
                  ),
              },
              selected: _selected,
              onSelected: _select,
              labelBuilder: (tab, label) => DefaultTextStyle.merge(
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                child: label,
              ),
            ),
          ),
          if (_selected == DetailTab.comments)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 6, end: 12),
              child: AppSegmentedControl<DetailOrder>(
                compact: true,
                value: commentsState.order,
                segments: {
                  DetailOrder.hot: ui(context, Copy.top),
                  DetailOrder.time: ui(context, Copy.latest),
                },
                onChanged: _mutating ? null : _changeOrder,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_localStore == null) return _buildDetail(context);
    return ValueListenableBuilder(
        valueListenable: _localStore!.owner,
        builder: (context, owner, _) => owner == _localOwner
            ? _buildDetail(context)
            : Scaffold(
                appBar: AppBar(
                  automaticallyImplyLeading: false,
                  leading: GlassCircleButton.maybeLeadingOf(context),
                ),
              ));
  }

  Widget _buildDetail(BuildContext context) {
    final state = _lists[_selected]!;
    final actions = PostActions.maybeOf(context);
    final enabled =
        actions != null && !_loading && !_mutating && _detail != null;
    final localizations = AppLocalizations.of(context);
    final localEnabled =
        ReadingScope.of(context)?.owner.value != null && localizations != null;
    final parentId =
        _selected == DetailTab.comments ? widget.focusParentCommentId : null;
    final target = parentId != null ? null : widget.notificationTarget;
    final focused = target != null && target.tab == _selected ? target : null;
    final focusedId = parentId ?? focused?.entry.id;
    final targetInList = focusedId == null
        ? null
        : state.entries.where((entry) => entry.id == focusedId).firstOrNull;
    final rows = focusedId == null
        ? state.entries
        : state.entries.where((entry) => entry.id != focusedId).toList();
    _readingViewport.retain([
      for (final tab in const [DetailTab.reposts, DetailTab.comments])
        for (final entry in _rowsFor(tab)) _entryViewportId(tab, entry.id),
    ]);

    Widget interaction(DetailEntry entry,
            {Key? key,
            bool preview = false,
            String? focusReplyId,
            bool placeholder = false}) =>
        _DetailInteractionRow(
          key: key ?? ValueKey((_selected, entry.id)),
          entry: entry,
          getJson: widget.api.getJson,
          comment: _selected == DetailTab.comments,
          actionsEnabled: !_mutating,
          onOpenPost: entry.post == null ? null : () => _openPost(entry.post!),
          onReply:
              _selected == DetailTab.comments && actions != null && !_mutating
                  ? (comment) => _replyToComment(actions, comment)
                  : null,
          loadReplies: _selected == DetailTab.comments && !preview
              ? (cursor) => widget.api.fetchReplies(
                    entry.id,
                    authorUid: _post.authorUid,
                    cursor: cursor,
                  )
              : null,
          focusReplyId: focusReplyId,
          userScrolls: _userScrolls,
          placeholder: placeholder,
        );
    final focusedThread = parentId == null
        ? null
        : interaction(
            targetInList ??
                widget.focusParent ??
                DetailEntry(id: parentId, author: '', text: ''),
            key: ValueKey(('focus-thread', parentId)),
            focusReplyId: widget.focusCommentId,
            placeholder: targetInList == null && widget.focusParent == null,
          );
    final colors = Theme.of(context).colorScheme;
    return StatusBarScrollToTop(
        controller: () => _scroll,
        child: Scaffold(
          extendBody: true,
          bottomNavigationBar: _DetailActionBar(
            onRepost: enabled && _detail?.canRepost != false
                ? () => _compose(actions, repost: true)
                : null,
            onComment: enabled ? () => _compose(actions, repost: false) : null,
            onLike: actions != null && !_mutating
                ? () => _toggleLike(actions)
                : null,
            liked: _liked == true,
          ),
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leading: GlassCircleButton.maybeLeadingOf(context),
            actionsPadding: const EdgeInsetsDirectional.only(end: 8),
            actions: [
              GlassActionGroup(actions: [
                ShareButton(
                    inGlassGroup: true,
                    getJson: widget.api.getJson,
                    hotComments: () {
                      final comments = _lists[DetailTab.comments]!;
                      return comments.order == DetailOrder.hot
                          ? List<DetailEntry>.of(comments.entries)
                          : const [];
                    },
                    content: ShareContent.validId(_post.id)
                        ? ShareContent.post(_post)
                        : null),
                if (_menuActionInProgress)
                  SizedBox(
                    width: 40,
                    child: Center(
                      child: Semantics(
                        liveRegion: true,
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: (localizations ??
                                    lookupAppLocalizations(
                                        Localizations.localeOf(context)))
                                .postActionInProgress,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  GlassTopAction(
                    tooltip: ui(context, Copy.moreOptions),
                    icon: const Icon(Icons.more_vert),
                    onPressed:
                        enabled || localEnabled || _post.text.trim().isNotEmpty
                            ? () => _openPostMenu(actions,
                                enabled: enabled, localEnabled: localEnabled)
                            : null,
                  ),
              ]),
            ],
          ),
          body: SafeArea(
              top: false,
              bottom: false,
              child: Stack(
                children: [
                  AppRefreshIndicator(
                      onRefresh: _refresh,
                      child: AutoPagination(
                          key: ValueKey(_selected),
                          enabled: state.attempted &&
                              state.hasMore &&
                              !state.loading &&
                              state.error == null &&
                              !_mutating &&
                              !_revealingNotification &&
                              !_restoringReading,
                          progress: (
                            state.entries.length,
                            state.cursor?.parameters.toString(),
                            state.page
                          ),
                          onLoadMore: () => _loadEntries(_selected),
                          child: NotificationListener<ScrollNotification>(
                              onNotification: _onScroll,
                              child: CustomScrollView(
                                  controller: _scroll,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  slivers: [
                                    if (_loading)
                                      const SliverToBoxAdapter(
                                          child: LinearProgressIndicator()),
                                    SliverToBoxAdapter(
                                        child: PostCard(
                                            post: _post,
                                            metadataFallback: widget.initial,
                                            getJson: widget.api.getJson,
                                            showMetrics: false,
                                            detailLayout: true,
                                            onOpenRetweet: (post) {
                                              _captureReading();
                                              _commitReading();
                                              Navigator.of(context).push(
                                                  MaterialPageRoute<void>(
                                                      builder: (_) =>
                                                          PostDetailPage(
                                                              initial: post,
                                                              api:
                                                                  widget.api)));
                                            })),
                                    if (_detail?.canRepost == false)
                                      SliverToBoxAdapter(
                                        child: Container(
                                          margin: const EdgeInsets.fromLTRB(
                                              16, 4, 16, 8),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: colors.surfaceContainerLow,
                                            borderRadius: BorderRadius.circular(
                                                appInputRadius),
                                          ),
                                          child: UiText(
                                            Copy
                                                .repostingIsUnavailableForThisPost,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                    color: colors
                                                        .onSurfaceVariant),
                                          ),
                                        ),
                                      ),
                                    if (_error ?? _detail?.warning
                                        case final message?)
                                      SliverToBoxAdapter(
                                          child: _message(message, _loadPost)),
                                    SliverToBoxAdapter(
                                        child: _buildTabs(context)),
                                    if (focusedThread != null)
                                      SliverToBoxAdapter(
                                          child: KeyedSubtree(
                                              key: _notificationKey,
                                              child: focusedThread)),
                                    if (focused != null)
                                      SliverToBoxAdapter(
                                        child: AnimatedContainer(
                                          key: _notificationKey,
                                          duration:
                                              MediaQuery.disableAnimationsOf(
                                                      context)
                                                  ? Duration.zero
                                                  : const Duration(
                                                      milliseconds: 300),
                                          color: _highlightNotification
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primaryContainer
                                              : Colors.transparent,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if (targetInList == null)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.fromLTRB(
                                                          16, 8, 16, 0),
                                                  child: Text(
                                                    (AppLocalizations.of(
                                                                context) ??
                                                            lookupAppLocalizations(
                                                                Localizations
                                                                    .localeOf(
                                                                        context)))
                                                        .detailFromNotification,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .labelMedium,
                                                  ),
                                                ),
                                              interaction(
                                                targetInList ?? focused.entry,
                                                preview: targetInList == null,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    SliverList.builder(
                                      itemCount: rows.length,
                                      itemBuilder: (_, index) {
                                        final entry = rows[index];
                                        final child = interaction(entry);
                                        return _supportsReadingMemory(_selected)
                                            ? _readingViewport.item(
                                                _entryViewportId(
                                                    _selected, entry.id),
                                                child,
                                              )
                                            : child;
                                      },
                                    ),
                                    if (state.loading ||
                                        state.error != null ||
                                        state.hasMore ||
                                        focusedId == null ||
                                        rows.isNotEmpty)
                                      SliverToBoxAdapter(
                                          child: PaginationFooter(
                                        loading: state.loading,
                                        hasMore: state.hasMore,
                                        error: state.error,
                                        onLoadMore: () =>
                                            _loadEntries(_selected),
                                        onRetry: () => _loadEntries(_selected,
                                            refresh: state.retryRefresh),
                                        endLabel: state.entries.isEmpty
                                            ? switch (_selected) {
                                                DetailTab.reposts =>
                                                  Copy.noRepostsYet,
                                                DetailTab.comments =>
                                                  Copy.noCommentsYet,
                                                DetailTab.likes =>
                                                  Copy.noLikesYet,
                                              }
                                            : Copy.youReAllCaughtUp,
                                      )),
                                    // Scaffold reports the floating bar's height as body
                                    // padding so the last row can scroll clear of it.
                                    const SliverSafeArea(
                                      top: false,
                                      left: false,
                                      right: false,
                                      sliver: SliverToBoxAdapter(),
                                    ),
                                  ])))),
                  Builder(builder: _readingOverlay),
                ],
              )),
        ));
  }

  Widget _readingOverlay(BuildContext context) {
    final state = _lists[_selected]!;
    final returnPos =
        _supportsReadingMemory(_selected) ? state.returnPosition : null;
    final resume = returnPos == null ? _resumeEntry : null;
    if (returnPos == null && resume == null) {
      return const SizedBox.shrink();
    }
    final strings = _strings(context);
    return Positioned(
      left: 16,
      right: 16,
      bottom: 12 + MediaQuery.paddingOf(context).bottom,
      child: ValueListenableBuilder<DetailActionBarSide>(
        valueListenable: DetailActionBarSettings.side,
        builder: (context, side, _) => Align(
          alignment: side == DetailActionBarSide.left
              ? Alignment.centerLeft
              : Alignment.centerRight,
          child: returnPos != null
              ? ReadingFeedButton(
                  buttonKey: const ValueKey('detail-return-pill'),
                  label: strings.returnToReading,
                  icon: Icons.arrow_downward,
                  onPressed: _returning ? null : _returnToReading,
                  onDismiss: _returning ? null : _dismissReturnToReading,
                  dismissKey: const ValueKey('detail-return-dismiss'),
                  dismissTooltip:
                      MaterialLocalizations.of(context).closeButtonTooltip,
                )
              : ReadingFeedButton(
                  buttonKey: const ValueKey('detail-resume-pill'),
                  label: strings.profileContinueReading,
                  icon: Icons.arrow_downward,
                  onPressed: _restoringReading ? null : _resumeReading,
                  onDismiss:
                      _restoringReading ? null : () => _dismissResume(resume!),
                  dismissKey: const ValueKey('detail-resume-dismiss'),
                  dismissTooltip: strings.profileLastSeenDismiss,
                ),
        ),
      ),
    );
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      if ((notification is ScrollStartNotification &&
              notification.dragDetails != null) ||
          (notification is UserScrollNotification &&
              notification.direction != ScrollDirection.idle)) {
        _userScrolls.value++;
        _readingRevision++;
        _readingGesture = true;
        _hasBrowsed = true;
      }
      final state = _lists[_selected]!;
      if (notification is ScrollStartNotification &&
          !_returning &&
          !_restoringReading &&
          !_jumpingProgrammatically &&
          !_revealingNotification &&
          _supportsReadingMemory(_selected) &&
          state.returnPosition == null &&
          !state.returnDismissed &&
          _scroll.hasClients &&
          _scroll.position.hasContentDimensions) {
        final pixels =
            math.max(_scroll.position.pixels, _scroll.position.minScrollExtent);
        if (state.upwardAnchor == null ||
            pixels >= state.upwardAnchor!.pixels - 20) {
          state.upwardAnchor = _captureCurrentReadingPosition();
        }
      }
      if (_readingGesture &&
          !_restoringReading &&
          !_returning &&
          !_jumpingProgrammatically &&
          !_revealingNotification) {
        if (_supportsReadingMemory(_selected) &&
            _scroll.hasClients &&
            _scroll.position.hasContentDimensions &&
            _scroll.position.pixels > _persistMinPixels) {
          final currentScope =
              DetailReadingEntry.scopeFor(_selected, state.order);
          if (_offeredReading.containsKey(currentScope)) {
            setState(() => _offeredReading.remove(currentScope));
          }
        }
        _captureReading();
        _readingTimer?.cancel();
        _readingTimer = Timer(const Duration(milliseconds: 300), _commitReading);
      }
      if (notification is ScrollEndNotification) {
        _readingGesture = false;
        _commitReading();
        if (!_returning &&
            !_restoringReading &&
            !_jumpingProgrammatically &&
            !_revealingNotification &&
            _supportsReadingMemory(_selected) &&
            state.returnPosition == null &&
            !state.returnDismissed &&
            _scroll.hasClients &&
            _scroll.position.hasContentDimensions) {
          final pixels = math.max(
              _scroll.position.pixels, _scroll.position.minScrollExtent);
          if (state.upwardAnchor == null ||
              pixels >= state.upwardAnchor!.pixels - 20) {
            state.upwardAnchor = _captureCurrentReadingPosition();
          }
        }
      }
    }
    return false;
  }

  Widget _message(Object text, VoidCallback retry) => Padding(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        UiText(text, textAlign: TextAlign.center),
        TextButton(
            onPressed: _mutating ? null : retry,
            child: const UiText(Copy.retry)),
      ]));
}

class _DetailActionBar extends StatelessWidget {
  const _DetailActionBar({
    required this.onRepost,
    required this.onComment,
    required this.onLike,
    required this.liked,
  });

  final VoidCallback? onRepost, onComment, onLike;
  final bool liked;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final actions = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PostActionButton(
            action: PostAction.repost,
            iconOnly: true,
            onPressed: onRepost,
          ),
          PostActionButton(
            action: PostAction.comment,
            iconOnly: true,
            onPressed: onComment,
          ),
          PostActionButton(
            action: PostAction.like,
            iconOnly: true,
            liked: liked,
            label: liked ? Copy.detailActionLiked : Copy.detailActionLike,
            onPressed: onLike,
          ),
        ],
      ),
    );
    final surface = GlassAccessibilityData.of(context).reduceTransparency
        ? Material(
            color: colors.surfaceContainerHigh,
            shape:
                StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
            elevation: 3,
            child: actions,
          )
        : GlassContainer(
            shape: const LiquidRoundedSuperellipse(borderRadius: 24),
            quality: GlassAdaptiveScopeData.maybeOf(context) == null
                ? GlassQuality.standard
                : null,
            useOwnLayer: true,
            settings: appLiquidGlassSettings(
              context,
              glassColor: colors.surfaceContainerHigh.withValues(alpha: .80),
              blur: 8,
              thickness: 8,
            ),
            child: actions,
          );
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: ValueListenableBuilder<DetailActionBarSide>(
        valueListenable: DetailActionBarSettings.side,
        child: surface,
        builder: (context, side, child) => Align(
          key: const Key('detail-action-bar'),
          alignment: side == DetailActionBarSide.left
              ? Alignment.bottomLeft
              : Alignment.bottomRight,
          heightFactor: 1,
          widthFactor: 1,
          child: child,
        ),
      ),
    );
  }
}

class _DetailInteractionRow extends StatefulWidget {
  const _DetailInteractionRow({
    super.key,
    required this.entry,
    required this.getJson,
    required this.comment,
    required this.actionsEnabled,
    required this.onOpenPost,
    required this.onReply,
    required this.loadReplies,
    this.focusReplyId,
    this.userScrolls,
    this.placeholder = false,
  });

  final DetailEntry entry;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final bool comment, actionsEnabled;
  final VoidCallback? onOpenPost;
  final Future<bool> Function(DetailEntry)? onReply;
  final Future<DetailEntries> Function(FeedCursor? cursor)? loadReplies;

  /// A sub-comment to locate, reveal and briefly highlight inline.
  final String? focusReplyId;

  /// Notifies user scrolls; one during a seek cancels the reveal.
  final ValueListenable<int>? userScrolls;

  /// The parent is only known by ID; its header appears once replies load it.
  final bool placeholder;

  @override
  State<_DetailInteractionRow> createState() => _DetailInteractionRowState();
}

class _DetailInteractionRowState extends State<_DetailInteractionRow> {
  static const _previewCount = 2;
  static const _maxLocatePages = 5;

  final _replies = <String, DetailEntry>{};
  final _seenCursors = <FeedCursor>[];
  final _focusKey = GlobalKey();
  bool _expanded = false;
  bool _loaded = false;
  bool _loading = false;
  bool _failed = false;
  bool _hasMore = false;
  bool _highlight = false;
  bool _locating = false;
  FeedCursor? _cursor;
  DetailEntry? _root;
  Timer? _highlightTimer;
  int _requestVersion = 0;

  DetailEntry get _entry => _root ?? widget.entry;
  bool get _showHeader => _root != null || !widget.placeholder;

  @override
  void initState() {
    super.initState();
    if (widget.focusReplyId != null && widget.loadReplies != null) {
      _expanded = true;
      _locating = true;
      widget.userScrolls?.addListener(_cancelLocate);
      unawaited(_locate(widget.focusReplyId!));
    }
  }

  @override
  void dispose() {
    widget.userScrolls?.removeListener(_cancelLocate);
    _highlightTimer?.cancel();
    super.dispose();
  }

  void _cancelLocate() {
    widget.userScrolls?.removeListener(_cancelLocate);
    if (!_locating) return;
    setState(() {
      _locating = false;
      _highlight = false;
    });
  }

  Future<void> _locate(String id) async {
    try {
      for (var page = 0; page < _maxLocatePages; page++) {
        await _load(more: page > 0);
        if (!mounted || !_locating) return;
        if (_replies.containsKey(id)) {
          await _reveal();
          return;
        }
        if (!_hasMore || _failed) return;
      }
    } finally {
      _locating = false;
      widget.userScrolls?.removeListener(_cancelLocate);
    }
  }

  Future<void> _reveal() async {
    setState(() => _highlight = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_locating) return;
    final target = _focusKey.currentContext;
    if (target != null) {
      final reduce = MediaQuery.disableAnimationsOf(context) ||
          MediaQuery.accessibleNavigationOf(context);
      await Scrollable.ensureVisible(target,
          alignment: .2,
          duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
          curve: Curves.easeOut);
    }
    if (!mounted) return;
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlight = false);
    });
  }

  /// Loads the first page, or with [more] the next page after [_cursor].
  /// With [merge] the first page is fetched again and only new replies are
  /// appended, so pages already shown stay in place.
  Future<void> _load({bool more = false, bool merge = false}) async {
    final loader = widget.loadReplies;
    if (loader == null) return;
    if (_loading && !merge) return;
    if (more && (!_hasMore || _cursor == null)) return;
    final version = ++_requestVersion;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await loader(more ? _cursor : null);
      if (!mounted || version != _requestVersion) return;
      setState(() {
        final reset = !more && !merge;
        if (reset) {
          _replies.clear();
          _seenCursors.clear();
        }
        final previewById = {
          for (final item in widget.entry.replies) item.id: item,
        };
        for (final reply in result.entries) {
          if (reply.id == widget.entry.id) {
            if (widget.placeholder) _root = reply;
          } else {
            final preview = previewById[reply.id];
            _replies[reply.id] = _mergeReplyMedia(reply, preview);
          }
        }
        if (merge && _loaded && _seenCursors.isNotEmpty) return;
        final next = result.cursor;
        _hasMore =
            result.hasMore && next != null && !_seenCursors.any(next.sameAs);
        _cursor = _hasMore ? next : null;
        if (_hasMore) _seenCursors.add(next!);
        _loaded = true;
      });
    } catch (_) {
      if (mounted && version == _requestVersion) {
        setState(() => _failed = true);
      }
    } finally {
      if (mounted && version == _requestVersion) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _reply(DetailEntry entry) async {
    final onReply = widget.onReply;
    if (onReply == null || !await onReply(entry) || !mounted) return;
    // Show the new reply inline without dropping the pages already loaded.
    if (_expanded || _loaded) await _load(merge: _loaded);
  }

  void _expand() {
    unawaited(AppHaptics.tap(context));
    setState(() => _expanded = true);
    if (!_loaded) _load();
  }

  void _collapse() {
    unawaited(AppHaptics.tap(context));
    setState(() => _expanded = false);
  }

  VoidCallback? _authorTap(DetailEntry entry) => profileTap(context,
      uid: entry.uid,
      name: entry.author,
      avatar: entry.avatar,
      getJson: widget.getJson);

  Widget _replyRow(BuildContext context, DetailEntry reply) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final openAuthor = _authorTap(reply);
    final onTap = widget.onReply == null ? null : () => _reply(reply);
    final focused = reply.id == widget.focusReplyId;
    final row = FilteredContent(
        identity: 'reply:${reply.id}',
        match: (filters) =>
            filters.matchAccount(reply.uid) ?? filters.matchText(reply.text),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: openAuthor,
                  child: CachedAvatar(
                    url: reply.avatar,
                    radius: 12,
                    child: const Icon(Icons.person_outline, size: 14),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: openAuthor,
                                  child: UserName(
                                      name: reply.author,
                                      identity: reply.identity,
                                      style: theme.textTheme.labelLarge),
                                ),
                                EntryMetaLine(entry: reply, style: muted),
                              ],
                            ),
                          ),
                          if (widget.onReply != null)
                            TextButton(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(40, 32),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: onTap,
                              child: const UiText(Copy.reply),
                            ),
                          CommentLikeMenu(
                              entry: reply,
                              compact: true,
                              enabled: widget.actionsEnabled),
                        ],
                      ),
                      if (reply.text.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: FilterableSelection(
                            enableTranslation: true,
                            child: GestureDetector(
                              onTap: onTap,
                              child: EmojiText(reply.text,
                                  mentions: reply.mentionLinks,
                                  observed: reply.emojiImages,
                                  style: theme.textTheme.bodyMedium),
                            ),
                          ),
                        ),
                      if (reply.images.isNotEmpty)
                        CommentImages(
                            key: ValueKey(reply.id), images: reply.images),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ));
    if (!focused) return KeyedSubtree(key: ValueKey(reply.id), child: row);
    return AnimatedContainer(
      key: _focusKey,
      duration: MediaQuery.disableAnimationsOf(context) ||
              MediaQuery.accessibleNavigationOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      decoration: BoxDecoration(
        color: _highlight
            ? theme.colorScheme.primary.withValues(alpha: .16)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: row,
    );
  }

  Widget _threadButton(Object label, VoidCallback? onPressed,
          {Widget? leading}) =>
      TextButton(
        style: TextButton.styleFrom(
          padding: const EdgeInsetsDirectional.only(end: 8),
          minimumSize: const Size(0, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onPressed,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (leading != null) ...[leading, const SizedBox(width: 8)],
          UiText(label,
              style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()])),
        ]),
      );

  DetailEntry _mergeReplyMedia(DetailEntry incoming, DetailEntry? preview) {
    if (preview == null || preview.images.isEmpty) return incoming;
    if (incoming.images.isEmpty) return incoming;
    final merged = <PostImage>[
      for (var i = 0; i < incoming.images.length; i++)
        i < preview.images.length &&
                incoming.images[i].matches(preview.images[i])
            ? preview.images[i].withFallback(incoming.images[i])
            : incoming.images[i],
    ];
    return DetailEntry(
      id: incoming.id,
      uid: incoming.uid ?? preview.uid,
      author: incoming.author,
      identity: incoming.identity,
      avatar: incoming.avatar ?? preview.avatar,
      text: incoming.text,
      emojiImages: incoming.emojiImages,
      mentionLinks: incoming.mentionLinks,
      images: List.unmodifiable(merged),
      liked: incoming.liked ?? preview.liked,
      likeCount: incoming.likeCount ?? preview.likeCount,
      time: incoming.time.isNotEmpty ? incoming.time : preview.time,
      region: incoming.region.isNotEmpty ? incoming.region : preview.region,
      replyCount: incoming.replyCount,
      replies: incoming.replies,
      post: incoming.post,
    );
  }

  Widget? _thread(BuildContext context) {
    if (widget.loadReplies == null) return null;
    final entry = _entry;
    final preview = sortRepliesChronologically(entry.replies);
    final count = math.max(
        math.max(entry.replyCount ?? 0, preview.length), _replies.length);
    if (count == 0 && !_expanded && !_loaded) return null;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final spinner = SizedBox.square(
      dimension: 14,
      child: CircularProgressIndicator(
          strokeWidth: 2, color: theme.colorScheme.primary),
    );
    final children = <Widget>[];
    if (!_expanded) {
      for (final reply in preview.take(_previewCount)) {
        children.add(_replyRow(context, reply));
      }
      children.add(
          _threadButton(CopyMessage(Copy.viewRepliesCount, [count]), _expand));
    } else {
      for (final reply in sortRepliesChronologically(_replies.values)) {
        children.add(_replyRow(context, reply));
      }
      if (_loaded && _replies.isEmpty && !_hasMore && !_loading) {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: UiText(Copy.noRepliesAvailable, style: muted),
        ));
      }
      if (_failed) {
        children.add(_threadButton(
            Copy.retryLoadingReplies, () => _load(more: _loaded && _hasMore)));
      } else if (_loading) {
        children.add(_threadButton(
            _loaded
                ? Copy.loadMoreReplies
                : CopyMessage(Copy.viewRepliesCount, [count]),
            null,
            leading: spinner));
      } else if (_hasMore) {
        children
            .add(_threadButton(Copy.loadMoreReplies, () => _load(more: true)));
      }
      children.add(_threadButton(Copy.hideReplies, _collapse));
    }
    return Container(
      key: ValueKey('inline-replies-${entry.id}'),
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: appCardDividerColor(theme), width: 2),
        ),
      ),
      padding: const EdgeInsetsDirectional.only(start: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    final openAuthor = _authorTap(entry);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final onTap =
        widget.onReply == null ? widget.onOpenPost : () => _reply(entry);
    final thread = _thread(context);
    if (!_showHeader) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: thread ?? const SizedBox.shrink(),
      );
    }
    return FilteredContent(
        identity: 'interaction:${entry.id}',
        match: (filters) =>
            filters.matchAccount(entry.uid) ??
            filters.matchText(entry.text) ??
            (entry.post == null
                ? null
                : filters.match(entry.post!, includeOfficial: false)),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: openAuthor,
                  child: CachedAvatar(
                    url: entry.avatar,
                    radius: 18,
                    child: const Icon(Icons.person_outline, size: 20),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: openAuthor,
                                      child: UserName(
                                          name: entry.author,
                                          identity: entry.identity,
                                          style: theme.textTheme.titleSmall)),
                                  EntryMetaLine(entry: entry, style: muted),
                                ])),
                            if (widget.comment)
                              CommentLikeMenu(
                                  entry: entry,
                                  enabled: widget.actionsEnabled,
                                  compact: true),
                          ]),
                      if (entry.text.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: FilterableSelection(
                            enableTranslation: true,
                            child: GestureDetector(
                              onTap: onTap,
                              child: EmojiText(entry.text,
                                  mentions: entry.mentionLinks,
                                  observed: entry.emojiImages,
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(height: 1.45)),
                            ),
                          ),
                        ),
                      if (entry.images.isNotEmpty)
                        CommentImages(
                            key: ValueKey(entry.id), images: entry.images),
                      if (thread != null) thread,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ));
  }
}
