import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../emoji/emoji_text.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/filtered_content.dart';
import '../feed/keyword_filters.dart';
import '../feed/post_card.dart' show openInlineImageLink;
import '../feed/post_embed_cards.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../profile/profile_navigation.dart';
import '../reading/cached_image.dart';
import '../reading/reading_history.dart';
import '../ui/app_theme_data.dart' show appInputRadius;
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import 'comment_images.dart';
import 'comment_like_menu.dart';
import 'entry_meta_line.dart';
import 'post_actions.dart';
import 'post_detail_api.dart';
import 'reply_chain.dart';

class SubCommentCacheSnapshot {
  const SubCommentCacheSnapshot({
    this.rootEntry,
    required this.replies,
    this.cursor,
    required this.hasMore,
    required this.order,
    required this.totalCount,
    required this.fetchedAt,
    required this.loaded,
    this.seenCursors = const [],
  });

  final DetailEntry? rootEntry;
  final Map<String, DetailEntry> replies;
  final FeedCursor? cursor;
  final bool hasMore, loaded;
  final DetailOrder order;
  final int totalCount;
  final DateTime fetchedAt;
  final List<FeedCursor> seenCursors;

  factory SubCommentCacheSnapshot.empty(DetailEntry entry) =>
      SubCommentCacheSnapshot(
          replies: const {},
          hasMore: false,
          order: DetailOrder.hot,
          totalCount: math.max(entry.replyCount ?? 0, entry.replies.length),
          fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
          loaded: false);

  SubCommentCacheSnapshot withCount(int count) => SubCommentCacheSnapshot(
      rootEntry: rootEntry,
      replies: replies,
      cursor: cursor,
      hasMore: hasMore,
      order: order,
      totalCount: count,
      fetchedAt: fetchedAt,
      loaded: loaded,
      seenCursors: seenCursors);

  SubCommentCacheSnapshot withPage(
    DetailEntry parent,
    DetailEntries page, {
    required DetailOrder requestedOrder,
    bool more = false,
    bool merge = false,
  }) {
    final root = page.rootComment ?? rootEntry;
    var hydrated =
        page.entries.where((item) => item.id == parent.id).lastOrNull ?? root;
    if (hydrated != null && !identical(hydrated, rootEntry)) {
      hydrated = _mergeReplyMedia(hydrated, rootEntry ?? parent, isRoot: true);
    }
    final previous = {
      for (final item in parent.replies) item.id: item,
      for (final item in rootEntry?.replies ?? const <DetailEntry>[])
        item.id: item,
      for (final item in root?.replies ?? const <DetailEntry>[]) item.id: item,
      for (final item in hydrated?.replies ?? const <DetailEntry>[])
        item.id: item,
      ...replies,
    };
    final known = {
      ...previous,
      for (final item in page.entries)
        if (item.id != parent.id) item.id: item,
    };
    final roots = [
      parent,
      if (hydrated != null) hydrated,
      if (rootEntry != null) rootEntry!,
    ];
    final updated = <String, DetailEntry>{if (more) ...replies};
    for (final item in page.entries) {
      if (item.id == parent.id) continue;
      final reply = _mergeReplyMedia(item, previous[item.id]);
      updated[item.id] = _stripInheritedReplyImages(reply, known, roots);
    }
    if (merge) {
      for (final item in replies.values) {
        updated.putIfAbsent(item.id, () => item);
      }
    }
    final preserveTail = merge && loaded && seenCursors.isNotEmpty;
    final seen = more || preserveTail ? [...seenCursors] : <FeedCursor>[];
    final next = preserveTail ? cursor : page.cursor;
    final hasNext = preserveTail
        ? hasMore
        : page.hasMore && next != null && !seen.any(next.sameAs);
    if (!preserveTail && hasNext) seen.add(next!);
    return SubCommentCacheSnapshot(
      rootEntry: hydrated,
      replies: Map.unmodifiable(updated),
      hasMore: hasNext,
      cursor: hasNext ? next : null,
      seenCursors: List.unmodifiable(seen),
      order: requestedOrder,
      totalCount: math.max(
          updated.length,
          math.max(math.max(parent.replyCount ?? 0, hydrated?.replyCount ?? 0),
              math.max(page.totalNumber ?? 0, totalCount))),
      fetchedAt: DateTime.now(),
      loaded: true,
    );
  }
}

final _replyAuthorPrefix = RegExp(r'^回复\s*@([^:：]+)[:：]');

