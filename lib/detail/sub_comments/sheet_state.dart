import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../emoji/safe_emoji_text.dart';
import '../../feed/feed_data.dart';
import '../../feed/post_embed_cards.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../comment_like_menu.dart';
import '../post_actions.dart';
import '../post_detail_api.dart';
import '../sub_comment_sheet.dart' show SubCommentSheet;
import 'reply_cache.dart';

abstract class SubCommentStateBase extends State<SubCommentSheet> {
  late SubCommentCacheSnapshot cache;
  final menuKeys = <String, GlobalKey<CommentLikeMenuState>>{};
  final focusKey = GlobalKey();
  final pageStorageBucket = PageStorageBucket();
  final allRepliesScroll = ScrollController();
  final inputController = EmojiSafeTextEditingController();
  final inputFocus = FocusNode();
  final _knownIds = <String>{};
  bool loading = false, silent = false, sending = false;
  bool locating = false, locateExhausted = false;
  bool highlight = false, useFallback = false;
  bool _closing = false;
  DetailOrder? pendingOrder, retryOrder;
  Object? loadError;
  Timer? _timer;
  DetailEntry? replyTarget;
  String? chainFocusId;
  int _request = 0;
  Listenable? _sessionChanges;
  int? _openedSessionGeneration;
  int? _openedActionsGeneration;
  DetailEntry get rootEntry => cache.rootEntry ?? widget.rootEntry;
  DetailEntry get effectiveReplyTarget => replyTarget ?? rootEntry;
  Set<String> get deletedIds => widget.deletedIds?.value ?? const <String>{};
  int _deletedCount = 0;
  int get replyCount => math.max(0, cache.totalCount - _deletedCount);
  bool get effectiveActionsEnabled =>
      widget.actionsEnabledListenable?.value ?? widget.actionsEnabled;
  bool get canReply =>
      effectiveActionsEnabled && PostActions.maybeOf(context) != null;

  @override
  void initState() {
    super.initState();
    final cached = widget.initialCache;
    cache = cached != null && cached.loaded
        ? cached
        : SubCommentCacheSnapshot.empty(widget.rootEntry);
    chainFocusId = widget.initialChainFocusId;
    _rememberIds();
    widget.likeOverrides?.addListener(_changed);
    widget.deletedIds?.addListener(_deletionsChanged);
    widget.ownerUidListenable?.addListener(_changed);
    widget.actionsEnabledListenable?.addListener(_changed);
    if (widget.focusReplyId != null) {
      locating = true;
      unawaited(_locate(widget.focusReplyId!));
    } else if (!cache.loaded) {
      unawaited(load());
    } else if (DateTime.now().difference(cache.fetchedAt) >=
        const Duration(seconds: 30)) {
      unawaited(load(merge: true, silent: true));
    }
    if (deletedIds.contains(widget.rootEntry.id)) closeDeletedRoot();
  }

  void _rememberIds() {
    _knownIds.addAll(cache.replies.keys);
    _knownIds.addAll(widget.rootEntry.replies.map((e) => e.id));
    _knownIds.addAll(rootEntry.replies.map((e) => e.id));
    if (widget.focusReplyFallback case final entry?) _knownIds.add(entry.id);
    _updateDeletedCount();
  }

  void _updateDeletedCount() {
    final ids = deletedIds;
    _deletedCount = ids.isEmpty ? 0 : _knownIds.where(ids.contains).length;
  }

  void _deletionsChanged() {
    _updateDeletedCount();
    _changed();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final embed = PostEmbedScope.of(context);
    _openedSessionGeneration ??= embed?.sessionGeneration?.call();
    _openedActionsGeneration ??=
        PostActions.maybeOf(context)?.generation?.call();
    final nextChanges = embed?.sessionChanges;
    if (!identical(_sessionChanges, nextChanges)) {
      _sessionChanges?.removeListener(_handleSessionChanged);
      _sessionChanges = nextChanges;
      _sessionChanges?.addListener(_handleSessionChanged);
    }
    _handleSessionChanged();
  }

