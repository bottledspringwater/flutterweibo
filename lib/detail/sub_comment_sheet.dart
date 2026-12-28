import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../feed/feed_data.dart';
import '../feed/keyword_filters.dart';
import '../feed/post_embed_cards.dart';
import '../l10n/app_localizations.dart';
import '../reading/reading_history.dart';
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import 'comment_like_menu.dart';
import 'detail_order_settings.dart';
import 'page/sub_comment_widgets.dart';
import 'post_actions.dart';
import 'post_detail_api.dart';
import 'reply_chain.dart';
import 'sub_comments/reply_cache.dart';
import 'sub_comments/sheet_state.dart';
import 'sub_comments/thread_rows.dart';

export 'page/sub_comment_widgets.dart';
export 'sub_comments/reply_cache.dart' show SubCommentCacheSnapshot;
export 'sub_comments/thread_rows.dart' show ReplyOrderToggle, ThreadCommentRow;

Future<void> showSubCommentSheet(
  BuildContext context, {
  required String postId,
  required String? postAuthorUid,
  required DetailEntry rootEntry,
  bool rootIsPlaceholder = false,
  required Future<Map<String, dynamic>> Function(Uri) getJson,
  required Future<DetailEntries> Function(FeedCursor? cursor, DetailOrder order)
      loadReplies,
  ValueListenable<Map<String, bool>>? likeOverrides,
  void Function(String id, bool liked)? onLikeChanged,
  ValueListenable<Set<String>>? deletedIds,
  ValueListenable<String?>? ownerUidListenable,
  ValueListenable<bool>? actionsEnabledListenable,
  bool Function(DetailEntry entry)? canDeleteEntry,
  Future<bool> Function(DetailEntry entry)? onDeleteEntry,
  SubCommentCacheSnapshot? initialCache,
  void Function(SubCommentCacheSnapshot)? onCacheUpdated,
  String? focusReplyId,
  DetailEntry? focusReplyFallback,
  String? initialChainFocusId,
  Future<bool> Function(DetailEntry target)? onOpenFullComposerReply,
  bool actionsEnabled = true,
  int maxLocatePages = 5,
}) async {
  final actions = PostActions.maybeOf(context);
  final filters = KeywordFilterScope.of(context);
  final reading = ReadingScope.of(context);
  final embed = PostEmbedScope.of(context);
  await showAppBottomSheet<void>(
    context,
    safeAreaBottom: false,
    guardDismissal: true,
    builder: (_) {
      Widget child = SubCommentSheet(
        postId: postId,
        postAuthorUid: postAuthorUid,
        rootEntry: rootEntry,
        rootIsPlaceholder: rootIsPlaceholder,
        getJson: getJson,
        loadReplies: loadReplies,
        likeOverrides: likeOverrides,
        onLikeChanged: onLikeChanged,
        deletedIds: deletedIds,
        ownerUidListenable: ownerUidListenable,
        actionsEnabledListenable: actionsEnabledListenable,
        canDeleteEntry: canDeleteEntry,
        onDeleteEntry: onDeleteEntry,
        initialCache: initialCache,
        onCacheUpdated: onCacheUpdated,
        focusReplyId: focusReplyId,
        focusReplyFallback: focusReplyFallback,
        initialChainFocusId: initialChainFocusId,
        onOpenFullComposerReply: onOpenFullComposerReply,
        actionsEnabled: actionsEnabled,
        maxLocatePages: maxLocatePages,
      );
      if (embed != null) {
        child = PostEmbedScope(
          onOpenWeb: embed.onOpenWeb,
          loadArticle: embed.loadArticle,
          onOpenArticleWeb: embed.onOpenArticleWeb,
          resolveShortLink: embed.resolveShortLink,
          sessionGeneration: embed.sessionGeneration,
          sessionChanges: embed.sessionChanges,
          child: child,
        );
      }
      if (reading != null) child = ReadingScope(store: reading, child: child);
      if (filters != null) {
        child = KeywordFilterScope(filters: filters, child: child);
      }
      if (actions != null) child = PostActions(api: actions, child: child);
      return FractionallySizedBox(heightFactor: .86, child: child);
    },
  );
}