DetailEntry _stripInheritedReplyImages(
    DetailEntry item, Map<String, DetailEntry> known, List<DetailEntry> roots) {
  if (item.images.isEmpty || item.hasOwnPhotoText) return item;
  final summaryAuthor = item.replyTarget?.author.trim() ?? '';
  final replyTargetAuthor = summaryAuthor.isNotEmpty
      ? summaryAuthor
      : _replyAuthorPrefix.firstMatch(item.text.trimLeft())?.group(1)?.trim() ??
          '';
  final replyToId = item.replyToId;
  final knownTarget = replyToId == item.id ? null : known[replyToId];
  final targets = <List<PostImage>>[
    if (knownTarget != null) knownTarget.images,
    if (roots.any((root) => root.id == replyToId) ||
        (replyToId == null && replyTargetAuthor.isEmpty))
      for (final root in roots) root.images,
    if (replyTargetAuthor.isNotEmpty) ...[
      for (final root in roots)
        if (root.author.trim() == replyTargetAuthor) root.images,
      for (final other in known.values)
        if (other.id != item.id && other.author.trim() == replyTargetAuthor)
          other.images,
    ],
  ];
  final images = stripInheritedCommentImages(item.images, targets);
  return identical(images, item.images) ? item : item.copyWith(images: images);
}

// Only merge variants of the same photo and preserve explicit reply_comment
// metadata across snapshots. A text-only reply must stay text-only.
DetailEntry _mergeReplyMedia(DetailEntry incoming, DetailEntry? preview,
    {bool isRoot = false}) {
  if (preview == null) return incoming;
  final replyToId = incoming.replyToId ?? preview.replyToId;
  final replyTarget = incoming.replyTarget ?? preview.replyTarget;
  final mergeImages = preview.images.isNotEmpty && incoming.images.isNotEmpty;
  if (!isRoot &&
      !mergeImages &&
      replyToId == incoming.replyToId &&
      identical(replyTarget, incoming.replyTarget)) {
    return incoming;
  }
  final images = isRoot
      ? _mergeRootImages(incoming.images, preview.images)
      : mergeImages
          ? List<PostImage>.unmodifiable([
              for (var i = 0; i < incoming.images.length; i++)
                i < preview.images.length &&
                        incoming.images[i].matches(preview.images[i])
                    ? preview.images[i].withFallback(incoming.images[i])
                    : incoming.images[i],
            ])
          : incoming.images;
  return DetailEntry(
    id: incoming.id,
    uid: incoming.uid ?? preview.uid,
    author: incoming.author,
    identity: incoming.identity,
    avatar: incoming.avatar ?? preview.avatar,
    text: incoming.text,
    emojiImages: incoming.emojiImages,
    mentionLinks: incoming.mentionLinks,
    superTopicLinks: incoming.superTopicLinks.isNotEmpty
        ? incoming.superTopicLinks
        : preview.superTopicLinks,
    webLinks: incoming.webLinks,
    images: images,
    hasOwnPhotoText: incoming.hasOwnPhotoText,
    replyToId: replyToId,
    replyTarget: replyTarget,
    liked: incoming.liked ?? preview.liked,
    likeCount: incoming.likeCount ?? preview.likeCount,
    time: incoming.time.isNotEmpty ? incoming.time : preview.time,
    region: incoming.region.isNotEmpty ? incoming.region : preview.region,
    replyCount: incoming.replyCount ?? (isRoot ? preview.replyCount : null),
    replies: incoming.replies,
    post: incoming.post,
    folded: incoming.folded,
  );
}

List<PostImage> _mergeRootImages(
    List<PostImage> incoming, List<PostImage> existing) {
  if (incoming.isEmpty) return existing;
  if (existing.isEmpty) return incoming;
  return List<PostImage>.unmodifiable(incoming.map((image) {
    final resolved = existing.where(image.matches).firstOrNull;
    if (resolved == null) return image;
    // The thumbnail, viewer, and full slots can all point at the same URL.
    // Such a URL is already usable, even without distinct size variants.
    return PostImage(
      thumbnailUrl: resolved.thumbnailUrl.isNotEmpty
          ? resolved.thumbnailUrl
          : image.thumbnailUrl,
      viewerUrl:
          resolved.viewerUrl.isNotEmpty ? resolved.viewerUrl : image.viewerUrl,
      fullUrl: resolved.fullUrl.isNotEmpty ? resolved.fullUrl : image.fullUrl,
      liveVideoUrl: resolved.liveVideoUrl ?? image.liveVideoUrl,
      mediaType: resolved.mediaType ?? image.mediaType,
      width: resolved.width ?? image.width,
      height: resolved.height ?? image.height,
      picId: resolved.picId ?? image.picId,
      originPostId: resolved.originPostId ?? image.originPostId,
    );
  }));
}

