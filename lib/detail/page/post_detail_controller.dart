import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../feed/media_saver.dart';
import '../../feed/post_snapshot.dart';
import '../../l10n/ui_text.dart';
import '../../reading/reading_history.dart';
import '../../reading/reading_store.dart';
import '../../ui/app_ui.dart';
import '../edit_history.dart';
import '../post_actions.dart';
import '../post_detail_api.dart';
import '../sub_comment_sheet.dart';

class DetailEntryState {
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

typedef DetailInputs = ({
  WeiboPost initial,
  PostDetailApi api,
  DetailTab? notificationTab,
  String? focusParentCommentId,
  MediaSaver Function({bool Function()? isActive})? mediaSaverFactory,
});

/// Owns the detail route's data, request lifetimes and scroll anchors.
class PostDetailController extends ChangeNotifier {
  PostDetailController(this.context, this.inputs);

  final BuildContext context;
  DetailInputs inputs;
  bool _disposed = false;
  bool get mounted => !_disposed && context.mounted;

  void update(VoidCallback change) {
    change();
    notifyListeners();
  }

  final refreshController = AppRefreshController();
  final scroll = ScrollController();
  final tabSwipeProgress = ValueNotifier<double?>(null);
  final lists = {for (final tab in DetailTab.values) tab: DetailEntryState()};
  late DetailTab selected = inputs.focusParentCommentId != null
      ? DetailTab.comments
      : inputs.notificationTab ?? DetailTab.comments;
  final notificationKey = GlobalKey();
  final tabsKey = GlobalKey();
  final commentLikes = ValueNotifier<Map<String, bool>>({});
  final deletedCommentIds = ValueNotifier<Set<String>>({});
  final replyCountOverrides = <String, int>{};
  final threadCaches = <String, SubCommentCacheSnapshot>{};
  bool notificationDrawerOpened = false;
  int threadEpoch = 0;
  // Bumped on every user-driven scroll so an inline seek can stand down.
  final userScrolls = ValueNotifier<int>(0);
  Timer? _notificationHighlight;
  bool highlightNotification = true;
  bool revealingNotification = false;
  double? sortAnchorSpacer;
  DetailTab? deferredTargetTab;
  VoidCallback? deferredTargetJump;
  PostDetail? detail;
  bool loading = false;
  bool _mutatingValue = false;
  bool get mutating => _mutatingValue;
  set mutating(bool value) {
    _mutatingValue = value;
    actionsEnabledListenable.value = !value;
  }

  bool menuActionInProgress = false;
  bool? likedOverride;
  DateTime? likedAt;
  int likeWriteVersion = 0;
  bool? _favoriteOverride;
  int _favoriteWriteVersion = 0;
  bool get favorited =>
      _favoriteOverride ??
      post.favorited ??
      detail?.favorited ??
      inputs.initial.favorited ??
      false;
  bool? get liked =>
      likedOverride ?? detail?.liked ?? post.liked ?? inputs.initial.liked;
  Object? error;
  String? errorDiagnosticTag;
  WeiboPost get post {
    final post = detail?.post ?? inputs.initial;
    final audience = localStore?.audiences.value[post.id];
    var value = audience != null &&
            audience.observedAt > (post.visibilityObservedAt ?? 0)
        ? applyPostAudience(post, audience)
        : post;
    final pin = localStore?.pins.value[value.id];
    if (pin != null && pin.observedAt > (value.pinnedObservedAt ?? 0)) {
      value = applyPostPin(value, pin);
    }
    final favorite = localStore?.favorites.value[value.id];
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
  final ownerUidListenable = ValueNotifier<String?>(null);
  final actionsEnabledListenable = ValueNotifier<bool>(true);
  String? _ownerUidValue;
  String? get ownerUid => _ownerUidValue;
  set ownerUid(String? value) {
    _ownerUidValue = value;
    ownerUidListenable.value = value;
  }

  bool _ownerChecked = false;
  bool openingPostMenu = false;
  String? localOwner;
  ReadingStore? localStore;

  void _pinChanged() {
    if (mounted) update(() {});
  }

  void _favoritesChanged() {
    if (!mounted) return;
    final favorite = localStore?.favorites.value[inputs.initial.id];
    update(() {
      if (favorite != null && favorite.favorited != _favoriteOverride) {
        _favoriteOverride = null;
      }
    });
  }

  void recordFavorite(bool favorited) {
    update(() {
      _favoriteOverride = favorited;
      _favoriteWriteVersion++;
    });
    if (localStore?.owner.value case final uid?) {
      localStore!.recordFavorite(uid, inputs.initial.id, favorited);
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
        update(() => ownerUid = uid);
      }
    } catch (_) {
      // Read-only and unknown-identity views never offer ownership actions.
    }
  }