  void _handleSessionChanged() {
    if (!mounted || _closing) return;
    final embed = PostEmbedScope.of(context);
    if (_openedSessionGeneration != null &&
        embed?.sessionGeneration?.call() != _openedSessionGeneration) {
      closeDeletedRoot();
    }
  }

  @override
  void didUpdateWidget(SubCommentSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.likeOverrides != widget.likeOverrides) {
      oldWidget.likeOverrides?.removeListener(_changed);
      widget.likeOverrides?.addListener(_changed);
    }
    if (oldWidget.deletedIds != widget.deletedIds) {
      oldWidget.deletedIds?.removeListener(_deletionsChanged);
      widget.deletedIds?.addListener(_deletionsChanged);
      _deletionsChanged();
    }
    if (oldWidget.ownerUidListenable != widget.ownerUidListenable) {
      oldWidget.ownerUidListenable?.removeListener(_changed);
      widget.ownerUidListenable?.addListener(_changed);
    }
    if (oldWidget.actionsEnabledListenable != widget.actionsEnabledListenable) {
      oldWidget.actionsEnabledListenable?.removeListener(_changed);
      widget.actionsEnabledListenable?.addListener(_changed);
    }
  }

  void closeDeletedRoot() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      if (route.isCurrent) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).removeRoute(route);
      }
    });
  }

  void _changed() {
    if (deletedIds.contains(widget.rootEntry.id)) closeDeletedRoot();
    setState(() {
      if (deletedIds.contains(replyTarget?.id)) replyTarget = null;
      if (chainFocusId != null && deletedIds.contains(chainFocusId)) {
        chainFocusId = null;
      }
    });
  }

  @override
  void dispose() {
    _sessionChanges?.removeListener(_handleSessionChanged);
    widget.likeOverrides?.removeListener(_changed);
    widget.deletedIds?.removeListener(_deletionsChanged);
    widget.ownerUidListenable?.removeListener(_changed);
    widget.actionsEnabledListenable?.removeListener(_changed);
    allRepliesScroll.dispose();
    inputController.dispose();
    inputFocus.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> load(
      {bool more = false,
      bool merge = false,
      bool silent = false,
      DetailOrder? order}) async {
    if (_closing ||
        (loading && order == null && !merge) ||
        (more && !cache.hasMore)) return;
    final requested = order ?? cache.order;
    final version = ++_request;
    setState(() {
      loading = true;
      silent = silent;
      pendingOrder = requested != cache.order ? requested : null;
      retryOrder = null;
      loadError = null;
    });
    try {
      final result =
          await widget.loadReplies(more ? cache.cursor : null, requested);
      if (!mounted || version != _request) return;
      setState(() {
        cache = cache.withPage(widget.rootEntry, result,
            requestedOrder: requested, more: more, merge: merge);
        _rememberIds();
      });
      widget.onCacheUpdated?.call(cache);
    } catch (error) {
      if (mounted && version == _request) {
        setState(() {
          loadError = error is FeedException
              ? error.displayMessage
              : Copy.retryLoadingReplies;
          retryOrder = pendingOrder;
        });
      }
    } finally {
      if (mounted && version == _request) {
        setState(() {
          loading = false;
          pendingOrder = null;
        });
      }
    }
  }

  Future<void> refresh() {
    locating = false;
    locateExhausted = false;
    return load(order: cache.order);
  }

  Future<void> _locate(String id) async {
    // A seeded notification snapshot already contains the first page.
    var pages = cache.loaded ? 1 : 0;
    while (pages < widget.maxLocatePages &&
        !cache.replies.containsKey(id) &&
        (!cache.loaded || cache.hasMore)) {
      await load(more: cache.loaded);
      if (!mounted || !locating || loadError != null) break;
      pages++;
    }
    if (!mounted || !locating) return;
    setState(() {
      locating = false;
      locateExhausted = !cache.replies.containsKey(id);
      useFallback = !cache.replies.containsKey(id) &&
          widget.focusReplyFallback?.id == id;
      highlight = !deletedIds.contains(id) &&
          (useFallback || cache.replies.containsKey(id));
    });
    if (!highlight) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !highlight) return;
    final target = focusKey.currentContext;
    if (target != null) {
      await Scrollable.ensureVisible(target,
          alignment: 0.2,
          curve: Curves.easeOutCubic,
          duration: appReduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 240));
    }
    if (mounted) {
      _timer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => highlight = false);
      });
    }
  }

  void focusQuickReply(DetailEntry entry) {
    setState(() => replyTarget = entry.id == rootEntry.id ? null : entry);
    inputFocus.requestFocus();
  }

  Future<void> _sent() async {
    setState(() {
      replyTarget = null;
      cache = cache.withCount(cache.totalCount + 1);
    });
    widget.onCacheUpdated?.call(cache);
    await load(merge: true);
  }

  /// A reply may only start while the sheet is open, actions are enabled, the
  /// target still exists and the account is the one the sheet was opened with.
  bool _canStartReply(PostActionsApi? actions, DetailEntry target) =>
      !_closing &&
      effectiveActionsEnabled &&
      !deletedIds.contains(target.id) &&
      (_openedActionsGeneration == null ||
          actions?.generation?.call() == _openedActionsGeneration);

  Future<void> sendQuickReply() async {
    final actions = PostActions.maybeOf(context);
    final text = inputController.text.trim();
    if (sending ||
        !effectiveActionsEnabled ||
        actions == null ||
        text.isEmpty) {
      return;
    }
    final target = effectiveReplyTarget;
    if (!_canStartReply(actions, target)) return;
    final gen = _openedActionsGeneration;
    setState(() => sending = true);
    try {
      await actions.reply(widget.postId, target.id, text,
          expectedUid: widget.ownerUidListenable?.value);
      if (!mounted || (gen != null && actions.generation?.call() != gen))
        return;
      inputController.clear();
      inputFocus.unfocus();
      unawaited(AppHaptics.medium(context));
      showAppToast(context, ui(context, Copy.replySent),
          tone: AppToastTone.success);
      await _sent();
    } catch (error) {
      if (mounted) {
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.actionFailedCheckTheResultBeforeTrying),
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> openPhotoComposer() async {
    final open = widget.onOpenFullComposerReply;
    if (sending || open == null) return;
    final target = effectiveReplyTarget;
    if (!_canStartReply(PostActions.maybeOf(context), target)) return;
    setState(() => sending = true);
    try {
      final sent = await open(target);
      if (mounted && sent) await _sent();
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> requestClose(AppLocalizations strings) async {
    if (ModalRoute.isCurrentOf(context) != true) return;
    if (inputController.text.trim().isNotEmpty) {
      inputFocus.unfocus();
      final discard = await showAppConfirmDialog(context,
          title: strings.composerDiscardTitle,
          cancelLabel: strings.composerKeepEditing,
          confirmLabel: strings.composerDiscard,
          destructive: true);
      if (!discard || !mounted || ModalRoute.isCurrentOf(context) != true)
        return;
    }
    Navigator.of(context).pop();
  }

  Iterable<DetailEntry> get knownReplies {
    final map = <String, DetailEntry>{
      for (final item in widget.rootEntry.replies) item.id: item,
      for (final item in rootEntry.replies) item.id: item,
      if (widget.focusReplyFallback case final fallback?) fallback.id: fallback,
      ...cache.replies,
    };
    return map.values;
  }

  DetailEntry? resolveChainFocus() {
    final focusId = chainFocusId;
    if (focusId == null || deletedIds.contains(focusId)) return null;
    if (cache.replies[focusId] case final loaded?) return loaded;
    for (final item in knownReplies) {
      if (item.id == focusId) return item;
    }
    return null;
  }

}