class ReplyOrderToggle extends StatelessWidget {
  const ReplyOrderToggle({
    super.key,
    required this.order,
    required this.onChanged,
  });

  final DetailOrder order;
  final ValueChanged<DetailOrder>? onChanged;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onChanged == null ? 0.5 : 1.0,
        child: AppSegmentedControl<DetailOrder>(
          compact: true,
          value: order,
          segments: {
            DetailOrder.hot: ui(context, Copy.top),
            DetailOrder.time: ui(context, Copy.latest),
          },
          onChanged: onChanged,
        ),
      );
}

/// A fully expanded comment in either the inline thread or the drawer.
class ThreadCommentRow extends StatelessWidget {
  const ThreadCommentRow({
    super.key,
    required this.entry,
    required this.menuKey,
    required this.getJson,
    required this.enabled,
    this.postAuthorUid,
    this.inline = false,
    this.root = false,
    this.likedOverride,
    this.onLikeChanged,
    this.onReply,
    this.onViewChain,
    this.canDelete = false,
    this.onDelete,
  });
  final DetailEntry entry;
  final GlobalKey<CommentLikeMenuState> menuKey;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final String? postAuthorUid;
  final bool enabled, inline, root, canDelete;
  final bool? likedOverride;
  final ValueChanged<bool>? onLikeChanged;
  final VoidCallback? onReply;
  final VoidCallback? onViewChain;
  final Future<bool> Function()? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final openAuthor = profileTap(context,
        uid: entry.uid,
        name: entry.author,
        avatar: entry.avatar,
        getJson: getJson);
    void rowTap() => unawaited(menuKey.currentState?.openMenu());
    final embed = PostEmbedScope.of(context);
    return FilteredContent(
      identity: 'reply:${entry.id}',
      match: (filters) =>
          filters.matchAccount(entry.uid) ?? filters.matchText(entry.text),
      child: InkWell(
          onTap: rowTap,
          child: Padding(
            padding: inline
                ? const EdgeInsets.symmetric(vertical: 6)
                : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              GestureDetector(
                  onTap: openAuthor,
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                      width: inline ? 20 : 32,
                      child: Center(
                          child: CachedAvatar(
                              url: entry.avatar,
                              radius: root
                                  ? 16
                                  : inline
                                      ? 10
                                      : 12)))),
              const SizedBox(width: 8),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Row(children: [
                      Expanded(
                          child: GestureDetector(
                              onTap: openAuthor,
                              behavior: HitTestBehavior.opaque,
                              child: UserName(
                                  name: entry.author,
                                  isPostAuthor:
                                      isSameWeiboUid(entry.uid, postAuthorUid),
                                  compactAuthorBadge: inline,
                                  identity: entry.identity,
                                  style: theme.textTheme.labelLarge))),
                    ]),
                    if (entry.text.isNotEmpty)
                      Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: FilterableSelection(
                              enableTranslation: true,
                              child: GestureDetector(
                                  onTap: rowTap,
                                  child: EmojiText(entry.text,
                                      mentions: entry.mentionLinks,
                                      superTopicLinks: entry.superTopicLinks,
                                      observed: entry.emojiImages,
                                      webLinks: entry.webLinks,
                                      onOpenWeb: embed == null
                                          ? null
                                          : (uri) =>
                                              embed.onOpenWeb(context, uri),
                                      imageLinkAction: (label, uri) => label ==
                                                  postImageLinkLabel &&
                                              isPostImageLink(uri)
                                          ? () => unawaited(
                                              openInlineImageLink(context, uri))
                                          : null,
                                      style: theme.textTheme.bodyMedium)))),
                    if (entry.images.isNotEmpty)
                      CommentImages(
                          key: ValueKey(entry.id),
                          images: entry.images,
                          maxSingleWidth: inline ? 96 : 120,
                          maxTwoWidth: inline ? 188 : 216,
                          maxMultiWidth: inline ? 204 : 240),
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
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
                            key: menuKey,
                            entry: entry,
                            compact: true,
                            enabled: enabled,
                            showMenuButton: false,
                            onReply: onReply,
                            onOpenAuthor: openAuthor,
                            onViewChain: onViewChain,
                            likedOverride: likedOverride,
                            onLikeChanged: onLikeChanged,
                            canDelete: canDelete,
                            onDelete: onDelete,
                          ),
                        ],
                      ),
                    ),
                  ])),
            ]),
          )),
    );
  }
}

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
            child: child);
      }
      if (reading != null) child = ReadingScope(store: reading, child: child);
      if (filters != null)
        child = KeywordFilterScope(filters: filters, child: child);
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

