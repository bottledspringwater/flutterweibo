import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../ui/app_ui.dart';
import '../detail_order_settings.dart';
import '../post_detail_api.dart';
import '../sub_comment_sheet.dart';

import 'detail_interaction_row.dart';

abstract class DetailThreadState extends State<DetailInteractionRow> {
  static const inlineSubCommentLimit = 5;
  static const _maxLocatePages = 5;

  late SubCommentCacheSnapshot _cache;
  final focusKey = GlobalKey();
  final _knownReplyIds = <String>{};
  bool expanded = false, loading = false, failed = false;
  bool highlight = false,
      _locating = false,
      _locateCancelled = false,
      fallback = false;
  bool _autoOpenedDrawer = false, _drawerOpen = false;
  DetailOrder? pendingOrder, retryOrder;
  bool get orderSwitching => pendingOrder != null;
  bool get loaded => _cache.loaded;
  bool get hasMore => _cache.hasMore;
  DetailOrder get replyOrder => _cache.order;
  Map<String, DetailEntry> get replies => _cache.replies;
  DetailEntry? get _root => _cache.rootEntry;
  Timer? _highlightTimer;
  int _requestVersion = 0;

  DetailEntry get entry => _root ?? widget.entry;
  bool get showHeader => _root != null || !widget.placeholder;

  @override
  void initState() {
    super.initState();
    _cache = widget.initialCache ?? SubCommentCacheSnapshot.empty(widget.entry);
    _rememberReplies();
    if (widget.focusReplyId != null && widget.loadReplies != null) {
      expanded = true;
      _locating = true;
      widget.userScrolls?.addListener(_cancelLocate);
      unawaited(_locate(widget.focusReplyId!));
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
    _knownReplyIds.addAll(entry.replies.map((e) => e.id));
    _knownReplyIds.addAll(replies.keys);
    if (widget.focusReplyFallback case final entry?)
      _knownReplyIds.add(entry.id);
  }

  int get _deletedReplyCount =>
      _knownReplyIds.where(widget.deletedIds.value.contains).length;
  int get displayCount => math.max(
      0,
      math.max(math.max(this.entry.replyCount ?? 0, this.entry.replies.length),
              math.max(_cache.totalCount, widget.countOverride ?? 0)) -
          _deletedReplyCount);

  void _offerDeferredJump(String id) {
    widget.onDeferredTargetReady?.call(() {
      if (!mounted || widget.deletedIds.value.contains(id)) return;
      if (displayCount > inlineSubCommentLimit || hasMore) {
        if (_autoOpenedDrawer || ModalRoute.of(context)?.isCurrent == false) {
          return;
        }
        _autoOpenedDrawer = true;
        widget.onAutoOpen();
        unawaited(openDrawer(focusId: id));
      } else {
        setState(() {
          expanded = true;
          fallback = !replies.containsKey(id);
        });
        unawaited(_reveal(force: true));
      }
    });
  }

  Future<void> _locate(String id) async {
    try {
      if (!loaded) await load();
      if (!mounted || !_locating || failed) return;
      final needsDrawer = displayCount > inlineSubCommentLimit || hasMore;
      final hasInlineTarget = !widget.deletedIds.value.contains(id) &&
          (replies.containsKey(id) || widget.focusReplyFallback?.id == id);
      if (_locateCancelled) {
        if (!widget.deletedIds.value.contains(id) &&
            (needsDrawer || hasInlineTarget)) {
          setState(() {
            if (needsDrawer) {
              expanded = false;
            } else {
              expanded = true;
              fallback = !replies.containsKey(id);
            }
          });
          _offerDeferredJump(id);
        }
        return;
      }
      if (needsDrawer) {
        setState(() => expanded = false);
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
          unawaited(openDrawer(focusId: id));
        });
      } else if (hasInlineTarget) {
        fallback = !replies.containsKey(id);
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
    setState(() => highlight = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || (!force && (!_locating || _locateCancelled))) return;
    final target = focusKey.currentContext;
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
      if (mounted) setState(() => highlight = false);
    });
  }

  Future<void> load(
      {bool more = false, bool merge = false, DetailOrder? order}) async {
    final loader = widget.loadReplies;
    if (loader == null ||
        (loading && !merge && order == null) ||
        (more && !hasMore)) return;
    final requested = order ?? replyOrder;
    final version = ++_requestVersion;
    setState(() {
      loading = true;
      failed = false;
      retryOrder = null;
      pendingOrder = requested == replyOrder ? null : requested;
    });
    try {
      final result = await loader(more ? _cache.cursor : null, requested);
      if (!mounted || version != _requestVersion) return;
      _acceptCache(_cache.withPage(widget.entry, result,
          requestedOrder: requested, more: more, merge: merge));
    } catch (_) {
      if (mounted && version == _requestVersion) {
        setState(() {
          failed = true;
          retryOrder = pendingOrder;
        });
      }
    } finally {
      if (mounted && version == _requestVersion) {
        setState(() {
          loading = false;
          pendingOrder = null;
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

  Future<void> openDrawer({String? focusId, String? chainFocusId}) async {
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

  Future<void> reply(DetailEntry entry) async {
    final onReply = widget.onReply;
    if (onReply == null || !await onReply(entry) || !mounted) {
      return;
    }
    // Use the raw total: displayCount already excludes deleted replies, which
    // would otherwise be forgotten (and then subtracted again) here.
    final rawTotal = math.max(
        math.max(this.entry.replyCount ?? 0, this.entry.replies.length),
        math.max(_cache.totalCount, widget.countOverride ?? 0));
    _acceptCache(_cache.withCount(rawTotal + 1));
    // Show the new reply inline without dropping the pages already loaded.
    if (expanded || loaded) await load(merge: loaded);
  }

  void expand() {
    unawaited(AppHaptics.tap(context));
    setState(() => expanded = true);
    if (!loaded) load();
  }

  void collapse() {
    unawaited(AppHaptics.tap(context));
    setState(() => expanded = false);
  }

  void changeReplyOrder(DetailOrder order) {
    if (order == (pendingOrder ?? replyOrder)) return;
    _cancelLocate();
    widget.onDeferredTargetReady?.call(null);
    unawaited(
        DetailOrderSettings.setReplyOrder(order).catchError((Object _) {}));
    unawaited(load(order: order));
  }
}
