import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/detail_order_settings.dart';
import 'package:flutterweibo/detail/edit_history.dart';
import 'package:flutterweibo/detail/page/detail_controller_paging.dart';
import 'package:flutterweibo/detail/page/detail_controller_post_loader.dart';
import 'package:flutterweibo/detail/page/detail_controller_state.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/profile/page/profile_pinned_sliver.dart'
    show RenderPinnedBelowStatusBarSliver;
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/ui/app_ui.dart';

export 'detail_controller_state.dart' show DetailEntryState, DetailInputs;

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
  final showTopBarDivider = ValueNotifier<bool>(false);
  bool _topBarFrameScheduled = false;
  final showTopBarAuthor = ValueNotifier<bool>(false);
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
  WeiboPost get post => resolveDetailPostWithOverlays(
        detail?.post ?? inputs.initial,
        localStore,
        _favoriteOverride,
      );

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
        unawaited(loadDetailOwnerUid(
          actions,
          isMounted: () => mounted,
          onResolved: (uid) => update(() => ownerUid = uid),
        ));
      }
    }
    if (!_historyRecorded) {
      if (local?.owner.value case final uid?) {
        _historyRecorded = true;
        if (inputs.initial.authorUid?.trim() != uid) {
          unawaited(local!.record(uid, inputs.initial));
        }
      }
    }
  }

  void _applyTopBarChrome() {
    final hasClients = scroll.hasClients;
    final offset = hasClients ? scroll.offset : 0.0;
    final shouldShowAuthor = hasClients && offset >= 64.0;
    if (showTopBarAuthor.value != shouldShowAuthor) {
      showTopBarAuthor.value = shouldShowAuthor;
    }
    final pinned = tabsKey.currentContext
            ?.findAncestorRenderObjectOfType<RenderPinnedBelowStatusBarSliver>()
            ?.isPinned ??
        false;
    final shouldShowDivider = hasClients && offset > 4.0 && !pinned;
    if (showTopBarDivider.value != shouldShowDivider) {
      showTopBarDivider.value = shouldShowDivider;
    }
  }

  void _syncTopBarAuthor() {
    _applyTopBarChrome();
    if (_topBarFrameScheduled) return;
    _topBarFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _topBarFrameScheduled = false;
      if (!_disposed && mounted) _applyTopBarChrome();
    });
  }

  void start() {
    scroll.addListener(_syncTopBarAuthor);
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
      unawaited(revealDetailNotification(
        targetTab: target,
        post: post,
        entries: entries,
        userScrolls: userScrolls,
        getSelected: () => selected,
        notificationKey: notificationKey,
        isMounted: () => mounted,
        update: update,
        deferTarget: (tab, jump) {
          highlightNotification = false;
          deferredTargetTab = tab;
          deferredTargetJump = jump;
        },
        onJump: () => unawaited(jumpToDetailNotificationKey(
          notificationKey: notificationKey,
          isMounted: () => mounted,
          update: update,
          clearDeferredTarget: () {
            deferredTargetJump = null;
            deferredTargetTab = null;
          },
          setHighlight: (v) => highlightNotification = v,
          setRevealing: (v) => revealingNotification = v,
          getHighlightTimer: () => _notificationHighlight,
          setHighlightTimer: (timer) => _notificationHighlight = timer,
        )),
      ));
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
    scroll.removeListener(_syncTopBarAuthor);
    scroll.dispose();
    showTopBarAuthor.dispose();
    showTopBarDivider.dispose();
    tabSwipeProgress.dispose();
    super.dispose();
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

  Future<void> loadPost({
    bool reuseFresh = false,
    bool useCache = false,
  }) async {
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
          store?.generation != storeGeneration) {
        return;
      }
      syncFetchedDetailPostToStore(
        store: store,
        detail: detail,
        initialPost: inputs.initial,
        favoriteVersionMatches: _favoriteWriteVersion == favoriteWriteVersion,
        fetchStartedAt: fetchStartedAt,
        historyRecorded: _historyRecorded,
        markHistoryRecorded: () => _historyRecorded = true,
      );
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
        final classified =
            classifyDetailError(error, Copy.unableToLoadThisPostTryAgain);
        update(() {
          this.error = classified.displayMessage;
          errorDiagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      if (mounted) update(() => loading = false);
    }
  }

  Future<void> loadEntries(
    DetailTab tab, {
    bool refresh = false,
    bool useCache = false,
  }) =>
      runLoadDetailEntries(
        state: lists[tab]!,
        tab: tab,
        postId: inputs.initial.id,
        authorUid: post.authorUid,
        cacheScope: _cacheScope,
        api: inputs.api,
        refresh: refresh,
        useCache: useCache,
        isMounted: () => mounted,
        update: update,
      );

  bool hasPossibleFoldedComments(DetailEntryState state) =>
      hasUnloadedFoldedComments(
        state,
        selected: selected,
        postComments: post.comments,
      );

  String? meaningfulTrendsText(String? text) => normalizeDetailTrendsText(text);

  Future<void> loadFoldedComments() => runLoadDetailFoldedComments(
        state: lists[DetailTab.comments]!,
        postId: inputs.initial.id,
        authorUid: post.authorUid,
        api: inputs.api,
        mutating: mutating,
        isMounted: () => mounted,
        update: update,
      );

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
    if (mounted) {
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

  void changeOrder(DetailOrder order) {
    final tab = selected;
    final state = lists[tab]!;
    if (state.order == order || mutating) return;
    if (tab == DetailTab.comments) {
      unawaited(
          DetailOrderSettings.setCommentOrder(order).catchError((Object _) {}));
    }
    final anchor = computeSortOrderScrollAnchor(scroll, tabsKey);
    final targetOffset = anchor.targetOffset;
    update(() {
      state.order = order;
      state.entries.clear();
      state.resetFoldedState();
      state.cursor = null;
      state.page = 1;
      state.hasMore = true;
      state.offset = targetOffset ?? 0;
      sortAnchorSpacer = anchor.anchorSpacer;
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