class _SubCommentSheetState extends State<SubCommentSheet> {
  late SubCommentCacheSnapshot _cache;
  final _menuKeys = <String, GlobalKey<CommentLikeMenuState>>{};
  final _focusKey = GlobalKey();
  final _pageStorageBucket = PageStorageBucket();
  final _allRepliesScroll = ScrollController();
  final _input = EmojiSafeTextEditingController();
  final _inputFocus = FocusNode();
  final _knownIds = <String>{};
  bool _loading = false, _silent = false, _sending = false;
  bool _locating = false, _locateExhausted = false;
  bool _highlight = false, _fallback = false;
  bool _closing = false;
  DetailOrder? _pendingOrder, _retryOrder;
  Object? _error;
  Timer? _timer;
  DetailEntry? _replyTarget;
  String? _chainFocusId;
  int _request = 0;
  Listenable? _sessionChanges;
  int? _openedSessionGeneration;
  int? _openedActionsGeneration;
  DetailEntry get _root => _cache.rootEntry ?? widget.rootEntry;
  DetailEntry get _effectiveReplyTarget => _replyTarget ?? _root;
  Set<String> get _deleted => widget.deletedIds?.value ?? const <String>{};
  int get _count => math.max(
      0, _cache.totalCount - _knownIds.where(_deleted.contains).length);
  bool get _effectiveActionsEnabled =>
      widget.actionsEnabledListenable?.value ?? widget.actionsEnabled;
  bool get _canReply =>
      _effectiveActionsEnabled && PostActions.maybeOf(context) != null;

  @override
  void initState() {
    super.initState();
    final cached = widget.initialCache;
    _cache = cached != null && cached.loaded
        ? cached
        : SubCommentCacheSnapshot.empty(widget.rootEntry);
    _chainFocusId = widget.initialChainFocusId;
    _rememberIds();
    widget.likeOverrides?.addListener(_changed);
    widget.deletedIds?.addListener(_changed);
    widget.ownerUidListenable?.addListener(_changed);
    widget.actionsEnabledListenable?.addListener(_changed);
    if (widget.focusReplyId != null) {
      _locating = true;
      unawaited(_locate(widget.focusReplyId!));
    } else if (!_cache.loaded) {
      unawaited(_load());
    } else if (DateTime.now().difference(_cache.fetchedAt) >=
        const Duration(seconds: 30)) {
      unawaited(_load(merge: true, silent: true));
    }
    if (_deleted.contains(widget.rootEntry.id)) _closeDeletedRoot();
  }

