import '../navigation/tab_swipe_pages.dart';
import '../navigation/top_tab_double_tap_settings.dart';
import '../diagnostics/diagnostic_log.dart';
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
import 'dart:io' show IOException, FileSystemException;
import '../feed/media_saver.dart';
import '../feed/saved_image_tracker.dart';
import '../reading/reading_history.dart';
import '../reading/reading_text_settings.dart';
import '../l10n/ui_text.dart';
import '../l10n/app_localizations.dart';
import '../reading/reading_store.dart';
import '../reading/media_cache.dart';
import '../reading/offline_library.dart';
import '../emoji/emoji_text.dart';
import '../emoji/safe_emoji_text.dart';
import '../messages/messages_api.dart' show MessagesApi;
import 'dart:math' as math;
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, visibleForTesting;
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollDirection;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'text_translation.dart';
import '../feed/feed_actions_settings.dart';
import '../feed/feed_data.dart';
import '../feed/post_snapshot.dart';
import '../feed/post_card.dart';
import '../feed/post_embed_cards.dart';
import 'post_detail_api.dart';
import 'comment_images.dart';
import 'reply_chain.dart';
import 'sub_comment_sheet.dart';
import 'edit_history.dart';
import 'edit_history_page.dart';
import 'entry_meta_line.dart';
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
    this.mediaSaverFactory,
    this.focusCommentId,
    this.focusParentCommentId,
    this.focusParent,
    this.focusComment,
  });
  @visibleForTesting
  final MediaSaver Function({bool Function()? isActive})? mediaSaverFactory;
  final WeiboPost initial;
  final PostDetailApi api;
  final DetailNotificationTarget? notificationTarget;

  /// A sub-comment (楼中楼) to reveal inline under [focusParentCommentId].
  final String? focusCommentId;
  final String? focusParentCommentId;

  /// Optional seed for the parent comment while the comment list loads.
  final DetailEntry? focusParent;
  final DetailEntry? focusComment;
  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

enum _MediaSaveChoice { unsaved, all, cancel }

enum _PostMenuAction {
  saveAllMedia,
  favorite,
  viewEditHistory,
  edit,
  pin,
  visibility,
  delete,
  saveOffline,
  removeOffline,
  copyFullText,
  translate,
}

enum _RepostChoice {
  viewPost,
  repost,
  comment,
  like,
  copyFullText,
  translate,
  share,
  viewProfile,
  block,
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
  Object? error;
  String? diagnosticTag;
  bool desktopTried = false;
  String? lastDesktopMaxIdType;
  String? lastMobileMaxIdType;
  String? trendsText;
  int? totalNumber;
  bool foldedLoading = false;
  bool foldedChecked = false;
  int foldedAddedCount = 0;
  Object? foldedError;
  String? foldedDiagnosticTag;

  void resetFoldedState() {
    desktopTried = false;
    lastDesktopMaxIdType = null;
    lastMobileMaxIdType = null;
    trendsText = null;
    totalNumber = null;
    foldedLoading = false;
    foldedChecked = false;
    foldedAddedCount = 0;
    foldedError = null;
    foldedDiagnosticTag = null;
  }
}

class _PostDetailPageState extends State<PostDetailPage> {
  final _refreshController = AppRefreshController();
  final _scroll = ScrollController();
  final _tabSwipeProgress = ValueNotifier<double?>(null);
  final _lists = {for (final tab in DetailTab.values) tab: _EntryState()};
  late DetailTab _selected = widget.focusParentCommentId != null
      ? DetailTab.comments
      : widget.notificationTarget?.tab ?? DetailTab.comments;
  final _notificationKey = GlobalKey();
  final _tabsKey = GlobalKey();
  // Bumped on every user-driven scroll so an inline seek can stand down.
  final _commentLikes = ValueNotifier<Map<String, bool>>({});
  final _deletedCommentIds = ValueNotifier<Set<String>>({});
  final _replyCountOverrides = <String, int>{};
  final _threadCaches = <String, SubCommentCacheSnapshot>{};
  bool _notificationDrawerOpened = false;
  int _threadEpoch = 0;
  final _userScrolls = ValueNotifier<int>(0);
  Timer? _notificationHighlight;
  bool _highlightNotification = true;
  bool _revealingNotification = false;
  double? _sortAnchorSpacer;
  DetailTab? _deferredTargetTab;
  VoidCallback? _deferredTargetJump;
  PostDetail? _detail;
  bool _loading = false;
  bool _mutatingValue = false;
  bool get _mutating => _mutatingValue;
  set _mutating(bool value) {
    _mutatingValue = value;
    _actionsEnabledListenable.value = !value;
  }

