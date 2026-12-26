import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../feed/keyword_filters.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../profile/profile_navigation.dart';
import '../../sharing/share_content.dart';
import '../../ui/app_ui.dart';
import '../comment_like_menu.dart';
import '../post_actions.dart';
import '../post_detail_api.dart';
import '../reply_chain.dart';
import '../sub_comment_sheet.dart';

import 'detail_interaction_widgets.dart';
import 'detail_menus_and_sheets.dart';
import 'detail_thread_state.dart';
import 'numeric_id.dart';

export 'detail_interaction_widgets.dart';

class DetailInteractionRow extends StatefulWidget {
  const DetailInteractionRow({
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
  State<DetailInteractionRow> createState() => _InteractionRowState();
}

class _InteractionRowState extends DetailThreadState {
  static const _previewCount = 2;
  final _commentMenuKey = GlobalKey<CommentLikeMenuState>();
  final _replyMenuKeys = <String, GlobalKey<CommentLikeMenuState>>{};
  bool? _repostLiked;
  bool _repostLikeBusy = false;
  bool _repostMenuOpen = false;
  int? _repostLikeGeneration;
  bool _previewMenuOpen = false;

  @override
  void didUpdateWidget(covariant DetailInteractionRow oldWidget) {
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
    _replyMenuKeys.clear();
    super.dispose();
  }

  VoidCallback? _authorTap(DetailEntry entry) => profileTap(
        context,
        uid: entry.uid,
        name: entry.author,
        avatar: entry.avatar,
        getJson: widget.getJson,
      );

  bool _canMuteAuthor(DetailEntry entry) =>
      entry.uid != null &&
      isPositiveDecimalId(entry.uid!) &&
      entry.author.trim().isNotEmpty;

  bool _hasCommentMenuActions(
    BuildContext context,
    DetailEntry entry,
    VoidCallback? openAuthor,
  ) {
    final actions = PostActions.maybeOf(context);
    final filters = KeywordFilterScope.of(context);
    final hasText = entry.text.trim().isNotEmpty;
    return entry.images.isNotEmpty ||
        widget.onReply != null ||
        actions != null ||
        hasText ||
        openAuthor != null ||
        (filters != null && (_canMuteAuthor(entry) || hasText));
  }

  bool _hasRepostMenuActions(BuildContext context, VoidCallback? openAuthor) {
    final entry = this.entry;
    final post = entry.post;
    final hasValidPost = post != null && ShareContent.validId(post.id);
    final hasText = entry.text.trim().isNotEmpty;
    final filters = KeywordFilterScope.of(context);
    return widget.onOpenPost != null ||
        hasValidPost ||
        hasText ||
        openAuthor != null ||
        (filters != null &&
            (post != null || _canMuteAuthor(entry) || hasText));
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
    await showRepostOptions(
      context: context,
      currentRow: () => widget,
      entry: this.entry,
      openAuthor: _authorTap(this.entry),
      liked:
          _repostLiked ?? this.entry.post?.liked ?? this.entry.liked ?? false,
      toggleLike: _toggleRepostLike,
      setMenuOpen: (open) => _repostMenuOpen = open,
    );
  }

  Future<bool> Function()? _deleteCallback(DetailEntry entry) {
    final delete = widget.onDeleteEntry;
    return delete == null ? null : () => delete(entry);
  }

  VoidCallback? _viewChainCallback(DetailEntry reply) {
    if (widget.loadReplies == null) return null;
    final pool = <DetailEntry>[
      ...this.entry.replies,
      ...replies.values,
      if (widget.focusReplyFallback case final fallback?) fallback,
    ];
    if (!hasStrongReplyChain(
      root: this.entry,
      entry: reply,
      loadedReplies: pool,
      deletedIds: widget.deletedIds.value,
    )) {
      return null;
    }
    return () => unawaited(openDrawer(chainFocusId: reply.id));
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
      onReply: widget.onReply == null ? null : () => this.reply(reply),
      onViewChain: _viewChainCallback(reply),
    );
    if (reply.id == widget.focusReplyId) {
      row = AnimatedContainer(
        key: focusKey,
        duration: appReduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
        color: highlight
            ? Theme.of(context).colorScheme.primary.withValues(alpha: .16)
            : Colors.transparent,
        child: row,
      );
    }
    return KeyedSubtree(key: ValueKey(reply.id), child: row);
  }

  void _openThread() {
    if (displayCount > DetailThreadState.inlineSubCommentLimit) {
      unawaited(openDrawer());
    } else {
      expand();
    }
  }

  Future<void> _openPreviewMenu(DetailEntry reply) async {
    if (_previewMenuOpen) return;
    _previewMenuOpen = true;
    try {
      await showCommentActionMenu(
        context,
        entry: reply,
        enabled: widget.actionsEnabled,
        isEnabled: () => mounted && widget.actionsEnabled,
        likedOverride: widget.likedOverrides.value[reply.id],
        onLikeChanged: (value) => widget.onLikeChanged(reply.id, value),
        onReply: widget.onReply == null ? null : () => this.reply(reply),
        onOpenAuthor: _authorTap(reply),
        canDelete: widget.canDeleteEntry(reply),
        onViewChain: _viewChainCallback(reply),
        onDelete: _deleteCallback(reply),
      );
    } finally {
      _previewMenuOpen = false;
    }
  }

  Widget? _thread(BuildContext context, AppLocalizations strings,
      TextStyle? mutedStyle) {
    if (widget.loadReplies == null) return null;
    final entry = this.entry;
    final deleted = widget.deletedIds.value;
    final byTime = replyOrder == DetailOrder.time;
    if (!expanded) {
      final preview =
          entry.replies.isEmpty ? widget.entry.replies : entry.replies;
      final filtered = preview.where((reply) => !deleted.contains(reply.id));
      final shown = (byTime ? sortRepliesByTime(filtered) : filtered)
          .take(_previewCount)
          .toList();
      final count = math.max(displayCount, shown.length);
      if (count == 0 && shown.isEmpty && !loaded) return null;
      return DetailInlineThreadPreview(
        entryId: entry.id,
        postAuthorUid: widget.postAuthorUid,
        shownReplies: shown,
        totalCount: count,
        inlineSubCommentLimit: DetailThreadState.inlineSubCommentLimit,
        strings: strings,
        onOpenThread: _openThread,
        onOpenPreviewMenu: (reply) => unawaited(_openPreviewMenu(reply)),
        onOpenDrawer: () => unawaited(openDrawer()),
        onExpand: expand,
      );
    }
    final visible = [
      for (final reply in replies.values)
        if (!deleted.contains(reply.id)) reply,
    ];
    final orderedReplies = byTime ? sortRepliesByTime(visible) : visible;
    final count = displayCount;
    final fallback = widget.focusReplyFallback;
    final showFallback = this.fallback &&
        fallback != null &&
        !replies.containsKey(fallback.id) &&
        !deleted.contains(fallback.id);
    return DetailInlineThreadExpanded(
      entryId: entry.id,
      count: count,
      inlineSubCommentLimit: DetailThreadState.inlineSubCommentLimit,
      order: pendingOrder ?? replyOrder,
      orderSwitching: orderSwitching,
      showFallback: showFallback,
      fallbackEntry: fallback,
      visibleReplies: orderedReplies,
      loaded: loaded,
      hasMore: hasMore,
      loading: loading,
      failed: failed,
      strings: strings,
      mutedStyle: mutedStyle,
      buildReplyRow: _replyRow,
      onChangeReplyOrder: changeReplyOrder,
      onRetry: () => unawaited(
        load(order: retryOrder, more: retryOrder == null && loaded && hasMore),
      ),
      onLoadMore: () => unawaited(load(more: true)),
      onOpenDrawer: () => unawaited(openDrawer()),
      onCollapse: collapse,
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = PostActions.maybeOf(context);
    final currentGeneration = actions?.generation?.call();
    if (_repostLikeGeneration != currentGeneration) {
      _repostLikeGeneration = currentGeneration;
      _repostLiked = null;
    }
    final entry = this.entry;
    final openAuthor = _authorTap(entry);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final thread = _thread(context, strings, muted);
    if (!showHeader) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: thread ?? const SizedBox.shrink(),
      );
    }
    final hasRepostMenu =
        widget.repost && _hasRepostMenuActions(context, openAuthor);
    final onTap = widget.comment
        ? (_hasCommentMenuActions(context, entry, openAuthor)
            ? () => unawaited(_commentMenuKey.currentState?.openMenu())
            : null)
        : (hasRepostMenu ? () => unawaited(_openRepostMenu()) : null);
    return DetailInteractionEntryBody(
      entry: entry,
      postAuthorUid: widget.postAuthorUid,
      isComment: widget.comment,
      actionsEnabled: widget.actionsEnabled,
      likedOverride: widget.likedOverrides.value[entry.id],
      hasRepostMenu: hasRepostMenu,
      repostLikeBusy: _repostLikeBusy,
      commentMenuKey: _commentMenuKey,
      canDelete: widget.canDeleteEntry(entry),
      strings: strings,
      mutedStyle: muted,
      onTap: onTap,
      onOpenAuthor: openAuthor,
      onOpenRepostMenu: () => unawaited(_openRepostMenu()),
      onLikeChanged: (liked) => widget.onLikeChanged(entry.id, liked),
      onDelete: _deleteCallback(entry),
      onReply:
          widget.onReply == null ? null : () => unawaited(this.reply(entry)),
      thread: thread,
    );
  }
}