class SubCommentSheet extends StatefulWidget {
  const SubCommentSheet({
    super.key,
    required this.postId,
    required this.postAuthorUid,
    required this.rootEntry,
    this.rootIsPlaceholder = false,
    required this.getJson,
    required this.loadReplies,
    this.likeOverrides,
    this.onLikeChanged,
    this.deletedIds,
    this.ownerUidListenable,
    this.actionsEnabledListenable,
    this.canDeleteEntry,
    this.onDeleteEntry,
    this.initialCache,
    this.onCacheUpdated,
    this.focusReplyId,
    this.focusReplyFallback,
    this.initialChainFocusId,
    this.onOpenFullComposerReply,
    this.actionsEnabled = true,
    this.maxLocatePages = 5,
  });
  final String postId;
  final String? postAuthorUid;
  final DetailEntry rootEntry;
  final bool rootIsPlaceholder;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<DetailEntries> Function(FeedCursor? cursor, DetailOrder order)
      loadReplies;
  final ValueListenable<Map<String, bool>>? likeOverrides;
  final void Function(String id, bool liked)? onLikeChanged;
  final ValueListenable<Set<String>>? deletedIds;
  final ValueListenable<String?>? ownerUidListenable;
  final ValueListenable<bool>? actionsEnabledListenable;
  final bool Function(DetailEntry entry)? canDeleteEntry;
  final Future<bool> Function(DetailEntry entry)? onDeleteEntry;
  final SubCommentCacheSnapshot? initialCache;
  final void Function(SubCommentCacheSnapshot)? onCacheUpdated;
  final String? focusReplyId;
  final DetailEntry? focusReplyFallback;
  final String? initialChainFocusId;
  final Future<bool> Function(DetailEntry target)? onOpenFullComposerReply;
  final bool actionsEnabled;
  final int maxLocatePages;

  @override
  State<SubCommentSheet> createState() => _SubCommentSheetState();
}

class _SubCommentSheetState extends SubCommentStateBase {
  Widget _row(
    DetailEntry entry, {
    bool root = false,
    bool allowViewChain = true,
  }) {
    final delete = widget.onDeleteEntry;
    final enabled = effectiveActionsEnabled && !sending;
    final ownerUid = widget.ownerUidListenable?.value;
    final canDelete = widget.ownerUidListenable != null
        ? (ownerUid != null &&
            (entry.uid == ownerUid || widget.postAuthorUid == ownerUid))
        : (widget.canDeleteEntry?.call(entry) ?? false);
    final canViewChain = allowViewChain &&
        !root &&
        hasStrongReplyChain(
          root: rootEntry,
          entry: entry,
          loadedReplies: knownReplies,
          deletedIds: deletedIds,
        );
    final onLikeChanged = widget.onLikeChanged;
    return ThreadCommentRow(
      menuKey:
          menuKeys.putIfAbsent(entry.id, GlobalKey<CommentLikeMenuState>.new),
      entry: entry,
      root: root,
      postAuthorUid: widget.postAuthorUid,
      getJson: widget.getJson,
      enabled: enabled,
      likedOverride: widget.likeOverrides?.value[entry.id],
      onLikeChanged: onLikeChanged == null
          ? null
          : (liked) => onLikeChanged(entry.id, liked),
      onReply: canReply ? () => focusQuickReply(entry) : null,
      onViewChain:
          canViewChain ? () => setState(() => chainFocusId = entry.id) : null,
      canDelete: canDelete,
      onDelete: delete == null
          ? null
          : () async {
              final success = await delete(entry);
              if (mounted && root && success) closeDeletedRoot();
              return success;
            },
    );
  }

  void _clearReplyTarget() => setState(() => replyTarget = null);

  void _exitChain() => setState(() => chainFocusId = null);

  void _handleDragStarted() {
    locating = false;
    if (locateExhausted) {
      setState(() => locateExhausted = false);
    }
  }

  void _handleOrderChanged(DetailOrder order) {
    locating = false;
    locateExhausted = false;
    unawaited(
        DetailOrderSettings.setReplyOrder(order).catchError((Object _) {}));
    unawaited(load(order: order));
  }

  void _loadMore() {
    locateExhausted = false;
    unawaited(load(more: true));
  }