  bool _menuActionInProgress = false;
  bool? _likedOverride;
  DateTime? _likedAt;
  int _likeWriteVersion = 0;
  bool? _favoriteOverride;
  int _favoriteWriteVersion = 0;
  bool get _favorited =>
      _favoriteOverride ??
      _post.favorited ??
      _detail?.favorited ??
      widget.initial.favorited ??
      false;
  bool? get _liked =>
      _likedOverride ?? _detail?.liked ?? _post.liked ?? widget.initial.liked;
  Object? _error;
  String? _errorDiagnosticTag;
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
    final favorite = _localStore?.favorites.value[value.id];
    if (favorite != null &&
        favorite.observedAt > (value.favoritedObservedAt ?? 0)) {
      value = applyPostFavorite(value, favorite);
    }
    if (_favoriteOverride case final override?
        when value.favorited != override) {
      value = applyPostFavorite(value,
          (favorited: override, observedAt: value.favoritedObservedAt ?? 0));
    }
    return value;
  }

  bool _historyRecorded = false;
  final _ownerUidListenable = ValueNotifier<String?>(null);
  final _actionsEnabledListenable = ValueNotifier<bool>(true);
  String? _ownerUidValue;
  String? get _ownerUid => _ownerUidValue;
  set _ownerUid(String? value) {
    _ownerUidValue = value;
    _ownerUidListenable.value = value;
  }

  bool _ownerChecked = false;
  bool _openingPostMenu = false;
  String? _localOwner;
  ReadingStore? _localStore;

  void _pinChanged() {
    if (mounted) setState(() {});
  }

  void _favoritesChanged() {
    if (!mounted) return;
    final favorite = _localStore?.favorites.value[widget.initial.id];
    setState(() {
      if (favorite != null && favorite.favorited != _favoriteOverride) {
        _favoriteOverride = null;
      }
    });
  }

  void _recordFavorite(bool favorited) {
    setState(() {
      _favoriteOverride = favorited;
      _favoriteWriteVersion++;
    });
    if (_localStore?.owner.value case final uid?) {
      _localStore!.recordFavorite(uid, widget.initial.id, favorited);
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
      _localStore?.favorites.removeListener(_favoritesChanged);
      _localStore = local;
      local?.pins.addListener(_pinChanged);
      local?.favorites.addListener(_favoritesChanged);
    }
    if (local?.owner.value case final uid?) _localOwner = uid;
    if (!_ownerChecked) {
      final actions = PostActions.maybeOf(context);
      if (actions != null) {
        _ownerChecked = true;
        unawaited(_loadOwner(actions));
      }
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
    EditHistoryStore.instance.addListener(_pinChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.isCurrentOf(context) != false) {
        unawaited(AppHaptics.tap(context));
      }
    });
    final post = Future<void>.microtask(
        () => _loadPost(reuseFresh: true, useCache: true));
    final entries = _loadEntries(_selected, useCache: true);
    if (widget.notificationTarget case final target?) {
      unawaited(_revealNotification(target, post, entries));
    }
  }

  @override
  void dispose() {
    EditHistoryStore.instance.removeListener(_pinChanged);
    _localStore?.pins.removeListener(_pinChanged);
    _localStore?.favorites.removeListener(_favoritesChanged);
    _notificationHighlight?.cancel();
    _ownerUidListenable.dispose();
    _actionsEnabledListenable.dispose();
    _commentLikes.dispose();
    _deletedCommentIds.dispose();
    _userScrolls.dispose();
    _scroll.dispose();
    _tabSwipeProgress.dispose();
    super.dispose();
  }

  Future<void> _jumpToNotificationKey() async {
    final targetContext = _notificationKey.currentContext;
    if (!mounted || targetContext == null) return;
    setState(() {
      _deferredTargetJump = null;
      _deferredTargetTab = null;
      _highlightNotification = true;
    });
    _revealingNotification = true;
    try {
      await Scrollable.ensureVisible(targetContext,
          alignment: .12,
          duration: appReduceMotion(targetContext)
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic);
    } finally {
      _revealingNotification = false;
    }
    if (!mounted) return;
    _notificationHighlight?.cancel();
    _notificationHighlight = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlightNotification = false);
    });
  }

  Future<void> _revealNotification(DetailNotificationTarget target,
      Future<void> post, Future<void> entries) async {
    final initialScrolls = _userScrolls.value;
    await Future.wait([post, entries]);
    if (!mounted || _selected != target.tab) return;
    if (_userScrolls.value != initialScrolls) {
      setState(() {
        _highlightNotification = false;
        _deferredTargetTab = target.tab;
        _deferredTargetJump = () => unawaited(_jumpToNotificationKey());
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _notificationKey.currentContext == null ||
          _selected != target.tab) {
        return;
      }
      if (_userScrolls.value != initialScrolls) {
        setState(() {
          _highlightNotification = false;
          _deferredTargetTab = target.tab;
          _deferredTargetJump = () => unawaited(_jumpToNotificationKey());
        });
        return;
      }
      unawaited(_jumpToNotificationKey());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Account scope for [PostDetailCache]; null (no caching) when signed out.
  String? get _cacheScope {
    final uid = context
        .getInheritedWidgetOfExactType<ReadingScope>()
        ?.store
        .owner
        .value;
    return uid == null || uid.isEmpty ? null : uid;
  }

  Future<void> _loadPost(
      {bool reuseFresh = false, bool useCache = false}) async {
    if (_loading) return;
    final scope = _cacheScope;
    final cacheToken = PostDetailCache.shared.epoch(widget.initial.id);
    if (useCache && scope != null) {
      final cached = PostDetailCache.shared.detail(scope, widget.initial.id);
      if (cached != null) {
        setState(() => _detail = cached);
        return;
      }
    }
    setState(() {
      _loading = true;
      _error = null;
      _errorDiagnosticTag = null;
    });
    final store = _localStore;
    final localOwner = store?.owner.value;
    final storeGeneration = store?.generation;
    final postId = widget.initial.id;
    final likeWriteVersion = _likeWriteVersion;
    final favoriteWriteVersion = _favoriteWriteVersion;
    final fetchStartedAt = DateTime.now().microsecondsSinceEpoch;
    try {
      final detail = await widget.api
          .fetchPost(postId, initial: _post, reuseFresh: reuseFresh);
      if (!mounted ||
          widget.initial.id != postId ||
          !identical(_localStore, store) ||
          store?.owner.value != localOwner ||
          store?.generation != storeGeneration) return;
      if (store?.owner.value case final uid?) {
        if (!identical(detail.post, widget.initial) &&
            detail.favorited != null &&
            _favoriteWriteVersion == favoriteWriteVersion) {
          store!.recordFavorite(uid, detail.post.id, detail.favorited!,
              observedAt: fetchStartedAt);
        }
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
      if (scope != null && scope == _cacheScope) {
        PostDetailCache.shared.putDetail(scope, postId, detail, cacheToken);
      }
      setState(() {
        _detail = detail;
        if (!_mutating) {
          // An in-flight detail read may predate a successful like action.
          if (detail.liked != null && _likeWriteVersion == likeWriteVersion) {
            _likedOverride = null;
          }
          if (detail.favorited != null &&
              _favoriteWriteVersion == favoriteWriteVersion) {
            _favoriteOverride = null;
          }
        }
      });
    } catch (error) {
      if (mounted) {
        final classified = classifyUnexpectedError(
          error,
          fallbackMessage: Copy.unableToLoadThisPostTryAgain,
          diagnostics: DiagnosticLog.app,
        );
        setState(() {
          _error = classified.displayMessage;
          _errorDiagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadEntries(DetailTab tab,
      {bool refresh = false, bool useCache = false}) async {
    final state = _lists[tab]!;
    if (!refresh && (state.loading || !state.hasMore)) return;
    // A refresh supersedes older pages, including a request started before a write.
    final version = ++state.requestVersion;
    setState(() {
      state.loading = true;
      state.error = null;
      state.diagnosticTag = null;
      state.retryRefresh = refresh;
    });
    final page = refresh ? 1 : state.page;
    final scope = _cacheScope;
    final cacheToken = PostDetailCache.shared.epoch(widget.initial.id);
    final cacheable = scope != null &&
        tab == DetailTab.comments &&
        state.order == DetailOrder.hot &&
        page == 1;
    try {
      final cached = useCache && cacheable
          ? PostDetailCache.shared.comments(scope, widget.initial.id)
          : null;
      final result = cached ??
          await widget.api.fetchEntries(widget.initial.id, tab,
              page: page,
              order: tab == DetailTab.comments ? state.order : null,
              cursor: refresh ? null : state.cursor,
              authorUid: _post.authorUid);
      if (cached == null && cacheable && mounted) {
        PostDetailCache.shared
            .putComments(scope, widget.initial.id, result, cacheToken);
      }
      if (!mounted || version != state.requestVersion) return;
      setState(() {
        if (refresh) {
          state.entries.clear();
          state.resetFoldedState();
        }
        final ids = state.entries.map((e) => e.id).toSet();
        final fresh = result.entries.where((e) => ids.add(e.id)).toList();
        state.entries.addAll(fresh);
        state.hasMore =
            result.hasMore && (result.cursor != null || fresh.isNotEmpty);
        state.cursor = result.cursor;
        state.page = page + 1;
        state.attempted = true;
        if (result.source == 'desktop') {
          state.desktopTried = true;
          if (result.maxIdType != null) {
            state.lastDesktopMaxIdType = result.maxIdType;
          }
        } else if (result.source == 'mobile' && result.maxIdType != null) {
          state.lastMobileMaxIdType = result.maxIdType;
        }
        if (result.trendsText != null) state.trendsText = result.trendsText;
        if (result.totalNumber != null) state.totalNumber = result.totalNumber;
      });
    } catch (error) {
      if (mounted && version == state.requestVersion) {
        final classified = classifyUnexpectedError(
          error,
          fallbackMessage: Copy.unableToLoadTheListTryAgain,
          diagnostics: DiagnosticLog.app,
        );
        setState(() {
          state.error = classified.displayMessage;
          state.diagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      if (mounted && version == state.requestVersion)
        setState(() => state.loading = false);
    }
  }

  int _loadedCommentCount(_EntryState state) {
    var count = 0;
    for (final entry in state.entries) {
      count += 1 + (entry.replyCount ?? entry.replies.length);
    }
    return count;
  }

  bool _hasPossibleFoldedComments(_EntryState state) {
    if (_selected != DetailTab.comments ||
        !state.attempted ||
        state.loading ||
        state.hasMore ||
        state.error != null) {
      return false;
    }
    final expectedTotal = math.max(_post.comments, state.totalNumber ?? 0);
    if (expectedTotal <= 0) return false;
    return state.entries.isEmpty || _loadedCommentCount(state) < expectedTotal;
  }

  String? _meaningfulTrendsText(String? text) {
    final trimmed = text?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == '已加载全部评论') return null;
    return trimmed;
  }

  Future<void> _loadFoldedComments() async {
    final state = _lists[DetailTab.comments]!;
    if (state.loading ||
        state.foldedLoading ||
        state.foldedChecked ||
        _mutating) {
      return;
    }
    final version = state.requestVersion;
    setState(() {
      state.foldedLoading = true;
      state.foldedError = null;
      state.foldedDiagnosticTag = null;
    });
    try {
      final result = await widget.api.fetchFoldedComments(
        widget.initial.id,
        authorUid: _post.authorUid,
        order: state.order,
        existingIds: state.entries.map((e) => e.id).toSet(),
        desktopTried: state.desktopTried,
        lastDesktopMaxIdType: state.lastDesktopMaxIdType,
        lastMobileMaxIdType: state.lastMobileMaxIdType,
      );
      if (!mounted || version != state.requestVersion) return;
      setState(() {
        final ids = state.entries.map((e) => e.id).toSet();
        final fresh = [
          for (final entry in result.entries)
            if (ids.add(entry.id)) entry.withFolded(true),
        ];
        state.entries.addAll(fresh);
        state.foldedChecked = true;
        state.foldedAddedCount = fresh.length;
        if (result.trendsText != null) state.trendsText = result.trendsText;
        if (result.totalNumber != null) state.totalNumber = result.totalNumber;
      });
    } catch (error) {
      if (mounted && version == state.requestVersion) {
        final classified = classifyUnexpectedError(
          error,
          fallbackMessage: Copy.unableToLoadTheListTryAgain,
          diagnostics: DiagnosticLog.app,
        );
        setState(() {
          state.foldedError = classified.displayMessage;
          state.foldedDiagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      if (mounted && version == state.requestVersion) {
        setState(() => state.foldedLoading = false);
      }
    }
  }

  Future<void> _refresh() async {
    if (_mutating) return;
    _deferredTargetJump = null;
    _deferredTargetTab = null;
    _commentLikes.value = const {};
    _replyCountOverrides.clear();
    _threadCaches.clear();
    _threadEpoch++;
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
      initialText: repost ? repostChainPrefix(_post) : '',
      cursorAtStart: repost && _post.retweet != null,
      offerLongPressGuard: true,
      sendWithPhotoOptions: (text, photo, originalPhotos) => repost
          ? api.repost(widget.initial.id, text,
              photo: photo, originalPhotos: originalPhotos)
          : api.comment(widget.initial.id, text,
              photo: photo, originalPhotos: originalPhotos),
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

  Future<void> _composeForPost(
    PostActionsApi api,
    WeiboPost target, {
    required bool repost,
  }) async {
    if (_mutating || _loading || !ShareContent.validId(target.id)) return;
    final current = _captureActionSession(api);
    setState(() => _mutating = true);
    try {
      var effectiveTarget = target;
      if (repost) {
        if (target.canRepost == false) {
          throw const FeedException(Copy.repostingIsUnavailableForThisPost2);
        }
        if (target.canRepost == null || target.isLongText) {
          final detail = await widget.api.fetchPost(target.id);
          if (!current()) return;
          if (detail.canRepost == false) {
            throw const FeedException(Copy.repostingIsUnavailableForThisPost2);
          }
          effectiveTarget = detail.post;
        }
      }
      if (!current()) return;
      final sent = await openInteractionComposer(
        context,
        actions: api,
        title: repost ? Copy.repost : Copy.comment,
        target: DraftTarget(
            postId: target.id, quote: ComposerQuote.post(effectiveTarget)),
        quoteBelow: repost,
        allowEmpty: repost,
        initialText: repost ? repostChainPrefix(effectiveTarget) : '',
        cursorAtStart: repost && effectiveTarget.retweet != null,
        sendWithPhotoOptions: (text, photo, originalPhotos) => repost
            ? api.repost(target.id, text,
                photo: photo, originalPhotos: originalPhotos)
            : api.comment(target.id, text,
                photo: photo, originalPhotos: originalPhotos),
      );
      if (sent == true && current()) {
        showAppToast(
            context, ui(context, repost ? Copy.reposted : Copy.commentSent),
            tone: AppToastTone.success);
      }
    } catch (error) {
      if (current()) _actionError(error);
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<bool> _replyToComment(
    PostActionsApi actions,
    DetailEntry entry, {
    bool refreshTopList = true,
  }) async {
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
        sendWithPhotoOptions: (text, photo, originalPhotos) => actions.reply(
            widget.initial.id, entry.id, text,
            photo: photo, originalPhotos: originalPhotos),
      );
      if (sent != true || !mounted) return false;
      showAppToast(context, ui(context, Copy.replySent),
          tone: AppToastTone.success);
      if (refreshTopList) await _afterAction(DetailTab.comments);
      return true;
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  bool _canDeleteComment(DetailEntry entry) =>
      _ownerUid != null &&
      (entry.uid == _ownerUid || _post.authorUid == _ownerUid);

  Future<bool> _deleteComment(PostActionsApi actions, DetailEntry entry) async {
    if (!mounted || _mutating || !_canDeleteComment(entry)) return false;
    setState(() => _mutating = true);
    try {
      PostDetailCache.shared.invalidatePost(widget.initial.id);
      await actions.deleteComment(entry.id, expectedUid: _ownerUid!);
      PostDetailCache.shared.invalidatePost(widget.initial.id);
      if (!mounted) return false;
      _lists[DetailTab.comments]!.entries.removeWhere((e) => e.id == entry.id);
      _deletedCommentIds.value = {..._deletedCommentIds.value, entry.id};
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(context, strings.commentDeleted, tone: AppToastTone.success);
      return true;
    } catch (error) {
      if (mounted) _actionError(error);
      return false;
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  void _commentLikeChanged(String id, bool liked) {
    PostDetailCache.shared.invalidatePost(widget.initial.id);
    if (mounted) _commentLikes.value = {..._commentLikes.value, id: liked};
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
      if (target) {
        _likedAt = clock.now();
      } else {
        final likedAt = _likedAt;
        _likedAt = null;
        if (likedAt != null &&
            !FeedActionsSettings.longPressActions.value &&
            !FeedActionsSettings.showedLikeGuardHint &&
            clock.now().difference(likedAt) <= const Duration(seconds: 3) &&
            mounted) {
          FeedActionsSettings.markLikeGuardHintShown();
          final strings = AppLocalizations.of(context) ??
              lookupAppLocalizations(Localizations.localeOf(context));
          showAppToast(
            context,
            strings.feedLikeAccidentalTap,
            actionLabel: strings.composeGuardEnable,
            persist: false,
            onAction: () {
              unawaited(FeedActionsSettings.setLongPressActions(true));
              if (mounted) {
                showAppToast(
                  context,
                  strings.settingsEnabled,
                  tone: AppToastTone.success,
                );
              }
            },
          );
        }
      }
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
    if (_mutating) return;
    final store = _localStore;
    final owner = store?.owner.value;
    final generation = store?.generation;
    final id = widget.initial.id;
    bool current() =>
        mounted &&
        widget.initial.id == id &&
        identical(_localStore, store) &&
        store?.owner.value == owner &&
        store?.generation == generation;
    unawaited(AppHaptics.light(context));
    final target = !_favorited;
    setState(() => _mutating = true);
    try {
      await api.setFavorited(id, target, expectedUid: owner);
      if (!current()) return;
      _recordFavorite(target);
      showAppToast(
          context, ui(context, target ? Copy.bookmarked : Copy.bookmarkRemoved),
          tone: AppToastTone.success);
    } catch (error) {
      if (current()) {
        if (inferredFavoriteStateFromError(error) case final inferred?) {
          _recordFavorite(inferred);
        }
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
      PostDetailCache.shared.invalidatePost(id);
      final result = await actions.setPinned(id, pinned, expectedUid: owner);
      PostDetailCache.shared.invalidatePost(id);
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
        _errorDiagnosticTag = null;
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
      PostDetailCache.shared.invalidatePost(_post.id);
      final verified = await actions.changeVisibility(state, target);
      PostDetailCache.shared.invalidatePost(_post.id);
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
        _errorDiagnosticTag = null;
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
      MessagesApi.recordDeletedPost(id);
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

  Future<void> _saveAllMedia(List<SaveablePostMedia> items) async {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final hasVideos = items.any((item) => item is SaveableMediaVideo);
    final tracker = SavedImageTracker.instance;
    final unsaved =
        items.where((item) => !tracker.hasSavedSync(item.trackingUrl)).toList();
    var targets = items;
    if (unsaved.isEmpty) {
      final single = !hasVideos && items.length == 1;
      final confirmed = await showAppConfirmDialog(
        context,
        title: single
            ? strings.mediaAlreadySaved
            : hasVideos
                ? strings.detailAllMediaSaved
                : strings.detailAllImagesSaved,
        message: single
            ? strings.mediaAlreadySavedMessage
            : hasVideos
                ? strings.detailAllMediaSavedMessage(items.length)
                : strings.detailAllImagesSavedMessage(items.length),
        cancelLabel: strings.cancel,
        confirmLabel: strings.mediaSaveAgain,
      );
      if (!confirmed || !mounted) return;
    } else if (unsaved.length < items.length) {
      final choice = await showAppActionSheet<_MediaSaveChoice>(
        context,
        title: hasVideos
            ? strings.detailSomeMediaSaved
            : strings.detailSomeImagesSaved,
        actions: [
          AppSheetAction(
            value: _MediaSaveChoice.unsaved,
            highlighted: true,
            label: hasVideos
                ? strings.detailSaveUnsavedMedia(unsaved.length)
                : strings.detailSaveUnsavedImages(unsaved.length),
          ),
          AppSheetAction(
            value: _MediaSaveChoice.all,
            label: strings.detailSaveAllAgain(items.length),
          ),
        ],
        footerAction: AppSheetAction(
          value: _MediaSaveChoice.cancel,
          label: strings.cancel,
        ),
      );
      if (!mounted || choice == null || choice == _MediaSaveChoice.cancel)
        return;
      if (choice == _MediaSaveChoice.unsaved) targets = unsaved;
    }
    await _executeSaveMedia(targets);
  }

  Future<void> _executeSaveMedia(List<SaveablePostMedia> targets) async {
    if (!mounted || targets.isEmpty) return;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final progress = ValueNotifier<int>(0);
    final total = targets.length;
    final hasVideos = targets.any((item) => item is SaveableMediaVideo);
    final failed = <SaveablePostMedia>[];
    var cancelled = false;
    var permissionDenied = false;
    ModalRoute<void>? dialog;
    bool active() => mounted && !cancelled && dialog?.isCurrent == true;

    final closed = showAppDialog<void>(
      context,
      barrierDismissible: false,
      builder: (dialogContext) {
        dialog = ModalRoute.of<void>(dialogContext);
        return PopScope(
          canPop: false,
          child: AppDialog(
            title: Text(strings.mediaSaving),
            content: ValueListenableBuilder<int>(
              valueListenable: progress,
              builder: (_, completed, child) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LinearProgressIndicator(value: completed / total),
                  const SizedBox(height: 12),
                  Text('${math.min(completed + 1, total)} / $total'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  cancelled = true;
                  Navigator.of(dialogContext).pop();
                },
                child: Text(strings.cancel),
              ),
            ],
          ),
        );
      },
    );
    try {
      // Wait for the route even when the saver completes synchronously.
      await WidgetsBinding.instance.endOfFrame;
      final saver = widget.mediaSaverFactory?.call(isActive: active) ??
          MediaSaver(store: _localStore, isActive: active);
      for (var i = 0; i < total && active(); i++) {
        final item = targets[i];
        final candidates = switch (item) {
          SaveableMediaImage(:final image) => originalImageCandidates(image),
          SaveableMediaVideo(:final video) => videoSaveCandidates(video),
        };
        try {
          if (candidates.isEmpty) throw const FormatException();
          for (final url in candidates) {
            if (!active()) return;
            try {
              switch (item) {
                case SaveableMediaImage(:final image):
                  await saver.save(url,
                      livePhotoVideoUrl: image.isLivePhoto
                          ? mediaUrl(image.liveVideoUrl)
                          : null);
                case SaveableMediaVideo():
                  await saver.save(url, video: true);
              }
              unawaited(
                  SavedImageTracker.instance.recordSaved(item.trackingUrl));
              break;
            } on IOException catch (error) {
              if (error is FileSystemException || url == candidates.last)
                rethrow;
            }
          }
        } on MediaCacheCancelled {
          return;
        } on PlatformException catch (error) {
          if (error.code == 'photos_permission') {
            permissionDenied = true;
            break;
          }
          failed.add(item);
        } catch (_) {
          failed.add(item);
        }
        progress.value = i + 1;
      }
      if (!active()) return;
    } finally {
      final route = dialog;
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
      await closed;
      progress.dispose();
    }
    if (!mounted || cancelled) return;
    if (permissionDenied) {
      showAppToast(context, strings.mediaPhotoPermission,
          tone: AppToastTone.error);
    } else if (failed.isEmpty) {
      unawaited(AppHaptics.medium(context));
      showAppToast(context, strings.mediaSavedToPhotos,
          tone: AppToastTone.success);
    } else {
      showAppToast(
        context,
        failed.length == total
            ? strings.mediaSaveFailed
            : hasVideos
                ? strings.detailMediaSavePartial(
                    total - failed.length, failed.length)
                : strings.detailImagesSavePartial(
                    total - failed.length, failed.length),
        tone: AppToastTone.error,
        actionLabel: strings.retry,
        onAction: () => _executeSaveMedia(failed),
      );
    }
  }

  bool get _isPostEdited =>
      _post.editCount > 0 ||
      EditHistoryStore.instance.hasLocalHistory(_post.id);

  Future<void> _openEditHistory() {
    final post = _post;
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EditHistoryPage(
          post: post,
          loadHistory: () => fetchWeiboEditHistory(widget.api.getJson, post.id),
          getJson: widget.api.getJson,
        ),
      ),
    );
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
    final saveableMedia = collectPostSaveableMedia(_post);
    final hasImages = saveableMedia.any((m) => m is SaveableMediaImage);
    final hasVideos = saveableMedia.any((m) => m is SaveableMediaVideo);
    final count = saveableMedia.length;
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
          highlighted: _favorited,
          hapticOnSelect: false,
          enabled: actions != null && !_mutating,
        ),
        if (_isPostEdited)
          AppSheetAction(
            value: _PostMenuAction.viewEditHistory,
            label: strings.viewEditHistory,
            icon: Icons.history_rounded,
          ),
        if (_post.text.trim().isNotEmpty) ...[
          AppSheetAction(
            value: _PostMenuAction.copyFullText,
            label: strings.copyFullText,
            icon: Icons.content_copy_outlined,
          ),
          AppSheetAction(
            value: _PostMenuAction.translate,
            label: strings.translateText,
            icon: Icons.translate,
          ),
        ],
        if (saveableMedia.isNotEmpty)
          AppSheetAction(
            value: _PostMenuAction.saveAllMedia,
            icon: Icons.download_outlined,
            label: switch ((hasImages, hasVideos)) {
              (_, false) => count == 1
                  ? strings.detailSaveOriginalImage
                  : strings.detailSaveAllOriginalImages(count),
              (false, true) => count == 1
                  ? strings.detailSaveVideo
                  : strings.detailSaveAllVideos(count),
              (true, true) => strings.detailSaveAllMedia(count),
            },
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
      _PostMenuAction.saveAllMedia => _saveAllMedia(saveableMedia),
      _PostMenuAction.viewEditHistory => _openEditHistory(),
      _PostMenuAction.favorite => _toggleFavorite(actions!),
      _PostMenuAction.edit => _edit(actions!),
      _PostMenuAction.pin => _togglePin(actions!),
      _PostMenuAction.visibility => _changeVisibility(actions!),
      _PostMenuAction.delete => _delete(actions!),
      _PostMenuAction.saveOffline => _saveOffline(store!, uid!),
      _PostMenuAction.removeOffline => _removeOffline(store!, uid!, current),
      _PostMenuAction.copyFullText =>
        _copyFullText(_post.text, strings, current),
      _PostMenuAction.translate => showTextTranslation(context, _post.text),
    };
  }

  Future<void> _copyFullText(
    String text,
    AppLocalizations strings,
    bool Function() current,
  ) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (current()) {
        showAppToast(context, strings.shareCopied, tone: AppToastTone.success);
      }
    } catch (_) {
      if (mounted) {
        showAppToast(context, strings.shareFailed, tone: AppToastTone.error);
      }
    }
  }

  double? _tabsTopOffset() {
    final renderObject = _tabsKey.currentContext?.findRenderObject();
    final viewport = RenderAbstractViewport.maybeOf(renderObject);
    if (renderObject == null || viewport == null) return null;
    return math.max(0.0, viewport.getOffsetToReveal(renderObject, 0.0).offset);
  }

  void _changeOrder(DetailOrder order) {
    final tab = _selected;
    final state = _lists[tab]!;
    if (state.order == order || _mutating) return;
    double? targetOffset;
    double? anchorSpacer;
    if (_scroll.hasClients) {
      final currentOffset = _scroll.offset;
      final tabsTop = _tabsTopOffset();
      targetOffset =
          tabsTop != null ? math.min(currentOffset, tabsTop) : currentOffset;
      if (targetOffset > 0) {
        final viewportHeight = _scroll.position.viewportDimension;
        final anchorBase = tabsTop ?? targetOffset;
        final neededSpacer = targetOffset + viewportHeight - anchorBase - 120;
        if (neededSpacer > 0) anchorSpacer = neededSpacer;
      }
    }
    setState(() {
      state.order = order;
      state.entries.clear();
      state.resetFoldedState();
      state.cursor = null;
      state.page = 1;
      state.hasMore = true;
      state.offset = targetOffset ?? 0;
      _sortAnchorSpacer = anchorSpacer;
    });
    if (targetOffset != null && _scroll.hasClients) {
      final clamped = targetOffset.clamp(0.0, _scroll.position.maxScrollExtent);
      if ((_scroll.offset - clamped).abs() > 0.5) {
        _scroll.jumpTo(clamped);
      }
    }
    unawaited(_loadEntries(tab, refresh: true).whenComplete(() {
      if (!mounted) return;
      if (_sortAnchorSpacer != null) {
        setState(() => _sortAnchorSpacer = null);
      }
      if (targetOffset != null &&
          _selected == tab &&
          _scroll.hasClients &&
          targetOffset > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _selected != tab || !_scroll.hasClients) return;
          final maxExtent = _scroll.position.maxScrollExtent;
          if (_scroll.offset > maxExtent) {
            _scroll.jumpTo(maxExtent);
          }
        });
      }
    }));
  }

  void _select(DetailTab tab, {bool haptic = true}) {
    if (tab == _selected) return;
    if (haptic) unawaited(AppHaptics.selection(context));
    if (_scroll.hasClients) _lists[_selected]!.offset = _scroll.offset;
    setState(() => _selected = tab);
    final state = _lists[tab]!;
    if (!state.attempted && state.error == null) _loadEntries(tab);
    final targetTab = tab;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _selected == targetTab && _scroll.hasClients) {
        _scroll
            .jumpTo(math.min(state.offset, _scroll.position.maxScrollExtent));
      }
    });
  }

  void _openPost(WeiboPost post) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PostDetailPage(initial: post, api: widget.api)));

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
                    [
                      ui(context, tab.label),
                      formatInteractionCount(context, _count(tab)),
                    ],
                  ),
              },
              selected: _selected,
              page: _tabSwipeProgress,
              onSelected: _select,
              onDoubleTapSelected: () => unawaited(performTopTabDoubleTap(
                scroll: _scroll,
                scrollToTop: () => scrollControllerToTop(_scroll),
                onRefresh: _refreshController.trigger,
              )),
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
              padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
              child: ReplyOrderToggle(
                key: const ValueKey('detail-comment-order'),
                order: commentsState.order,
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

  Widget _buildDetail(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_deletedCommentIds, _commentLikes]),
        builder: (context, _) => _detailContent(context),
      );

  Widget _detailContent(BuildContext context) {
    final state = _lists[_selected]!;
    final actions = PostActions.maybeOf(context);
    final enabled =
        actions != null && !_loading && !_mutating && _detail != null;
    final localizations = AppLocalizations.of(context);
    final localEnabled =
        ReadingScope.of(context)?.owner.value != null && localizations != null;
    final parentId =
        _selected == DetailTab.comments ? widget.focusParentCommentId : null;
    final deleted = _deletedCommentIds.value;
    final target = parentId != null ? null : widget.notificationTarget;
    final focused = target != null &&
            target.tab == _selected &&
            (_selected != DetailTab.comments ||
                !deleted.contains(target.entry.id))
        ? target
        : null;
    final focusedId = parentId ?? focused?.entry.id;
    final visible = state.entries.where(
        (e) => _selected != DetailTab.comments || !deleted.contains(e.id));
    final targetInList = visible.where((e) => e.id == focusedId).firstOrNull;
    final rows = visible.where((e) => e.id != focusedId).toList();

    Widget interaction(DetailEntry entry,
            {Key? key,
            bool preview = false,
            String? focusReplyId,
            ValueChanged<VoidCallback?>? onDeferredTargetReady,
            bool placeholder = false}) =>
        _DetailInteractionRow(
          key: key ?? ValueKey((_selected, entry.id, _threadEpoch)),
          postId: widget.initial.id,
          postAuthorUid: _post.authorUid,
          likedOverrides: _commentLikes,
          onLikeChanged: _commentLikeChanged,
          deletedIds: _deletedCommentIds,
          ownerUidListenable: _ownerUidListenable,
          actionsEnabledListenable: _actionsEnabledListenable,
          canDeleteEntry: _canDeleteComment,
          onDeleteEntry: actions == null
              ? null
              : (entry) => _deleteComment(actions, entry),
          onOpenReplyComposer: actions == null
              ? null
              : (target) =>
                  _replyToComment(actions, target, refreshTopList: false),
          focusReplyFallback: focusReplyId == null ? null : widget.focusComment,
          initialCache: _threadCaches[entry.id],
          countOverride: _replyCountOverrides[entry.id],
          onCacheUpdated: (cache) {
            if (!mounted) return;
            _threadCaches[entry.id] = cache;
            _replyCountOverrides[entry.id] = cache.totalCount;
          },
          onAutoOpen: () => _notificationDrawerOpened = true,
          entry: entry,
          getJson: widget.api.getJson,
          comment: _selected == DetailTab.comments,
          repost: _selected == DetailTab.reposts,
          actionsEnabled: !_mutating,
          onOpenPost: entry.post == null ? null : () => _openPost(entry.post!),
          onRepostEntry:
              _selected == DetailTab.reposts && actions != null && !_mutating
                  ? (post) => _composeForPost(actions, post, repost: true)
                  : null,
          onCommentEntry:
              _selected == DetailTab.reposts && actions != null && !_mutating
                  ? (post) => _composeForPost(actions, post, repost: false)
                  : null,
          onReply:
              _selected == DetailTab.comments && actions != null && !_mutating
                  ? (comment) =>
                      _replyToComment(actions, comment, refreshTopList: false)
                  : null,
          loadReplies: _selected == DetailTab.comments && !preview
              ? (cursor, order) => widget.api.fetchReplies(
                    entry.id,
                    authorUid: _post.authorUid,
                    cursor: cursor,
                    order: order,
                  )
              : null,
          focusReplyId: focusReplyId,
          userScrolls: _userScrolls,
          onDeferredTargetReady: onDeferredTargetReady,
          placeholder: placeholder,
        );
    final focusedThread = parentId == null || deleted.contains(parentId)
        ? null
        : interaction(
            targetInList ??
                widget.focusParent ??
                DetailEntry(id: parentId, author: '', text: ''),
            key: ValueKey(('focus-thread', parentId, _threadEpoch)),
            focusReplyId:
                _notificationDrawerOpened ? null : widget.focusCommentId,
            onDeferredTargetReady: (jump) {
              if (!mounted) return;
              setState(() {
                _deferredTargetTab = jump == null ? null : DetailTab.comments;
                _deferredTargetJump = jump == null
                    ? null
                    : () {
                        setState(() {
                          _deferredTargetJump = null;
                          _deferredTargetTab = null;
                        });
                        jump();
                      };
              });
            },
            placeholder: targetInList == null && widget.focusParent == null,
          );
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final firstFoldedIndex = _selected == DetailTab.comments
        ? rows.indexWhere((entry) => entry.folded)
        : -1;
    final showFoldedPrompt = _hasPossibleFoldedComments(state);
    final colors = Theme.of(context).colorScheme;
    final interactionSlivers = <Widget>[
      if (focusedThread != null)
        SliverToBoxAdapter(
            child: KeyedSubtree(key: _notificationKey, child: focusedThread)),
      if (focused != null)
        SliverToBoxAdapter(
          child: AnimatedContainer(
            key: _notificationKey,
            duration: appReduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 280),
            color: _highlightNotification
                ? Theme.of(context).colorScheme.primary.withValues(alpha: .16)
                : Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (targetInList == null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      strings.detailFromNotification,
                      style: Theme.of(context).textTheme.labelMedium,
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
          final row = interaction(rows[index]);
          if (index != firstFoldedIndex) {
            return row;
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _foldedDivider(context, strings.detailFoldedCommentsDivider),
              row,
            ],
          );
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
          showEnd: !(_selected == DetailTab.comments &&
              state.entries.isEmpty &&
              showFoldedPrompt),
          error: state.error,
          diagnosticTag: state.diagnosticTag,
          onLoadMore: () => _loadEntries(_selected),
          onRetry: () => _loadEntries(_selected, refresh: state.retryRefresh),
          endLabel: state.entries.isEmpty
              ? switch (_selected) {
                  DetailTab.reposts => Copy.noRepostsYet,
                  DetailTab.comments => Copy.noCommentsYet,
                  DetailTab.likes => Copy.noLikesYet,
                }
              : Copy.youReAllCaughtUp,
        )),
      if (_selected == DetailTab.comments &&
          state.attempted &&
          !state.loading &&
          !state.hasMore &&
          state.error == null &&
          (state.foldedLoading ||
              state.foldedError != null ||
              showFoldedPrompt))
        SliverToBoxAdapter(
          child: _foldedCommentsFooter(context, state, strings),
        ),
      if (_sortAnchorSpacer case final spacer?
          when state.loading && state.entries.isEmpty)
        SliverToBoxAdapter(child: SizedBox(height: spacer)),
      // Reserve the floating bar's height so the last row can scroll clear.
      const SliverSafeArea(
        top: false,
        left: false,
        right: false,
        sliver: SliverToBoxAdapter(child: SizedBox(height: 96)),
      ),
    ];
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
                    onPressed: actions != null ||
                            localEnabled ||
                            _isPostEdited ||
                            _post.text.trim().isNotEmpty ||
                            collectPostSaveableMedia(_post).isNotEmpty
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
                  TabSwipeDetector<DetailTab>(
                      tabs: DetailTab.values,
                      selected: _selected,
                      progress: _tabSwipeProgress,
                      onSelected: (tab) => _select(tab, haptic: false),
                      child: AppRefreshIndicator(
                          controller: _refreshController,
                          onRefresh: _refresh,
                          child: AutoPagination(
                              key: ValueKey(_selected),
                              enabled: state.attempted &&
                                  state.hasMore &&
                                  !state.loading &&
                                  state.error == null &&
                                  !_mutating &&
                                  !_revealingNotification,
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
                                          child: PostPollDetailScope(
                                            child: PostCard(
                                              post: _post,
                                              metadataFallback: widget.initial,
                                              getJson: widget.api.getJson,
                                              showMetrics: false,
                                              detailLayout: true,
                                              onOpenRetweet: (post) =>
                                                  Navigator.of(context).push(
                                                MaterialPageRoute<void>(
                                                  builder: (_) =>
                                                      PostDetailPage(
                                                    initial: post,
                                                    api: widget.api,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (_detail?.canRepost == false)
                                          SliverToBoxAdapter(
                                            child: Container(
                                              margin: const EdgeInsets.fromLTRB(
                                                  16, 4, 16, 8),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 8),
                                              decoration: BoxDecoration(
                                                color:
                                                    colors.surfaceContainerLow,
                                                borderRadius:
                                                    BorderRadius.circular(
                                                        appInputRadius),
                                              ),
                                              child: UiText(
                                                Copy.repostingIsUnavailableForThisPost,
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
                                              child: AppStateView(
                                                  title: message,
                                                  retryLabel: Copy.retry,
                                                  onRetry: _mutating
                                                      ? null
                                                      : _loadPost,
                                                  diagnosticTag: _error != null
                                                      ? _errorDiagnosticTag
                                                      : null)),
                                        SliverToBoxAdapter(
                                            child: KeyedSubtree(
                                                key: _tabsKey,
                                                child: _buildTabs(context))),
                                        SliverHorizontalSlide(
                                          progress: _tabSwipeProgress,
                                          activeIndex: _selected.index,
                                          sliver: SliverMainAxisGroup(
                                            slivers: interactionSlivers,
                                          ),
                                        ),
                                      ]))))),
                  if (_deferredTargetJump != null &&
                      _deferredTargetTab == _selected)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 0,
                      child: SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            heightFactor: 1,
                            widthFactor: 1,
                            child: AppPillButton(
                              key: const ValueKey(
                                  'detail-jump-to-target-comment'),
                              compact: true,
                              icon: Icons.arrow_downward_rounded,
                              label: Text(strings.detailJumpToTargetComment),
                              onPressed: _deferredTargetJump,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              )),
        ));
  }

  Widget _foldedDivider(BuildContext context, String label) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final line = Expanded(
      child: Divider(
        height: 1,
        thickness: appCardDividerThickness,
        color: appCardDividerColor(theme),
      ),
    );
    return Padding(
      key: const ValueKey('folded-comments-divider'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }

  Widget _foldedCommentsFooter(
    BuildContext context,
    _EntryState state,
    AppLocalizations strings,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    Widget body;
    if (state.foldedLoading) {
      body = Row(
        key: const ValueKey('folded-comments-loading'),
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Flexible(
              child:
                  Text(strings.detailLoadingFoldedComments, style: mutedStyle)),
        ],
      );
    } else if (state.foldedError != null) {
      body = Column(
        key: const ValueKey('folded-comments-error'),
        mainAxisSize: MainAxisSize.min,
        children: [
          UiText(state.foldedError!,
              textAlign: TextAlign.center, style: mutedStyle),
          const SizedBox(height: 10),
          AppPillButton(
            key: const ValueKey('retry-folded-comments'),
            compact: true,
            icon: Icons.refresh_rounded,
            label: Text(strings.detailFoldedLoadFailedRetry),
            onPressed: _mutating ? null : _loadFoldedComments,
          ),
        ],
      );
    } else if (!state.foldedChecked) {
      final status = _meaningfulTrendsText(state.trendsText) ??
          (state.entries.isEmpty ? strings.detailPossibleFoldedComments : null);
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status != null) ...[
            Text(status, textAlign: TextAlign.center, style: mutedStyle),
            const SizedBox(height: 10),
          ],
          AppPillButton(
            key: const ValueKey('load-folded-comments'),
            compact: true,
            label: Text(strings.detailLoadFoldedComments),
            onPressed: _mutating ? null : _loadFoldedComments,
          ),
        ],
      );
    } else if (state.foldedAddedCount == 0) {
      body = Text(
        _meaningfulTrendsText(state.trendsText) ??
            strings.detailNoFoldedCommentsFound,
        key: const ValueKey('folded-comments-empty'),
        textAlign: TextAlign.center,
        style: mutedStyle,
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      child: Center(child: body),
    );
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      if ((notification is ScrollStartNotification &&
              notification.dragDetails != null) ||
          (notification is UserScrollNotification &&
              notification.direction != ScrollDirection.idle)) {
        _userScrolls.value++;
        if (_sortAnchorSpacer != null) {
          setState(() => _sortAnchorSpacer = null);
        }
      }
    }
    return false;
  }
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
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final actions = ValueListenableBuilder<bool>(
      valueListenable: FeedActionsSettings.longPressActions,
      builder: (context, longPressActions, _) {
        VoidCallback? shortTapHint() => longPressActions
            ? () =>
                showAppToast(context, strings.longPressToRepostAndCommentHint)
            : null;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PostActionButton(
                action: PostAction.repost,
                iconOnly: true,
                longPress: longPressActions,
                onShortTap: shortTapHint(),
                onPressed: onRepost,
              ),
              PostActionButton(
                action: PostAction.comment,
                iconOnly: true,
                longPress: longPressActions,
                onShortTap: shortTapHint(),
                onPressed: onComment,
              ),
              PostActionButton(
                action: PostAction.like,
                iconOnly: true,
                liked: liked,
                label: liked ? Copy.detailActionLiked : Copy.detailActionLike,
                longPress: longPressActions,
                onShortTap: shortTapHint(),
                onPressed: onLike,
              ),
            ],
          ),
        );
      },
    );
    final fill =
        appIsAmoled(colors) ? colors.surface : colors.surfaceContainerHigh;
    final quality = appGlassQuality(context);
    final surface = quality == GlassQuality.minimal
        ? Material(
            color: fill,
            shape:
                StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
            elevation: 3,
            child: actions,
          )
        : GlassContainer(
            shape: const LiquidRoundedSuperellipse(borderRadius: 24),
            quality: quality ?? GlassQuality.standard,
            useOwnLayer: true,
            settings: appLiquidGlassSettings(
              context,
              glassColor: fill.withValues(alpha: .80),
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
    required this.postId,
    required this.postAuthorUid,
    required this.likedOverrides,
    required this.deletedIds,
    this.ownerUidListenable,
    this.actionsEnabledListenable,
    required this.onLikeChanged,
    required this.canDeleteEntry,
    required this.onDeleteEntry,
    required this.onOpenReplyComposer,
    required this.onCacheUpdated,
    required this.onAutoOpen,
    this.initialCache,
    this.countOverride,
    this.focusReplyFallback,
    required this.entry,
    required this.getJson,
    required this.comment,
    this.repost = false,
    required this.actionsEnabled,
    required this.onOpenPost,
    this.onRepostEntry,
    this.onCommentEntry,
    required this.onReply,
    required this.loadReplies,
    this.focusReplyId,
    this.userScrolls,
    this.onDeferredTargetReady,
    this.placeholder = false,
  });

  final String postId;
  final String? postAuthorUid;
  final ValueListenable<Map<String, bool>> likedOverrides;
  final ValueListenable<Set<String>> deletedIds;
  final ValueListenable<String?>? ownerUidListenable;
  final ValueListenable<bool>? actionsEnabledListenable;
  final void Function(String, bool) onLikeChanged;
  final bool Function(DetailEntry) canDeleteEntry;
  final Future<bool> Function(DetailEntry)? onDeleteEntry, onOpenReplyComposer;
  final ValueChanged<SubCommentCacheSnapshot> onCacheUpdated;
  final VoidCallback onAutoOpen;
  final SubCommentCacheSnapshot? initialCache;
  final int? countOverride;
  final DetailEntry? focusReplyFallback;
  final DetailEntry entry;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final bool comment, repost, actionsEnabled;
  final VoidCallback? onOpenPost;
  final Future<void> Function(WeiboPost)? onRepostEntry, onCommentEntry;
  final Future<bool> Function(DetailEntry)? onReply;
  final Future<DetailEntries> Function(FeedCursor? cursor, DetailOrder order)?
      loadReplies;

  /// A sub-comment to locate, reveal and briefly highlight inline.
  final String? focusReplyId;

  /// Notifies user scrolls; one during a seek defers the reveal to a pill.
  final ValueListenable<int>? userScrolls;
  final ValueChanged<VoidCallback?>? onDeferredTargetReady;

  /// The parent is only known by ID; its header appears once replies load it.
  final bool placeholder;

  @override
  State<_DetailInteractionRow> createState() => _DetailInteractionRowState();
}