  void _rememberIds() {
    _knownIds.addAll(_cache.replies.keys);
    _knownIds.addAll(widget.rootEntry.replies.map((e) => e.id));
    _knownIds.addAll(_root.replies.map((e) => e.id));
    if (widget.focusReplyFallback case final entry?) _knownIds.add(entry.id);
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
      _closeDeletedRoot();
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
      oldWidget.deletedIds?.removeListener(_changed);
      widget.deletedIds?.addListener(_changed);
      _changed();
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

  void _closeDeletedRoot() {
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
    if (_deleted.contains(widget.rootEntry.id)) _closeDeletedRoot();
    setState(() {
      if (_deleted.contains(_replyTarget?.id)) _replyTarget = null;
      if (_chainFocusId != null && _deleted.contains(_chainFocusId)) {
        _chainFocusId = null;
      }
    });
  }

  @override
  void dispose() {
    _sessionChanges?.removeListener(_handleSessionChanged);
    widget.likeOverrides?.removeListener(_changed);
    widget.deletedIds?.removeListener(_changed);
    widget.ownerUidListenable?.removeListener(_changed);
    widget.actionsEnabledListenable?.removeListener(_changed);
    _allRepliesScroll.dispose();
    _input.dispose();
    _inputFocus.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load(
      {bool more = false,
      bool merge = false,
      bool silent = false,
      DetailOrder? order}) async {
    if (_closing ||
        (_loading && order == null && !merge) ||
        (more && !_cache.hasMore)) return;
    final requested = order ?? _cache.order;
    final version = ++_request;
    setState(() {
      _loading = true;
      _silent = silent;
      _pendingOrder = requested != _cache.order ? requested : null;
      _retryOrder = null;
      _error = null;
    });
    try {
      final result =
          await widget.loadReplies(more ? _cache.cursor : null, requested);
      if (!mounted || version != _request) return;
      setState(() {
        _cache = _cache.withPage(widget.rootEntry, result,
            requestedOrder: requested, more: more, merge: merge);
        _rememberIds();
      });
      widget.onCacheUpdated?.call(_cache);
    } catch (error) {
      if (mounted && version == _request) {
        setState(() {
          _error = error is FeedException
              ? error.displayMessage
              : Copy.retryLoadingReplies;
          _retryOrder = _pendingOrder;
        });
      }
    } finally {
      if (mounted && version == _request) {
        setState(() {
          _loading = false;
          _pendingOrder = null;
        });
      }
    }
  }

  Future<void> _refresh() {
    _locating = false;
    _locateExhausted = false;
    return _load(order: _cache.order);
  }

  Future<void> _locate(String id) async {
    // A seeded notification snapshot already contains the first page.
    var pages = _cache.loaded ? 1 : 0;
    while (pages < widget.maxLocatePages &&
        !_cache.replies.containsKey(id) &&
        (!_cache.loaded || _cache.hasMore)) {
      await _load(more: _cache.loaded);
      if (!mounted || !_locating || _error != null) break;
      pages++;
    }
    if (!mounted || !_locating) return;
    setState(() {
      _locating = false;
      _locateExhausted = !_cache.replies.containsKey(id);
      _fallback = !_cache.replies.containsKey(id) &&
          widget.focusReplyFallback?.id == id;
      _highlight = !_deleted.contains(id) &&
          (_fallback || _cache.replies.containsKey(id));
    });
    if (!_highlight) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_highlight) return;
    final target = _focusKey.currentContext;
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
        if (mounted) setState(() => _highlight = false);
      });
    }
  }

  void _focusQuickReply(DetailEntry entry) {
    setState(() => _replyTarget = entry.id == _root.id ? null : entry);
    _inputFocus.requestFocus();
  }

  Future<void> _sent() async {
    setState(() {
      _replyTarget = null;
      _cache = _cache.withCount(_cache.totalCount + 1);
    });
    widget.onCacheUpdated?.call(_cache);
    await _load(merge: true);
  }

  /// A reply may only start while the sheet is open, actions are enabled, the
  /// target still exists and the account is the one the sheet was opened with.
  bool _canStartReply(PostActionsApi? actions, DetailEntry target) =>
      !_closing &&
      _effectiveActionsEnabled &&
      !_deleted.contains(target.id) &&
      (_openedActionsGeneration == null ||
          actions?.generation?.call() == _openedActionsGeneration);

  Future<void> _sendQuickReply() async {
    final actions = PostActions.maybeOf(context);
    final text = _input.text.trim();
    if (_sending ||
        !_effectiveActionsEnabled ||
        actions == null ||
        text.isEmpty) {
      return;
    }
    final target = _effectiveReplyTarget;
    if (!_canStartReply(actions, target)) return;
    final gen = _openedActionsGeneration;
    setState(() => _sending = true);
    try {
      await actions.reply(widget.postId, target.id, text,
          expectedUid: widget.ownerUidListenable?.value);
      if (!mounted || (gen != null && actions.generation?.call() != gen))
        return;
      _input.clear();
      _inputFocus.unfocus();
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
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _openPhotoComposer() async {
    final open = widget.onOpenFullComposerReply;
    if (_sending || open == null) return;
    final target = _effectiveReplyTarget;
    if (!_canStartReply(PostActions.maybeOf(context), target)) return;
    setState(() => _sending = true);
    try {
      final sent = await open(target);
      if (mounted && sent) await _sent();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _requestClose(AppLocalizations strings) async {
    if (ModalRoute.isCurrentOf(context) != true) return;
    if (_input.text.trim().isNotEmpty) {
      _inputFocus.unfocus();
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

  Widget _inputBar(AppLocalizations strings) {
    final colors = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
        borderRadius: BorderRadius.circular(appComposerRadius),
        borderSide: appSurfaceBorder(colors));
    const actionSize = Size(44, 44);
    final actionStyle = IconButton.styleFrom(
      minimumSize: actionSize,
      maximumSize: actionSize,
      shape: const CircleBorder(),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 1),
          if (_replyTarget case final target?)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, end: 16),
              child: Tooltip(
                  message:
                      MaterialLocalizations.of(context).deleteButtonTooltip,
                  child: AppPillButton(
                      compact: true,
                      icon: Icons.close_rounded,
                      label: SafeEmojiText(
                          strings.replyingToTarget(target.author),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      onPressed: _sending
                          ? null
                          : () => setState(() => _replyTarget = null))),
            ),
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
                widget.onOpenFullComposerReply == null ? 16 : 8, 4, 8, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (widget.onOpenFullComposerReply != null)
                  IconButton(
                    style: actionStyle,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    tooltip: strings.composerAddPhotos,
                    onPressed: _sending ? null : _openPhotoComposer,
                  ),
                Expanded(
                  child: TextField(
                    controller: _input,
                    focusNode: _inputFocus,
                    enabled: !_sending,
                    minLines: 1,
                    maxLines: 3,
                    textAlignVertical: TextAlignVertical.center,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendQuickReply(),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colors.surfaceContainerLow,
                      border: border,
                      enabledBorder: border,
                      focusedBorder: border.copyWith(
                          borderSide: BorderSide(
                              color: colors.primary.withValues(alpha: .45))),
                      disabledBorder: border,
                      hintText:
                          strings.replyInputHint(_effectiveReplyTarget.author),
                      isDense: true,
                      constraints: const BoxConstraints(minHeight: 44),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (_, value, __) => IconButton.filled(
                    key: const ValueKey('sub-comment-send'),
                    style: actionStyle,
                    tooltip: ui(context, Copy.send),
                    onPressed: _sending || value.text.trim().isEmpty
                        ? null
                        : _sendQuickReply,
                    icon: _sending
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.arrow_upward_rounded, size: 22),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Iterable<DetailEntry> get _knownReplies {
    final map = <String, DetailEntry>{
      for (final item in widget.rootEntry.replies) item.id: item,
      for (final item in _root.replies) item.id: item,
      if (widget.focusReplyFallback case final fallback?) fallback.id: fallback,
      ..._cache.replies,
    };
    return map.values;
  }

  DetailEntry? _resolveChainFocus() {
    final focusId = _chainFocusId;
    if (focusId == null || _deleted.contains(focusId)) return null;
    if (_cache.replies[focusId] case final loaded?) return loaded;
    for (final item in _knownReplies) {
      if (item.id == focusId) return item;
    }
    return null;
  }

  Widget _row(DetailEntry entry,
      {bool root = false, bool allowViewChain = true}) {
    final delete = widget.onDeleteEntry;
    final enabled = _effectiveActionsEnabled && !_sending;
    final ownerUid = widget.ownerUidListenable?.value;
    final canDelete = widget.ownerUidListenable != null
        ? (ownerUid != null &&
            (entry.uid == ownerUid || widget.postAuthorUid == ownerUid))
        : (widget.canDeleteEntry?.call(entry) ?? false);
    final canViewChain = allowViewChain &&
        !root &&
        hasStrongReplyChain(
          root: _root,
          entry: entry,
          loadedReplies: _knownReplies,
          deletedIds: _deleted,
        );
    return ThreadCommentRow(
      menuKey:
          _menuKeys.putIfAbsent(entry.id, GlobalKey<CommentLikeMenuState>.new),
      entry: entry,
      root: root,
      postAuthorUid: widget.postAuthorUid,
      getJson: widget.getJson,
      enabled: enabled,
      likedOverride: widget.likeOverrides?.value[entry.id],
      onLikeChanged: (liked) => widget.onLikeChanged?.call(entry.id, liked),
      onReply: _canReply ? () => _focusQuickReply(entry) : null,
      onViewChain:
          canViewChain ? () => setState(() => _chainFocusId = entry.id) : null,
      canDelete: canDelete,
      onDelete: delete == null
          ? null
          : () async {
              final success = await delete(entry);
              if (mounted && root && success) _closeDeletedRoot();
              return success;
            },
    );
  }

  Widget _missingChainNode(
    BuildContext context,
    MissingReplyChainNode node,
    AppLocalizations strings,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final summary = node.summary;
    final hasSummary = !node.deleted &&
        summary != null &&
        (summary.author.isNotEmpty ||
            summary.text.isNotEmpty ||
            summary.images.isNotEmpty);
    final embed = PostEmbedScope.of(context);
    return KeyedSubtree(
      key: ValueKey('missing-chain-node-${node.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(appInputRadius),
          ),
          child: hasSummary
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.replyChainUnloadedSummary,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (summary.author.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                              child: SafeEmojiText(
                            summary.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          )),
                          if (isSameWeiboUid(
                              summary.uid, widget.postAuthorUid)) ...[
                            const SizedBox(width: 4),
                            const PostAuthorBadge(compact: true),
                          ],
                        ],
                      ),
                    if (summary.text.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(
                            top: summary.author.isNotEmpty ? 2 : 0),
                        child: EmojiText(
                          summary.text,
                          mentions: summary.mentionLinks,
                          superTopicLinks: summary.superTopicLinks,
                          observed: summary.emojiImages,
                          webLinks: summary.webLinks,
                          onOpenWeb: embed == null
                              ? null
                              : (uri) => embed.onOpenWeb(context, uri),
                          imageLinkAction: (label, uri) => label ==
                                      postImageLinkLabel &&
                                  isPostImageLink(uri)
                              ? () =>
                                  unawaited(openInlineImageLink(context, uri))
                              : null,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    if (summary.images.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: CommentInlineImageChip(images: summary.images),
                      ),
                  ],
                )
              : Row(
                  children: [
                    Icon(
                      node.deleted
                          ? Icons.delete_outline
                          : Icons.link_off_rounded,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        node.deleted
                            ? strings.replyChainDeletedComment
                            : strings.replyChainMissingComment,
                        style: muted,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final chainFocus = _resolveChainFocus();
    final visible =
        _cache.replies.values.where((entry) => !_deleted.contains(entry.id));
    final list = _cache.order == DetailOrder.time
        ? sortRepliesByTime(visible)
        : visible.toList();
    final fallback = widget.focusReplyFallback;
    final showFallback = _fallback &&
        fallback != null &&
        !_deleted.contains(fallback.id) &&
        !_cache.replies.containsKey(fallback.id);
    final rows = [if (showFallback) fallback, ...list];
    final count = math.max(_count, rows.length);
    Widget replyAt(int index) {
      final reply = rows[index];
      Widget row = _row(reply);
      if (reply.id == widget.focusReplyId) {
        row = AnimatedContainer(
            key: _focusKey,
            duration: appReduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 280),
            color: _highlight
                ? colors.primary.withValues(alpha: 0.16)
                : Colors.transparent,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (showFallback)
                Padding(
                    padding:
                        const EdgeInsetsDirectional.only(start: 16, top: 6),
                    child: Text(strings.detailFromNotification,
                        style: theme.textTheme.labelSmall)),
              row,
            ]));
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
            root: _root,
            focus: chainFocus,
            loadedReplies: _knownReplies,
            deletedIds: _deleted,
            includeRoot: _cache.rootEntry != null || !widget.rootIsPlaceholder,
          );
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _input,
      builder: (context, value, child) => PopScope(
          canPop: chain == null && value.text.trim().isEmpty,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || !mounted) return;
            if (chain != null) {
              setState(() => _chainFocusId = null);
            } else {
              unawaited(_requestClose(strings));
            }
          },
          child: child!),
      child: Column(children: [
        Padding(
            padding: EdgeInsetsDirectional.only(
                start: chain != null ? 4 : 16, end: 4),
            child: Row(children: [
              if (chain != null)
                IconButton(
                  key: const ValueKey('sub-comment-chain-back'),
                  icon: const Icon(Icons.arrow_back_rounded),
                  tooltip: strings.backToAllReplies,
                  onPressed: () => setState(() => _chainFocusId = null),
                ),
              Expanded(
                  child: Text(
                      chain != null
                          ? strings.replyChainTitle
                          : strings.allRepliesSheetTitle(count),
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600))),
              IconButton(
                  key: const ValueKey('sub-comment-sheet-close'),
                  icon: const Icon(Icons.close_rounded),
                  tooltip: strings.linkDialogClose,
                  onPressed: () => _requestClose(strings)),
            ])),
        Expanded(
            child: PageStorage(
          bucket: _pageStorageBucket,
          child: AppRefreshIndicator(
            onRefresh: _refresh,
            child: AutoPagination(
              enabled: chain == null &&
                  _cache.loaded &&
                  _cache.hasMore &&
                  !_loading &&
                  !_locating &&
                  !_locateExhausted &&
                  _error == null,
              progress: (widget.rootEntry.id, _cache.order, _cache.cursor),
              onLoadMore: () => _load(more: true),
              child: chain != null
                  ? CustomScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      key: ValueKey('sub-comment-chain-${chain.focusId}'),
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverList.builder(
                          itemCount: chain.nodes.length,
                          itemBuilder: (_, index) {
                            final node = chain.nodes[index];
                            Widget item = switch (node) {
                              LoadedReplyChainNode() => Container(
                                  color: node.isFocus
                                      ? colors.primary.withValues(alpha: 0.10)
                                      : null,
                                  child: _row(
                                    node.entry,
                                    root: node.isRoot,
                                    allowViewChain: !node.isFocus,
                                  ),
                                ),
                              MissingReplyChainNode() =>
                                _missingChainNode(context, node, strings),
                            };
                            if (index > 0) {
                              item = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                        start: 31),
                                    child: Container(
                                      width: 2,
                                      height: 10,
                                      color: colors.outlineVariant
                                          .withValues(alpha: 0.6),
                                    ),
                                  ),
                                  item,
                                ],
                              );
                            }
                            return item;
                          },
                        ),
                        SliverSafeArea(
                          top: false,
                          bottom: !_canReply,
                          sliver: SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                              child: Column(
                                children: [
                                  if (chain.hasUnloadedAncestor &&
                                      _cache.hasMore)
                                    TextButton.icon(
                                      key: const ValueKey(
                                          'sub-comment-chain-load-more'),
                                      onPressed: _loading
                                          ? null
                                          : () => _load(more: true),
                                      icon: _loading
                                          ? const SizedBox.square(
                                              dimension: 14,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2),
                                            )
                                          : const Icon(
                                              Icons.unfold_more_rounded,
                                              size: 18),
                                      label: Text(
                                          strings.replyChainLoadMoreContext),
                                    ),
                                  if (_error != null)
                                    TextButton(
                                      onPressed: () => _load(
                                        order: _retryOrder,
                                        more: _retryOrder == null &&
                                            _cache.loaded &&
                                            _cache.hasMore,
                                      ),
                                      child: UiText(Copy.retryLoadingReplies),
                                    ),
                                  const SizedBox(height: 4),
                                  Text(
                                    strings.replyChainFootnote,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (notification.depth == 0 &&
                            notification is ScrollStartNotification &&
                            notification.dragDetails != null) {
                          _locating = false;
                          if (_locateExhausted) {
                            setState(() => _locateExhausted = false);
                          }
                        }
                        return false;
                      },
                      child: CustomScrollView(
                        controller: _allRepliesScroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        key: PageStorageKey<String>(
                            'sub-comment-sheet-${widget.rootEntry.id}'),
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          if (_cache.rootEntry != null ||
                              !widget.rootIsPlaceholder)
                            SliverToBoxAdapter(child: _row(_root, root: true)),
                          SliverToBoxAdapter(
                              child: Column(children: [
                            Container(
                                height: 8,
                                color: colors.surfaceContainerHighest
                                    .withValues(alpha: 0.45)),
                            Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                    16, 4, 8, 4),
                                child: Row(children: [
                                  Expanded(
                                      child: Text(
                                          strings.repliesCountHeader(count),
                                          style: theme.textTheme.labelLarge)),
                                  if (count > 2)
                                    ReplyOrderToggle(
                                        order: _pendingOrder ?? _cache.order,
                                        onChanged: (order) {
                                          if (order ==
                                              (_pendingOrder ?? _cache.order))
                                            return;
                                          _locating = false;
                                          _locateExhausted = false;
                                          unawaited(_load(order: order));
                                        }),
                                ])),
                            if (_pendingOrder != null)
                              const LinearProgressIndicator(minHeight: 2),
                          ])),
                          if (prefix > 0)
                            SliverToBoxAdapter(
                                child: Column(children: [
                              for (var i = 0; i < prefix; i++) replyAt(i)
                            ])),
                          SliverList.builder(
                              itemCount: rows.length - prefix,
                              itemBuilder: (_, index) =>
                                  replyAt(index + prefix)),
                          SliverSafeArea(
                              top: false,
                              bottom: !_canReply,
                              sliver: SliverToBoxAdapter(
                                  child: PaginationFooter(
                                loading: _loading &&
                                    _pendingOrder == null &&
                                    !_silent,
                                hasMore: _cache.hasMore,
                                error: _error,
                                onLoadMore: () {
                                  _locateExhausted = false;
                                  _load(more: true);
                                },
                                onRetry: () => _load(
                                    order: _retryOrder,
                                    more: _retryOrder == null &&
                                        _cache.loaded &&
                                        _cache.hasMore),
                                endLabel: rows.isEmpty
                                    ? Copy.noRepliesAvailable
                                    : Copy.youReAllCaughtUp,
                              ))),
                        ],
                      )),
            ),
          ),
        )),
        if (_canReply) _inputBar(strings),
      ]),
    );
  }
}
