import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../emoji/emoji_text.dart';
import '../../emoji/safe_emoji_text.dart';
import '../../feed/feed_data.dart';
import '../../feed/filtered_content.dart';
import '../../feed/keyword_filters.dart';
import '../../feed/post_card.dart';
import '../../feed/post_embed_cards.dart';
import '../../identity/user_name.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../profile/profile_navigation.dart';
import '../../reading/cached_image.dart';
import '../../reading/reading_text_settings.dart';
import '../../sharing/share_content.dart';
import '../../ui/app_theme_data.dart' show appCardDividerColor, appInputRadius;
import '../../ui/app_ui.dart';
import '../comment_images.dart';
import '../comment_like_menu.dart';
import '../entry_meta_line.dart';
import '../post_actions.dart';
import '../post_detail_api.dart';
import '../reply_chain.dart';
import '../sub_comment_sheet.dart';

import 'detail_menus_and_sheets.dart';
import 'detail_thread_state.dart';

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
    final entry = this.entry;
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
    if (displayCount > DetailThreadState.inlineSubCommentLimit) {
      unawaited(openDrawer());
    } else {
      expand();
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
          onReply: widget.onReply == null ? null : () => this.reply(reply),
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
    final entry = this.entry;
    final deleted = widget.deletedIds.value;
    final byTime = replyOrder == DetailOrder.time;
    final preview =
        entry.replies.isEmpty ? widget.entry.replies : entry.replies;
    final filtered = preview.where((reply) => !deleted.contains(reply.id));
    final shown = (byTime ? sortRepliesByTime(filtered) : filtered)
        .take(_previewCount)
        .toList();
    final count = math.max(displayCount, shown.length);
    if (count == 0 && shown.isEmpty && !expanded && !loaded) return null;
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    Widget drawerButton() =>
        _threadButton(strings.viewAllRepliesCount(count), openDrawer,
            trailing: const Icon(Icons.chevron_right_rounded, size: 16));
    if (!expanded) {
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
            count > DetailThreadState.inlineSubCommentLimit
                ? drawerButton()
                : _threadButton(
                    CopyMessage(Copy.viewRepliesCount, [count]), expand),
        ]),
      );
    }
    final visible =
        replies.values.where((reply) => !deleted.contains(reply.id));
    final fallback = widget.focusReplyFallback;
    final showFallback = this.fallback &&
        fallback != null &&
        !replies.containsKey(fallback.id) &&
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
                order: pendingOrder ?? replyOrder,
                onChanged: changeReplyOrder),
          ]),
        if (orderSwitching)
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: LinearProgressIndicator(minHeight: 2)),
        if (showFallback) ...[
          Text(strings.detailFromNotification, style: muted),
          _replyRow(fallback),
        ],
        for (final reply in byTime ? sortRepliesByTime(visible) : visible)
          _replyRow(reply),
        if (loaded && visible.isEmpty && !showFallback && !hasMore && !loading)
          UiText(Copy.noRepliesAvailable, style: muted),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (failed)
            _threadButton(
                Copy.retryLoadingReplies,
                () => load(
                    order: retryOrder,
                    more: retryOrder == null && loaded && hasMore))
          else if (loading && !orderSwitching)
            const SizedBox.square(
                dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
          else if (hasMore && !loading)
            _threadButton(Copy.loadMoreReplies, () => load(more: true)),
          if (count > DetailThreadState.inlineSubCommentLimit) drawerButton(),
          _threadButton(Copy.hideReplies, collapse),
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
    final entry = this.entry;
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
    if (!showHeader) {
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
                                    : () => unawaited(this.reply(entry)),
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