class _DetailInteractionRowState extends State<_DetailInteractionRow> {
  static const _previewCount = 2;
  static const _inlineSubCommentLimit = 5;
  static const _maxLocatePages = 5;

  late SubCommentCacheSnapshot _cache;
  final _focusKey = GlobalKey();
  final _commentMenuKey = GlobalKey<CommentLikeMenuState>();
  final _replyMenuKeys = <String, GlobalKey<CommentLikeMenuState>>{};
  final _knownReplyIds = <String>{};
  bool _expanded = false, _loading = false, _failed = false;
  bool _highlight = false,
      _locating = false,
      _locateCancelled = false,
      _fallback = false;
  bool _autoOpenedDrawer = false, _drawerOpen = false;
  DetailOrder? _pendingOrder, _retryOrder;
  bool get _orderSwitching => _pendingOrder != null;
  bool get _loaded => _cache.loaded;
  bool get _hasMore => _cache.hasMore;
  DetailOrder get _replyOrder => _cache.order;
  Map<String, DetailEntry> get _replies => _cache.replies;
  bool? _repostLiked;
  bool _repostLikeBusy = false;
  bool _repostMenuOpen = false;
  int? _repostLikeGeneration;
  DetailEntry? get _root => _cache.rootEntry;
  Timer? _highlightTimer;
  int _requestVersion = 0;