  void bindDependencies() {
    final local = ReadingScope.of(context);
    if (!identical(localStore, local)) {
      localStore?.pins.removeListener(_pinChanged);
      localStore?.favorites.removeListener(_favoritesChanged);
      localStore = local;
      local?.pins.addListener(_pinChanged);
      local?.favorites.addListener(_favoritesChanged);
    }
    if (local?.owner.value case final uid?) localOwner = uid;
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
        if (inputs.initial.authorUid?.trim() != uid) {
          unawaited(store!.record(uid, inputs.initial));
        }
      }
    }
  }

  void start() {
    EditHistoryStore.instance.addListener(_pinChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.isCurrentOf(context) != false) {
        unawaited(AppHaptics.tap(context));
      }
    });
    final post = Future<void>.microtask(
        () => loadPost(reuseFresh: true, useCache: true));
    final entries = loadEntries(selected, useCache: true);
    if (inputs.notificationTab case final target?) {
      unawaited(_revealNotification(target, post, entries));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    EditHistoryStore.instance.removeListener(_pinChanged);
    localStore?.pins.removeListener(_pinChanged);
    localStore?.favorites.removeListener(_favoritesChanged);
    _notificationHighlight?.cancel();
    ownerUidListenable.dispose();
    actionsEnabledListenable.dispose();
    commentLikes.dispose();
    deletedCommentIds.dispose();
    userScrolls.dispose();
    scroll.dispose();
    tabSwipeProgress.dispose();
    super.dispose();
  }

  Future<void> _jumpToNotificationKey() async {
    final targetContext = notificationKey.currentContext;
    if (!mounted || targetContext == null) return;
    update(() {
      deferredTargetJump = null;
      deferredTargetTab = null;
      highlightNotification = true;
    });
    revealingNotification = true;
    try {
      await Scrollable.ensureVisible(targetContext,
          alignment: .12,
          duration: appReduceMotion(targetContext)
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic);
    } finally {
      revealingNotification = false;
    }
    if (!mounted) return;
    _notificationHighlight?.cancel();
    _notificationHighlight = Timer(const Duration(seconds: 2), () {
      if (mounted) update(() => highlightNotification = false);
    });
  }

  Future<void> _revealNotification(
      DetailTab targetTab, Future<void> post, Future<void> entries) async {
    final initialScrolls = userScrolls.value;
    await Future.wait([post, entries]);
    if (!mounted || selected != targetTab) return;
    if (userScrolls.value != initialScrolls) {
      update(() {
        highlightNotification = false;
        deferredTargetTab = targetTab;
        deferredTargetJump = () => unawaited(_jumpToNotificationKey());
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          notificationKey.currentContext == null ||
          selected != targetTab) {
        return;
      }
      if (userScrolls.value != initialScrolls) {
        update(() {
          highlightNotification = false;
          deferredTargetTab = targetTab;
          deferredTargetJump = () => unawaited(_jumpToNotificationKey());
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

  Future<void> loadPost(
      {bool reuseFresh = false, bool useCache = false}) async {
    if (loading) return;
    final scope = _cacheScope;
    final cacheToken = PostDetailCache.shared.epoch(inputs.initial.id);
    if (useCache && scope != null) {
      final cached = PostDetailCache.shared.detail(scope, inputs.initial.id);
      if (cached != null) {
        update(() => detail = cached);
        return;
      }
    }
    update(() {
      loading = true;
      error = null;
      errorDiagnosticTag = null;
    });
    final store = localStore;
    final requestOwner = store?.owner.value;
    final storeGeneration = store?.generation;
    final postId = inputs.initial.id;
    final requestedLikeVersion = likeWriteVersion;
    final favoriteWriteVersion = _favoriteWriteVersion;
    final fetchStartedAt = DateTime.now().microsecondsSinceEpoch;
    try {
      final detail = await inputs.api
          .fetchPost(postId, initial: post, reuseFresh: reuseFresh);
      if (!mounted ||
          inputs.initial.id != postId ||
          !identical(localStore, store) ||
          store?.owner.value != requestOwner ||
          store?.generation != storeGeneration) return;
      if (store?.owner.value case final uid?) {
        if (!identical(detail.post, inputs.initial) &&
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
      update(() {
        this.detail = detail;
        if (!mutating) {
          // An in-flight detail read may predate a successful like action.
          if (detail.liked != null &&
              likeWriteVersion == requestedLikeVersion) {
            likedOverride = null;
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
        update(() {
          this.error = classified.displayMessage;
          errorDiagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      if (mounted) update(() => loading = false);
    }
  }

  Future<void> loadEntries(DetailTab tab,
      {bool refresh = false, bool useCache = false}) async {
    final state = lists[tab]!;
    if (!refresh && (state.loading || !state.hasMore)) return;
    // A refresh supersedes older pages, including a request started before a write.
    final version = ++state.requestVersion;
    update(() {
      state.loading = true;
      state.error = null;
      state.diagnosticTag = null;
      state.retryRefresh = refresh;
    });
    final page = refresh ? 1 : state.page;
    final scope = _cacheScope;
    final cacheToken = PostDetailCache.shared.epoch(inputs.initial.id);
    final cacheable = scope != null &&
        tab == DetailTab.comments &&
        state.order == DetailOrder.hot &&
        page == 1;
    try {
      final cached = useCache && cacheable
          ? PostDetailCache.shared.comments(scope, inputs.initial.id)
          : null;
      final result = cached ??
          await inputs.api.fetchEntries(inputs.initial.id, tab,
              page: page,
              order: tab == DetailTab.comments ? state.order : null,
              cursor: refresh ? null : state.cursor,
              authorUid: post.authorUid);
      if (cached == null && cacheable && mounted) {
        PostDetailCache.shared
            .putComments(scope, inputs.initial.id, result, cacheToken);
      }
      if (!mounted || version != state.requestVersion) return;
      update(() {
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
        update(() {
          state.error = classified.displayMessage;
          state.diagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      if (mounted && version == state.requestVersion)
        update(() => state.loading = false);
    }
  }

  int _loadedCommentCount(DetailEntryState state) {
    var count = 0;
    for (final entry in state.entries) {
      count += 1 + (entry.replyCount ?? entry.replies.length);
    }
    return count;
  }

  bool hasPossibleFoldedComments(DetailEntryState state) {
    if (selected != DetailTab.comments ||
        !state.attempted ||
        state.loading ||
        state.hasMore ||
        state.error != null) {
      return false;
    }
    final expectedTotal = math.max(post.comments, state.totalNumber ?? 0);
    if (expectedTotal <= 0) return false;
    return state.entries.isEmpty || _loadedCommentCount(state) < expectedTotal;
  }

  String? meaningfulTrendsText(String? text) {
    final trimmed = text?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == '已加载全部评论') return null;
    return trimmed;
  }

  Future<void> loadFoldedComments() async {
    final state = lists[DetailTab.comments]!;
    if (state.loading ||
        state.foldedLoading ||
        state.foldedChecked ||
        mutating) {
      return;
    }
    final version = state.requestVersion;
    update(() {
      state.foldedLoading = true;
      state.foldedError = null;
      state.foldedDiagnosticTag = null;
    });
    try {
      final result = await inputs.api.fetchFoldedComments(
        inputs.initial.id,
        authorUid: post.authorUid,
        order: state.order,
        existingIds: state.entries.map((e) => e.id).toSet(),
        desktopTried: state.desktopTried,
        lastDesktopMaxIdType: state.lastDesktopMaxIdType,
        lastMobileMaxIdType: state.lastMobileMaxIdType,
      );
      if (!mounted || version != state.requestVersion) return;
      update(() {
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
        update(() {
          state.foldedError = classified.displayMessage;
          state.foldedDiagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      if (mounted && version == state.requestVersion) {
        update(() => state.foldedLoading = false);
      }
    }
  }

  Future<void> refresh() async {
    if (mutating) return;
    deferredTargetJump = null;
    deferredTargetTab = null;
    commentLikes.value = const {};
    replyCountOverrides.clear();
    threadCaches.clear();
    threadEpoch++;
    await Future.wait([loadPost(), loadEntries(selected, refresh: true)]);
  }

  Future<void> afterAction(DetailTab tab) async {
    await Future.wait([loadPost(), loadEntries(tab, refresh: true)]);
  }

  void actionError(Object error) {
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

  void startMenuMutation({bool showProgress = true}) => update(() {
        mutating = true;
        menuActionInProgress = showProgress;
      });

  void finishMenuMutation() {
    if (!mounted) return;
    update(() {
      mutating = false;
      menuActionInProgress = false;
    });
  }

  bool Function() captureActionSession(PostActionsApi? actions) {
    final id = post.id, owner = ownerUid, store = localStore;
    final localUid = store?.owner.value, cacheGeneration = store?.generation;
    final mobile = actions?.generation?.call();
    final desktop = actions?.desktopGeneration?.call();
    return () =>
        mounted &&
        post.id == id &&
        ownerUid == owner &&
        identical(localStore, store) &&
        localUid == store?.owner.value &&
        cacheGeneration == store?.generation &&
        mobile == actions?.generation?.call() &&
        desktop == actions?.desktopGeneration?.call();
  }

  double? _tabsTopOffset() {
    final renderObject = tabsKey.currentContext?.findRenderObject();
    final viewport = RenderAbstractViewport.maybeOf(renderObject);
    if (renderObject == null || viewport == null) return null;
    return math.max(0.0, viewport.getOffsetToReveal(renderObject, 0.0).offset);
  }

  void changeOrder(DetailOrder order) {
    final tab = selected;
    final state = lists[tab]!;
    if (state.order == order || mutating) return;
    double? targetOffset;
    double? anchorSpacer;
    if (scroll.hasClients) {
      final currentOffset = scroll.offset;
      final tabsTop = _tabsTopOffset();
      targetOffset =
          tabsTop != null ? math.min(currentOffset, tabsTop) : currentOffset;
      if (targetOffset > 0) {
        final viewportHeight = scroll.position.viewportDimension;
        final anchorBase = tabsTop ?? targetOffset;
        final neededSpacer = targetOffset + viewportHeight - anchorBase - 120;
        if (neededSpacer > 0) anchorSpacer = neededSpacer;
      }
    }
    update(() {
      state.order = order;
      state.entries.clear();
      state.resetFoldedState();
      state.cursor = null;
      state.page = 1;
      state.hasMore = true;
      state.offset = targetOffset ?? 0;
      sortAnchorSpacer = anchorSpacer;
    });
    if (targetOffset != null && scroll.hasClients) {
      final clamped = targetOffset.clamp(0.0, scroll.position.maxScrollExtent);
      if ((scroll.offset - clamped).abs() > 0.5) {
        scroll.jumpTo(clamped);
      }
    }
    unawaited(loadEntries(tab, refresh: true).whenComplete(() {
      if (!mounted) return;
      if (sortAnchorSpacer != null) {
        update(() => sortAnchorSpacer = null);
      }
      if (targetOffset != null &&
          selected == tab &&
          scroll.hasClients &&
          targetOffset > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || selected != tab || !scroll.hasClients) return;
          final maxExtent = scroll.position.maxScrollExtent;
          if (scroll.offset > maxExtent) {
            scroll.jumpTo(maxExtent);
          }
        });
      }
    }));
  }

  void select(DetailTab tab, {bool haptic = true}) {
    if (tab == selected) return;
    if (haptic) unawaited(AppHaptics.selection(context));
    if (scroll.hasClients) lists[selected]!.offset = scroll.offset;
    update(() => selected = tab);
    final state = lists[tab]!;
    if (!state.attempted && state.error == null) loadEntries(tab);
    final targetTab = tab;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && selected == targetTab && scroll.hasClients) {
        scroll.jumpTo(math.min(state.offset, scroll.position.maxScrollExtent));
      }
    });
  }
}