  void _retryLoad() => unawaited(
        load(
          order: retryOrder,
          more: retryOrder == null && cache.loaded && cache.hasMore,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final chainFocus = resolveChainFocus();
    final deleted = deletedIds;
    final iterable = deleted.isEmpty
        ? cache.replies.values
        : cache.replies.values.where((entry) => !deleted.contains(entry.id));
    final ordered = cache.order == DetailOrder.time
        ? sortRepliesByTime(iterable)
        : iterable.toList(growable: false);
    final fallback = widget.focusReplyFallback;
    final showFallback = useFallback &&
        fallback != null &&
        !deleted.contains(fallback.id) &&
        !cache.replies.containsKey(fallback.id);
    final rows = showFallback ? [fallback, ...ordered] : ordered;
    final count = math.max(replyCount, rows.length);

    Widget replyAt(int index) {
      final reply = rows[index];
      Widget row = _row(reply);
      if (reply.id == widget.focusReplyId) {
        row = SubCommentFocusHighlight(
          focusKey: focusKey,
          highlight: highlight,
          showSourceLabel: showFallback,
          sourceLabel: strings.detailFromNotification,
          child: row,
        );
      }
      return KeyedSubtree(key: ValueKey(reply.id), child: row);
    }

    // Lay out the prefix through the target so ensureVisible can find a distant reply.
    final prefix = widget.focusReplyId == null
        ? 0
        : rows.indexWhere((e) => e.id == widget.focusReplyId) + 1;
    final chain = chainFocus == null
        ? null
        : buildStrongReplyChain(
            root: rootEntry,
            focus: chainFocus,
            loadedReplies: knownReplies,
            deletedIds: deleted,
            includeRoot: cache.rootEntry != null || !widget.rootIsPlaceholder,
          );

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: inputController,
      builder: (context, value, child) => PopScope(
        canPop: chain == null && value.text.trim().isEmpty,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop || !mounted) return;
          if (chain != null) {
            _exitChain();
          } else {
            unawaited(requestClose(strings));
          }
        },
        child: child!,
      ),
      child: Column(
        children: [
          SubCommentSheetHeader(
            isChainView: chain != null,
            title: chain != null
                ? strings.replyChainTitle
                : strings.allRepliesSheetTitle(count),
            backTooltip: strings.backToAllReplies,
            closeTooltip: strings.linkDialogClose,
            onBack: _exitChain,
            onClose: () => unawaited(requestClose(strings)),
          ),
          Expanded(
            child: PageStorage(
              bucket: pageStorageBucket,
              child: AppRefreshIndicator(
                onRefresh: refresh,
                child: AutoPagination(
                  enabled: chain == null &&
                      cache.loaded &&
                      cache.hasMore &&
                      !loading &&
                      !locating &&
                      !locateExhausted &&
                      loadError == null,
                  progress: (widget.rootEntry.id, cache.order, cache.cursor),
                  onLoadMore: () => load(more: true),
                  child: chain != null
                      ? SubCommentChainScrollView(
                          chain: chain,
                          cacheHasMore: cache.hasMore,
                          loading: loading,
                          canReply: canReply,
                          loadError: loadError,
                          postAuthorUid: widget.postAuthorUid,
                          strings: strings,
                          buildRow: _row,
                          onLoadMore: () => unawaited(load(more: true)),
                          onRetry: _retryLoad,
                        )
                      : SubCommentRepliesScrollView(
                          rootId: widget.rootEntry.id,
                          showRoot: cache.rootEntry != null ||
                              !widget.rootIsPlaceholder,
                          count: count,
                          order: cache.order,
                          pendingOrder: pendingOrder,
                          loading: loading,
                          silent: silent,
                          hasMore: cache.hasMore,
                          loadError: loadError,
                          canReply: canReply,
                          rowsLength: rows.length,
                          prefix: prefix,
                          scrollController: allRepliesScroll,
                          buildRootRow: () => _row(rootEntry, root: true),
                          buildReplyAt: replyAt,
                          onDragStarted: _handleDragStarted,
                          onOrderChanged: _handleOrderChanged,
                          onLoadMore: _loadMore,
                          onRetry: _retryLoad,
                        ),
                ),
              ),
            ),
          ),
          if (canReply)
            SubCommentInputBar(
              strings: strings,
              inputController: inputController,
              inputFocus: inputFocus,
              sending: sending,
              replyTargetAuthor: replyTarget?.author,
              hintAuthor: effectiveReplyTarget.author,
              hasPhotoComposer: widget.onOpenFullComposerReply != null,
              onClearReplyTarget: _clearReplyTarget,
              onOpenPhotoComposer: openPhotoComposer,
              onSubmit: sendQuickReply,
            ),
        ],
      ),
    );
  }
}