  DetailEntry get _entry => _root ?? widget.entry;
  bool get _showHeader => _root != null || !widget.placeholder;

  @override
  void initState() {
    super.initState();
    _cache = widget.initialCache ?? SubCommentCacheSnapshot.empty(widget.entry);
    _rememberReplies();
    if (widget.focusReplyId != null && widget.loadReplies != null) {
      _expanded = true;
      _locating = true;
      widget.userScrolls?.addListener(_cancelLocate);
      unawaited(_locate(widget.focusReplyId!));
    }
  }

  @override
  void didUpdateWidget(covariant _DetailInteractionRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entry, widget.entry)) {
      _repostLiked = null;
    }
    if (oldWidget.entry.id != widget.entry.id) {
      _replyMenuKeys.clear();
    }
  }

  @override
  void dispose() {
    _locateCancelled = true;
    widget.userScrolls?.removeListener(_cancelLocate);
    _highlightTimer?.cancel();
    super.dispose();
  }

  void _cancelLocate() {
    _locateCancelled = true;
    widget.userScrolls?.removeListener(_cancelLocate);
  }

  void _rememberReplies() {
    _knownReplyIds.addAll(widget.entry.replies.map((e) => e.id));
    _knownReplyIds.addAll(_entry.replies.map((e) => e.id));
    _knownReplyIds.addAll(_replies.keys);
    if (widget.focusReplyFallback case final entry?)
      _knownReplyIds.add(entry.id);
  }

  int get _deletedReplyCount =>
      _knownReplyIds.where(widget.deletedIds.value.contains).length;
  int get _displayCount => math.max(
      0,
      math.max(math.max(_entry.replyCount ?? 0, _entry.replies.length),
              math.max(_cache.totalCount, widget.countOverride ?? 0)) -
          _deletedReplyCount);

  void _offerDeferredJump(String id) {
    widget.onDeferredTargetReady?.call(() {
      if (!mounted || widget.deletedIds.value.contains(id)) return;
      if (_displayCount > _inlineSubCommentLimit || _hasMore) {
        if (_autoOpenedDrawer || ModalRoute.of(context)?.isCurrent == false) {
          return;
        }
        _autoOpenedDrawer = true;
        widget.onAutoOpen();
        unawaited(_openDrawer(focusId: id));
      } else {
        setState(() {
          _expanded = true;
          _fallback = !_replies.containsKey(id);
        });
        unawaited(_reveal(force: true));
      }
    });
  }

  Future<void> _locate(String id) async {
    try {
      if (!_loaded) await _load();
      if (!mounted || !_locating || _failed) return;
      final needsDrawer = _displayCount > _inlineSubCommentLimit || _hasMore;
      final hasInlineTarget = !widget.deletedIds.value.contains(id) &&
          (_replies.containsKey(id) || widget.focusReplyFallback?.id == id);
      if (_locateCancelled) {
        if (!widget.deletedIds.value.contains(id) &&
            (needsDrawer || hasInlineTarget)) {
          setState(() {
            if (needsDrawer) {
              _expanded = false;
            } else {
              _expanded = true;
              _fallback = !_replies.containsKey(id);
            }
          });
          _offerDeferredJump(id);
        }
        return;
      }
      if (needsDrawer) {
        setState(() => _expanded = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              _autoOpenedDrawer ||
              widget.deletedIds.value.contains(id) ||
              ModalRoute.of(context)?.isCurrent == false) {
            return;
          }
          if (_locateCancelled) {
            _offerDeferredJump(id);
            return;
          }
          _autoOpenedDrawer = true;
          widget.onAutoOpen();
          unawaited(_openDrawer(focusId: id));
        });
      } else if (hasInlineTarget) {
        _fallback = !_replies.containsKey(id);
        await _reveal();
      }
    } finally {
      if (mounted) {
        _locating = false;
        widget.userScrolls?.removeListener(_cancelLocate);
      }
    }
  }

  Future<void> _reveal({bool force = false}) async {
    setState(() => _highlight = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || (!force && (!_locating || _locateCancelled))) return;
    final target = _focusKey.currentContext;
    if (target != null) {
      final reduce = appReduceMotion(context);
      await Scrollable.ensureVisible(target,
          alignment: .2,
          duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic);
    }
    if (!mounted) return;
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlight = false);
    });
  }

  Future<void> _load(
      {bool more = false, bool merge = false, DetailOrder? order}) async {
    final loader = widget.loadReplies;
    if (loader == null ||
        (_loading && !merge && order == null) ||
        (more && !_hasMore)) return;
    final requested = order ?? _replyOrder;
    final version = ++_requestVersion;
    setState(() {
      _loading = true;
      _failed = false;
      _retryOrder = null;
      _pendingOrder = requested == _replyOrder ? null : requested;
    });
    try {
      final result = await loader(more ? _cache.cursor : null, requested);
      if (!mounted || version != _requestVersion) return;
      _acceptCache(_cache.withPage(widget.entry, result,
          requestedOrder: requested, more: more, merge: merge));
    } catch (_) {
      if (mounted && version == _requestVersion) {
        setState(() {
          _failed = true;
          _retryOrder = _pendingOrder;
        });
      }
    } finally {
      if (mounted && version == _requestVersion) {
        setState(() {
          _loading = false;
          _pendingOrder = null;
        });
      }
    }
  }

  void _acceptCache(SubCommentCacheSnapshot cache) {
    setState(() {
      _cache = cache;
      _rememberReplies();
    });
    widget.onCacheUpdated(cache);
  }

  Future<void> _openDrawer({String? focusId, String? chainFocusId}) async {
    final loader = widget.loadReplies;
    if (loader == null || _drawerOpen) return;
    widget.onDeferredTargetReady?.call(null);
    _drawerOpen = true;
    final update = widget.onCacheUpdated;
    try {
      await showSubCommentSheet(
        context,
        postId: widget.postId,
        postAuthorUid: widget.postAuthorUid,
        rootEntry: widget.entry,
        rootIsPlaceholder: widget.placeholder,
        getJson: widget.getJson,
        loadReplies: loader,
        likeOverrides: widget.likedOverrides,
        onLikeChanged: widget.onLikeChanged,
        deletedIds: widget.deletedIds,
        canDeleteEntry: widget.canDeleteEntry,
        ownerUidListenable: widget.ownerUidListenable,
        actionsEnabledListenable: widget.actionsEnabledListenable,
        onDeleteEntry: widget.onDeleteEntry,
        initialCache: _cache,
        onCacheUpdated: (cache) {
          if (mounted) {
            _acceptCache(cache);
          } else {
            update(cache);
          }
        },
        focusReplyId: focusId,
        focusReplyFallback: widget.focusReplyFallback,
        initialChainFocusId: chainFocusId,
        onOpenFullComposerReply: widget.onOpenReplyComposer,
        actionsEnabled: widget.actionsEnabled,
        maxLocatePages: _maxLocatePages,
      );
    } finally {
      _drawerOpen = false;
    }
  }

  Future<void> _reply(DetailEntry entry) async {
    final onReply = widget.onReply;
    if (onReply == null || !await onReply(entry) || !mounted) {
      return;
    }
    // Use the raw total: _displayCount already excludes deleted replies, which
    // would otherwise be forgotten (and then subtracted again) here.
    final rawTotal = math.max(
        math.max(_entry.replyCount ?? 0, _entry.replies.length),
        math.max(_cache.totalCount, widget.countOverride ?? 0));
    _acceptCache(_cache.withCount(rawTotal + 1));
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

  void _changeReplyOrder(DetailOrder order) {
    if (order == (_pendingOrder ?? _replyOrder)) return;
    _cancelLocate();
    widget.onDeferredTargetReady?.call(null);
    unawaited(_load(order: order));
  }

  VoidCallback? _authorTap(DetailEntry entry) => profileTap(context,
      uid: entry.uid,
      name: entry.author,
      avatar: entry.avatar,
      getJson: widget.getJson);

  bool _hasCommentMenuActions(
    BuildContext context,
    DetailEntry entry,
    VoidCallback? openAuthor,
  ) {
    final actions = PostActions.maybeOf(context);
    final filters = KeywordFilterScope.of(context);
    final hasText = entry.text.trim().isNotEmpty;
    final canMuteAuthor = entry.uid != null &&
        RegExp(r'^[1-9]\d*$').hasMatch(entry.uid!) &&
        entry.author.trim().isNotEmpty;
    return entry.images.isNotEmpty ||
        widget.onReply != null ||
        actions != null ||
        hasText ||
        openAuthor != null ||
        (filters != null && (canMuteAuthor || hasText));
  }

  bool _hasRepostMenuActions(BuildContext context, VoidCallback? openAuthor) {
    final entry = _entry;
    final post = entry.post;
    final hasValidPost = post != null && ShareContent.validId(post.id);
    final hasText = entry.text.trim().isNotEmpty;
    final filters = KeywordFilterScope.of(context);
    final canMuteAuthor = entry.uid != null &&
        RegExp(r'^[1-9]\d*$').hasMatch(entry.uid!) &&
        entry.author.trim().isNotEmpty;
    return widget.onOpenPost != null ||
        hasValidPost ||
        hasText ||
        openAuthor != null ||
        (filters != null && (post != null || canMuteAuthor || hasText));
  }

  Future<void> _toggleRepostLike(
    PostActionsApi actions,
    String postId,
    bool value,
  ) async {
    if (_repostLikeBusy) return;
    final entryId = widget.entry.id;
    final generation = actions.generation?.call();
    final previous = _repostLiked;
    setState(() {
      _repostLikeBusy = true;
      _repostLiked = value;
    });
    try {
      await actions.setLiked(postId, value);
      if (mounted &&
          widget.entry.id == entryId &&
          actions.generation?.call() == generation) {
        setState(() => _repostLiked = value);
      }
    } catch (error) {
      if (mounted) {
        if (widget.entry.id == entryId &&
            actions.generation?.call() == generation) {
          setState(() => _repostLiked = previous);
        }
        showAppToast(
          context,
          ui(
            context,
            error is FeedException
                ? error.displayMessage
                : Copy.actionFailedCheckTheResultBeforeTrying,
          ),
          tone: AppToastTone.error,
        );
      }
    } finally {
      if (mounted) setState(() => _repostLikeBusy = false);
    }
  }

  Future<void> _openRepostMenu() async {
    if (_repostMenuOpen || _repostLikeBusy) return;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final actions = PostActions.maybeOf(context);
    final filters = KeywordFilterScope.of(context);
    final entry = _entry;
    final post = entry.post;
    final hasValidPost = post != null && ShareContent.validId(post.id);
    final hasText = entry.text.trim().isNotEmpty;
    final openAuthor = _authorTap(entry);
    final liked = _repostLiked ?? post?.liked ?? entry.liked ?? false;
    final canMuteAuthor = entry.uid != null &&
        RegExp(r'^[1-9]\d*$').hasMatch(entry.uid!) &&
        entry.author.trim().isNotEmpty;
    final primaryActions = <AppSheetAction<_RepostChoice>>[
      if (widget.onOpenPost != null)
        AppSheetAction(
          value: _RepostChoice.viewPost,
          icon: Icons.article_outlined,
          label: strings.viewPostDetail,
        ),
      if (widget.onRepostEntry != null && hasValidPost)
        AppSheetAction(
          value: _RepostChoice.repost,
          enabled: widget.actionsEnabled,
          icon: Icons.repeat_rounded,
          label: ui(context, Copy.repost),
        ),
      if (widget.onCommentEntry != null && hasValidPost)
        AppSheetAction(
          value: _RepostChoice.comment,
          enabled: widget.actionsEnabled,
          icon: Icons.chat_bubble_outline_rounded,
          label: ui(context, Copy.comment),
        ),
      if (actions != null && hasValidPost)
        AppSheetAction(
          value: _RepostChoice.like,
          enabled: widget.actionsEnabled && !_repostLikeBusy,
          hapticOnSelect: false,
          icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          label: ui(context, liked ? Copy.unlike : Copy.like),
        ),
      if (hasText) ...[
        AppSheetAction(
          value: _RepostChoice.copyFullText,
          icon: Icons.content_copy_outlined,
          label: strings.copyFullText,
        ),
        AppSheetAction(
          value: _RepostChoice.translate,
          icon: Icons.translate,
          label: strings.translateText,
        ),
      ],
      if (hasValidPost)
        AppSheetAction(
          value: _RepostChoice.share,
          icon: Icons.ios_share_outlined,
          label: strings.share,
        ),
      if (openAuthor != null)
        AppSheetAction(
          value: _RepostChoice.viewProfile,
          icon: Icons.person_outline_rounded,
          label: strings.viewAuthorProfile,
        ),
    ];
    final blockAction =
        filters != null && (post != null || canMuteAuthor || hasText)
            ? AppSheetAction(
                value: _RepostChoice.block,
                icon: Icons.block_outlined,
                label: strings.feedBlock,
              )
            : null;
    if (primaryActions.isEmpty && blockAction == null) return;

    final id = entry.id;
    final generation = actions?.generation?.call();
    _repostMenuOpen = true;
    final _RepostChoice? choice;
    try {
      choice = await showAppActionSheet<_RepostChoice>(
        context,
        title: strings.repostOptions,
        subtitle: entry.author.trim().isNotEmpty ? entry.author : null,
        actions: primaryActions.isEmpty ? [blockAction!] : primaryActions,
        footerAction: primaryActions.isEmpty ? null : blockAction,
      );
    } finally {
      _repostMenuOpen = false;
    }
    if (!mounted ||
        choice == null ||
        widget.entry.id != id ||
        actions?.generation?.call() != generation) return;
    switch (choice) {
      case _RepostChoice.viewPost:
        widget.onOpenPost?.call();
      case _RepostChoice.repost:
        if (widget.actionsEnabled && hasValidPost) {
          await widget.onRepostEntry?.call(post);
        }
      case _RepostChoice.comment:
        if (widget.actionsEnabled && hasValidPost) {
          await widget.onCommentEntry?.call(post);
        }
      case _RepostChoice.like:
        if (widget.actionsEnabled && actions != null && hasValidPost) {
          unawaited(AppHaptics.light(context));
          await _toggleRepostLike(actions, post.id, !liked);
        }
      case _RepostChoice.copyFullText:
        try {
          await Clipboard.setData(ClipboardData(text: entry.text));
          if (mounted &&
              widget.entry.id == id &&
              actions?.generation?.call() == generation) {
            showAppToast(context, strings.shareCopied,
                tone: AppToastTone.success);
          }
        } catch (_) {
          if (mounted) {
            showAppToast(
              context,
              ui(context, Copy.actionFailedCheckTheResultBeforeTrying),
              tone: AppToastTone.error,
            );
          }
        }
      case _RepostChoice.translate:
        await showTextTranslation(context, entry.text);
      case _RepostChoice.share:
        if (hasValidPost) {
          await showShareMenu(context, ShareContent.post(post),
              getJson: widget.getJson);
        }
      case _RepostChoice.viewProfile:
        openAuthor?.call();
      case _RepostChoice.block:
        if (filters != null) {
          if (post != null) {
            await showPostBlockMenu(context, filters, post);
          } else {
            await showEntryBlockMenu(
              context,
              filters,
              uid: entry.uid,
              author: entry.author,
            );
          }
        }
    }
  }

  Future<bool> Function()? _deleteCallback(DetailEntry entry) {
    final delete = widget.onDeleteEntry;
    return delete == null ? null : () => delete(entry);
  }

  VoidCallback? _viewChainCallback(DetailEntry reply) {
    if (widget.loadReplies == null) return null;
    final pool = <DetailEntry>[
      ..._entry.replies,
      ..._replies.values,
      if (widget.focusReplyFallback case final fallback?) fallback,
    ];
    if (!hasStrongReplyChain(
      root: _entry,
      entry: reply,
      loadedReplies: pool,
      deletedIds: widget.deletedIds.value,
    )) {
      return null;
    }
    return () => unawaited(_openDrawer(chainFocusId: reply.id));
  }

  Widget _replyRow(DetailEntry reply) {
    Widget row = ThreadCommentRow(
      entry: reply,
      postAuthorUid: widget.postAuthorUid,
      inline: true,
      getJson: widget.getJson,
      enabled: widget.actionsEnabled,
      menuKey: _replyMenuKeys.putIfAbsent(
          reply.id, GlobalKey<CommentLikeMenuState>.new),
      likedOverride: widget.likedOverrides.value[reply.id],
      onLikeChanged: (liked) => widget.onLikeChanged(reply.id, liked),
      canDelete: widget.canDeleteEntry(reply),
      onDelete: _deleteCallback(reply),
      onReply: widget.onReply == null ? null : () => _reply(reply),
      onViewChain: _viewChainCallback(reply),
    );
    if (reply.id == widget.focusReplyId) {
      row = AnimatedContainer(
          key: _focusKey,
          duration: appReduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 280),
          color: _highlight
              ? Theme.of(context).colorScheme.primary.withValues(alpha: .16)
              : Colors.transparent,
          child: row);
    }
    return KeyedSubtree(key: ValueKey(reply.id), child: row);
  }

  Widget _threadButton(Object label, VoidCallback? onPressed,
          {Widget? leading, Widget? trailing}) =>
      TextButton(
        style: TextButton.styleFrom(
          padding: const EdgeInsetsDirectional.only(end: 8),
          minimumSize: const Size(0, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onPressed,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (leading != null) ...[leading, const SizedBox(width: 8)],
          Flexible(
              child: UiText(label,
                  style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()]))),
          if (trailing != null) trailing,
        ]),
      );

  void _openThread() {
    if (_displayCount > _inlineSubCommentLimit) {
      unawaited(_openDrawer());
    } else {
      _expand();
    }
  }

  bool _previewMenuOpen = false;

  Future<void> _openPreviewMenu(DetailEntry reply) async {
    if (_previewMenuOpen) return;
    _previewMenuOpen = true;
    try {
      await showCommentActionMenu(context,
          entry: reply,
          enabled: widget.actionsEnabled,
          isEnabled: () => mounted && widget.actionsEnabled,
          likedOverride: widget.likedOverrides.value[reply.id],
          onLikeChanged: (value) => widget.onLikeChanged(reply.id, value),
          onReply: widget.onReply == null ? null : () => _reply(reply),
          onOpenAuthor: _authorTap(reply),
          canDelete: widget.canDeleteEntry(reply),
          onViewChain: _viewChainCallback(reply),
          onDelete: _deleteCallback(reply));
    } finally {
      _previewMenuOpen = false;
    }
  }

  Widget _previewRow(DetailEntry reply, {required bool openThread}) {
    final theme = Theme.of(context);
    final readingSettings = ReadingTextScope.of(context);
    final textScaler = readingSettings?.value.scaler;
    final baseStyle =
        (theme.textTheme.bodySmall ?? const TextStyle(fontSize: 12))
            .copyWith(height: 1.5);
    final fontSize = baseStyle.fontSize ?? 12;
    final previewStrut = StrutStyle(
      fontFamily: baseStyle.fontFamily,
      fontFamilyFallback: baseStyle.fontFamilyFallback,
      fontSize: fontSize,
      height: 1.5,
      forceStrutHeight: true,
      leadingDistribution: TextLeadingDistribution.even,
    );
    final hasText = reply.text.isNotEmpty;
    final isReplyAuthor = isSameWeiboUid(reply.uid, widget.postAuthorUid);
    final factor = readingSettings?.value.factor ?? 1.0;
    final authorMaxWidth = isReplyAuthor
        ? math.min(184.0, 140.0 * factor)
        : math.min(144.0, 104.0 * factor);
    final zh = Localizations.maybeLocaleOf(context)?.languageCode == 'zh';
    final colon = zh ? '：' : (hasText ? ': ' : ':');
    final authorStyle = baseStyle.copyWith(fontWeight: FontWeight.w600);
    final authorName = SafeEmojiText(
      isReplyAuthor ? reply.author : '${reply.author}$colon',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: authorStyle,
      strutStyle: previewStrut,
      textScaler: textScaler,
    );
    return FilteredContent(
      key: ValueKey(reply.id),
      identity: 'reply:${reply.id}',
      match: (filters) =>
          filters.matchAccount(reply.uid) ?? filters.matchText(reply.text),
      child: InkWell(
          onTap: openThread ? _openThread : () => _openPreviewMenu(reply),
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: hasText
                    ? CrossAxisAlignment.baseline
                    : CrossAxisAlignment.center,
                textBaseline: hasText ? TextBaseline.alphabetic : null,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: authorMaxWidth),
                    child: isReplyAuthor
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Flexible(child: authorName),
                              const SizedBox(width: 3),
                              const PostAuthorBadge(compact: true),
                              Text(colon,
                                  style: authorStyle,
                                  strutStyle: previewStrut,
                                  textScaler: textScaler),
                            ],
                          )
                        : authorName,
                  ),
                  if (hasText)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          EmojiText(
                            reply.text,
                            mentions: reply.mentionLinks,
                            superTopicLinks: reply.superTopicLinks,
                            observed: reply.emojiImages,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: baseStyle,
                            strutStyle: previewStrut,
                          ),
                          if (reply.images.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child:
                                  CommentInlineImageChip(images: reply.images),
                            ),
                        ],
                      ),
                    )
                  else if (reply.images.isNotEmpty)
                    Flexible(
                        child: CommentInlineImageChip(images: reply.images)),
                ],
              ))),
    );
  }

  Widget? _thread(BuildContext context) {
    if (widget.loadReplies == null) return null;
    final entry = _entry;
    final deleted = widget.deletedIds.value;
    final byTime = _replyOrder == DetailOrder.time;
    final preview =
        entry.replies.isEmpty ? widget.entry.replies : entry.replies;
    final filtered = preview.where((reply) => !deleted.contains(reply.id));
    final shown = (byTime ? sortRepliesByTime(filtered) : filtered)
        .take(_previewCount)
        .toList();
    final count = math.max(_displayCount, shown.length);
    if (count == 0 && shown.isEmpty && !_expanded && !_loaded) return null;
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    Widget drawerButton() =>
        _threadButton(strings.viewAllRepliesCount(count), _openDrawer,
            trailing: const Icon(Icons.chevron_right_rounded, size: 16));
    if (!_expanded) {
      if (shown.isEmpty && count == 0) return null;
      return Container(
        key: ValueKey('inline-replies-${entry.id}'),
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(appInputRadius)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final reply in shown)
            _previewRow(reply, openThread: count > shown.length),
          if (count > shown.length)
            count > _inlineSubCommentLimit
                ? drawerButton()
                : _threadButton(
                    CopyMessage(Copy.viewRepliesCount, [count]), _expand),
        ]),
      );
    }
    final visible =
        _replies.values.where((reply) => !deleted.contains(reply.id));
    final fallback = widget.focusReplyFallback;
    final showFallback = _fallback &&
        fallback != null &&
        !_replies.containsKey(fallback.id) &&
        !deleted.contains(fallback.id);
    return Container(
      key: ValueKey('inline-replies-${entry.id}'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsetsDirectional.only(start: 10),
      decoration: BoxDecoration(
          border: BorderDirectional(
              start: BorderSide(color: appCardDividerColor(theme), width: 2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (count > 2)
          Row(children: [
            Expanded(
                child: Text(strings.repliesCountHeader(count), style: muted)),
            ReplyOrderToggle(
                key: ValueKey('inline-reply-order-${entry.id}'),
                order: _pendingOrder ?? _replyOrder,
                onChanged: _changeReplyOrder),
          ]),
        if (_orderSwitching)
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: LinearProgressIndicator(minHeight: 2)),
        if (showFallback) ...[
          Text(strings.detailFromNotification, style: muted),
          _replyRow(fallback),
        ],
        for (final reply in byTime ? sortRepliesByTime(visible) : visible)
          _replyRow(reply),
        if (_loaded &&
            visible.isEmpty &&
            !showFallback &&
            !_hasMore &&
            !_loading)
          UiText(Copy.noRepliesAvailable, style: muted),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (_failed)
            _threadButton(
                Copy.retryLoadingReplies,
                () => _load(
                    order: _retryOrder,
                    more: _retryOrder == null && _loaded && _hasMore))
          else if (_loading && !_orderSwitching)
            const SizedBox.square(
                dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
          else if (_hasMore && !_loading)
            _threadButton(Copy.loadMoreReplies, () => _load(more: true)),
          if (count > _inlineSubCommentLimit) drawerButton(),
          _threadButton(Copy.hideReplies, _collapse),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = PostActions.maybeOf(context);
    if (_repostLikeGeneration != actions?.generation?.call()) {
      _repostLikeGeneration = actions?.generation?.call();
      _repostLiked = null;
    }
    final entry = _entry;
    final openAuthor = _authorTap(entry);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final hasRepostMenu =
        widget.repost && _hasRepostMenuActions(context, openAuthor);
    final onTap = widget.comment
        ? (_hasCommentMenuActions(context, entry, openAuthor)
            ? () => unawaited(_commentMenuKey.currentState?.openMenu())
            : null)
        : (hasRepostMenu ? () => unawaited(_openRepostMenu()) : null);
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
                    radius: 16,
                    child: const Icon(Icons.person_outline, size: 20),
                  ),
                ),
                const SizedBox(width: 10),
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
                                          isPostAuthor: widget.comment &&
                                              isSameWeiboUid(entry.uid,
                                                  widget.postAuthorUid),
                                          identity: entry.identity,
                                          style: theme.textTheme.titleSmall)),
                                  if (!widget.comment)
                                    EntryMetaLine(entry: entry, style: muted),
                                ])),
                            if (!widget.comment && hasRepostMenu)
                              IconButton(
                                key: ValueKey('repost-menu-${entry.id}'),
                                tooltip: strings.repostOptions,
                                icon: const Icon(Icons.more_horiz),
                                iconSize: 20,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 44, minHeight: 42),
                                style: const ButtonStyle(
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap),
                                onPressed: _repostLikeBusy
                                    ? null
                                    : () => unawaited(_openRepostMenu()),
                              ),
                          ]),
                      if (entry.text.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.only(top: widget.comment ? 3 : 4),
                          child: FilterableSelection(
                            enableTranslation: true,
                            child: GestureDetector(
                              onTap: onTap,
                              child: Builder(builder: (linkContext) {
                                final scope = entry.webLinks.isEmpty
                                    ? null
                                    : PostEmbedScope.of(linkContext);
                                return EmojiText(entry.text,
                                    mentions: entry.mentionLinks,
                                    superTopicLinks: entry.superTopicLinks,
                                    observed: entry.emojiImages,
                                    webLinks: entry.webLinks,
                                    onOpenWeb: scope == null
                                        ? null
                                        : (uri) =>
                                            scope.onOpenWeb(linkContext, uri),
                                    imageLinkAction: (label, uri) => label ==
                                                postImageLinkLabel &&
                                            isPostImageLink(uri)
                                        ? () => unawaited(openInlineImageLink(
                                            linkContext, uri))
                                        : null,
                                    style: theme.textTheme.bodyMedium
                                        ?.copyWith(height: 1.45));
                              }),
                            ),
                          ),
                        ),
                      if (entry.images.isNotEmpty)
                        CommentImages(
                            key: ValueKey(entry.id), images: entry.images),
                      if (widget.comment)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: EntryMetaLine(
                                  entry: entry,
                                  padding: EdgeInsets.zero,
                                  style: muted,
                                ),
                              ),
                              CommentLikeMenu(
                                key: _commentMenuKey,
                                entry: entry,
                                enabled: widget.actionsEnabled,
                                compact: true,
                                showMenuButton: false,
                                likedOverride:
                                    widget.likedOverrides.value[entry.id],
                                onLikeChanged: (liked) =>
                                    widget.onLikeChanged(entry.id, liked),
                                canDelete: widget.canDeleteEntry(entry),
                                onDelete: _deleteCallback(entry),
                                onReply: widget.onReply == null
                                    ? null
                                    : () => unawaited(_reply(entry)),
                                onOpenAuthor: openAuthor,
                              ),
                            ],
                          ),
                        ),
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
