import 'package:material_ui/material_ui.dart';

import '../detail/edit_history.dart';
import '../detail/edit_history_page.dart';
import '../identity/user_name.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../profile/profile_navigation.dart';
import '../reading/cached_image.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import '../ui/app_ui.dart';
import 'card/post_body_text.dart';
import 'card/post_card_actions.dart';
import 'card/post_card_menu.dart';
import 'card/post_card_parts.dart';
import 'feed_actions_settings.dart';
import 'feed_data.dart';
import 'filtered_content.dart';
import 'ip_location_settings.dart';
import 'keyword_filters.dart';
import 'post_embed_cards.dart';
import 'post_snapshot.dart';

export 'card/inline_image_link.dart' show openInlineImageLink;
export 'card/post_body_text.dart' show PostBodyText;
export 'card/post_media_grid.dart' show PostImages;

class PostCard extends StatefulWidget {
  const PostCard(
      {super.key,
      required this.post,
      this.metadataFallback,
      this.onOpen,
      this.onOpenRetweet,
      this.showMetrics = true,
      this.detailLayout = false,
      this.exactTimestamp = false,
      this.showBottomDivider = true,
      this.timelineImages = false,
      this.showFullTextLink = true,
      this.canBookmark = true,
      this.showEditBadge = true,
      this.onNotInterested,
      this.footer,
      this.getJson});
  final Future<Map<String, dynamic>> Function(Uri)? getJson;
  final WeiboPost post;
  final WeiboPost? metadataFallback;
  final Widget? footer;
  final VoidCallback? onOpen;
  final ValueChanged<WeiboPost>? onOpenRetweet;
  final bool showMetrics;
  final bool detailLayout;
  final bool exactTimestamp;
  final bool showBottomDivider;
  final bool timelineImages;
  final bool showFullTextLink;
  final bool canBookmark;
  final bool showEditBadge;

  /// The owning feed supplies this only for a supported post. It submits the
  /// official feedback and hides the post after the server accepts it.
  final Future<void> Function()? onNotInterested;
  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard>
    with PostCardBookmarks, PostCardActions {
  ReadingStore? _audienceStore;
  final _hydratedMediaPosts = <String, WeiboPost>{};
  final _hydratingMediaFutures = <String, Future<WeiboPost?>>{};

  void _ownerChanged() {
    _clearMedia();
    if (widget.post.feedContext != null ||
        widget.metadataFallback?.feedContext != null) {
      setState(() {});
    }
  }

  void _clearMedia() {
    _hydratedMediaPosts.clear();
    _hydratingMediaFutures.clear();
    _resolvedPost = null;
  }

  @override
  Future<WeiboPost?> hydrateTargetMedia(WeiboPost target) async {
    if (!mounted) return null;
    final id = target.id;
    final cached = _hydratedMediaPosts[id];
    if (cached != null && !cached.hasTruncatedMedia) return cached;
    final pending = _hydratingMediaFutures[id];
    if (pending != null) return pending;
    final reader = widget.getJson ?? PostEmbedScope.of(context)?.getJson;
    if (reader == null) return null;
    final store = _audienceStore;
    final owner = store?.owner.value;
    final generation = store?.generation;
    late final Future<WeiboPost?> request;
    Future<WeiboPost?> load() async {
      try {
        final result = await fetchHydratedPostMedia(target, reader);
        if (!mounted ||
            _hydratingMediaFutures[id] != request ||
            owner != store?.owner.value ||
            generation != store?.generation ||
            result == null ||
            result.mediaItems.length <= target.mediaItems.length) {
          return null;
        }
        _hydratedMediaPosts[id] = result;
        _invalidatePost();
        return result;
      } catch (_) {
        return null;
      } finally {
        if (_hydratingMediaFutures[id] == request)
          _hydratingMediaFutures.remove(id);
      }
    }

    request = load();
    return _hydratingMediaFutures[id] = request;
  }

  /// Memoized [post]; null means "recompute on next read".
  WeiboPost? _resolvedPost;

  // Last-seen per-card snapshots. Global notifiers fire for every post; each
  // listener rebuilds only when the entry for *this* card actually changed.
  PostAudience? _seenAudience;
  PostPin? _seenPin;
  PostFavorite? _seenFavorite;
  PostFavorite? _seenRetweetFavorite;
  bool? _seenEditHistory;
  bool? _seenRetweetEditHistory;
  bool? _seenIpLocation;

  @override
  ReadingStore? get audienceStore => _audienceStore;

  @override
  WeiboPost get post => _resolvedPost ??= _resolvePost();

  WeiboPost _resolvePost() {
    final source = widget.post;
    final store = _audienceStore;
    final audience = store?.audiences.value[source.id];
    _seenAudience = audience;
    var value = audience != null &&
            audience.observedAt > (source.visibilityObservedAt ?? 0)
        ? applyPostAudience(source, audience)
        : source;
    final pin = store?.pins.value[value.id];
    _seenPin = store?.pins.value[source.id];
    if (pin != null && pin.observedAt > (value.pinnedObservedAt ?? 0)) {
      value = applyPostPin(value, pin);
    }
    final favorites = store?.favorites.value;
    final favorite = favorites?[value.id];
    _seenFavorite = favorites?[source.id];
    final retweetId = source.retweet?.id;
    _seenRetweetFavorite = retweetId == null ? null : favorites?[retweetId];
    if (favorite != null &&
        favorite.observedAt > (value.favoritedObservedAt ?? 0)) {
      value = applyPostFavorite(value, favorite);
    }
    return applyHydratedMedia(value, _hydratedMediaPosts);
  }

  void _invalidatePost() {
    if (mounted) setState(() => _resolvedPost = null);
  }

  void _audiencesChanged() {
    if (!mounted) return;
    final current = _audienceStore?.audiences.value[widget.post.id];
    if (current == _seenAudience) return;
    _seenAudience = current;
    _invalidatePost();
  }

  void _pinsChanged() {
    if (!mounted) return;
    final current = _audienceStore?.pins.value[widget.post.id];
    if (current == _seenPin) return;
    _seenPin = current;
    _invalidatePost();
  }

  void _favoritesChanged() {
    if (!mounted) return;
    final states = _audienceStore?.favorites.value ?? const {};
    final overridesChanged = pruneBookmarkOverrides(states);
    final ownFavorite = states[widget.post.id];
    final retweetId = widget.post.retweet?.id;
    final retweetFavorite = retweetId == null ? null : states[retweetId];
    final ownChanged = ownFavorite != _seenFavorite;
    final retweetChanged = retweetFavorite != _seenRetweetFavorite;
    if (!ownChanged && !retweetChanged && !overridesChanged) return;
    _seenFavorite = ownFavorite;
    _seenRetweetFavorite = retweetFavorite;
    setState(() {
      if (ownChanged) _resolvedPost = null;
    });
  }

  void _editHistoryChanged() {
    if (!mounted || !widget.showEditBadge) return;
    final history = EditHistoryStore.instance;
    final retweetId = widget.post.retweet?.id;
    final own = history.hasLocalHistory(widget.post.id);
    final quoted = retweetId != null && history.hasLocalHistory(retweetId);
    if (own == _seenEditHistory && quoted == _seenRetweetEditHistory) return;
    _seenEditHistory = own;
    _seenRetweetEditHistory = quoted;
    setState(() {});
  }

  void _ipLocationChanged() {
    if (!mounted) return;
    final enabled = IpLocationSettings.enabled.value;
    if (enabled == _seenIpLocation) return;
    _seenIpLocation = enabled;
    // Only cards that actually show a region line change appearance.
    if (post.region.isNotEmpty) setState(() {});
  }

  void _listenToStore(ReadingStore? store, {required bool add}) {
    if (store == null) return;
    if (add) {
      store.owner.addListener(_ownerChanged);
      store.audiences.addListener(_audiencesChanged);
      store.pins.addListener(_pinsChanged);
      store.favorites.addListener(_favoritesChanged);
    } else {
      store.owner.removeListener(_ownerChanged);
      store.audiences.removeListener(_audiencesChanged);
      store.pins.removeListener(_pinsChanged);
      store.favorites.removeListener(_favoritesChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = ReadingScope.of(context);
    if (identical(store, _audienceStore)) return;
    _listenToStore(_audienceStore, add: false);
    _audienceStore = store;
    _clearMedia();
    clearBookmarkOverrides();
    _listenToStore(store, add: true);
  }

  @override
  void initState() {
    super.initState();
    _syncObservedStates();
    IpLocationSettings.enabled.addListener(_ipLocationChanged);
    EditHistoryStore.instance.addListener(_editHistoryChanged);
  }

  void _syncObservedStates() {
    _seenIpLocation = IpLocationSettings.enabled.value;
    final history = EditHistoryStore.instance;
    final retweetId = widget.post.retweet?.id;
    _seenEditHistory = history.hasLocalHistory(widget.post.id);
    _seenRetweetEditHistory =
        retweetId != null && history.hasLocalHistory(retweetId);
  }

  @override
  void dispose() {
    IpLocationSettings.enabled.removeListener(_ipLocationChanged);
    EditHistoryStore.instance.removeListener(_editHistoryChanged);
    _listenToStore(_audienceStore, add: false);
    super.dispose();
  }

  VoidCallback? get onOpen => widget.onOpen;
  ValueChanged<WeiboPost>? get onOpenRetweet => widget.onOpenRetweet;
  Future<Map<String, dynamic>> Function(Uri)? get getJson => widget.getJson;

  Future<List<EditHistoryEntry>> _fetchEditHistory(String id) async {
    final fetch = getJson;
    if (fetch == null) return const [];
    return fetchWeiboEditHistory(fetch, id);
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.post, widget.post)) {
      _resolvedPost = null;
      if (oldWidget.post.id != widget.post.id) {
        _clearMedia();
        clearBookmarkOverrides();
      } else if (widget.post.favorited != null &&
          widget.post.favorited != oldWidget.post.favorited) {
        removeBookmarkOverride(oldWidget.post.id);
      }
      _syncObservedStates();
      resetPostActions(oldWidget);
    }
  }

  VoidCallback? _authorTap(BuildContext context, WeiboPost post) => profileTap(
        context,
        uid: post.authorUid,
        name: post.author,
        avatar: post.avatarUrl,
        getJson: getJson,
      );

  Widget _postText(WeiboPost post, TextStyle style, VoidCallback? onTap) {
    final body = PostBodyText(
      post: post,
      style: style,
      onOpen: onTap,
      showFullTextLink: !widget.detailLayout && widget.showFullTextLink,
    );
    return widget.detailLayout
        ? FilterableSelection(
            enableTranslation: true, onTap: onTap, child: body)
        : AppLongPressDetector(
            onTap: onTap, onLongPress: longPressOptions(post), child: body);
  }

  Widget _media(WeiboPost value, List<PostMedia> media,
          {required double top}) =>
      postCardMedia(value, media,
          top: top,
          totalCount: value.totalMediaCount,
          loadFullMedia: value.hasTruncatedMedia
              ? () async => (await hydrateTargetMedia(value))?.mediaItems
              : null,
          detailLayout: widget.detailLayout,
          timelineImages: widget.timelineImages,
          getJson: getJson);

  @override
  Widget build(BuildContext context) {
    final isFavorited = favoritedFor(post);
    final openAuthor = _authorTap(context, post);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final (
      :ownMedia,
      :quotedMedia,
      :ownArticle,
      :quotedArticle,
      :ownPoll,
      :quotedPoll,
      :ownLive,
      :quotedLive,
    ) = splitPostCardContent(post);
    final fallback = widget.metadataFallback;
    final pinned = post.pinned ?? fallback?.pinned ?? false;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final scope = postVisibilityScope(strings, post, fallback);
    final editHistory = EditHistoryStore.instance;
    final ownLocalEdit =
        _seenEditHistory = editHistory.hasLocalHistory(post.id);
    final retweetLocalEdit = _seenRetweetEditHistory =
        post.retweet != null && editHistory.hasLocalHistory(post.retweet!.id);
    final showRegion = _seenIpLocation = IpLocationSettings.enabled.value;
    final edited = widget.showEditBadge && (post.editCount > 0 || ownLocalEdit);
    final metadata = [
      if (post.rawTime.isNotEmpty ||
          (widget.exactTimestamp && post.createdAt != null))
        ui(
            context,
            widget.exactTimestamp
                ? formatExactWeiboTime(post.rawTime, parsed: post.createdAt)
                : formatWeiboTime(post.rawTime, parsed: post.createdAt)),
      if (post.rawTime.isNotEmpty && !widget.detailLayout && edited)
        strings.postEdited,
      if (post.source.isNotEmpty) post.source,
      if (post.region.isNotEmpty && showRegion) post.region,
      if (post.rawTime.isEmpty && !widget.detailLayout && edited)
        strings.postEdited,
    ].join(' · ');

    void openEditHistory() {
      Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => EditHistoryPage(
          post: post,
          loadHistory: () => _fetchEditHistory(post.id),
          getJson: getJson,
        ),
      ));
    }

    Widget metadataLine(TextStyle? style) => postMetadataLine(context,
        metadata: metadata,
        style: style,
        showEditedBadge: widget.detailLayout && edited,
        onOpenEditHistory: openEditHistory);
    return FilteredContent(
        identity: post.id,
        match: (filters) => filters.match(post),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: widget.detailLayout || !widget.showBottomDivider
                ? null
                : Border(
                    bottom: BorderSide(
                        color: appCardDividerColor(theme),
                        width: appCardDividerThickness)),
          ),
          child: AppLongPressDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpen,
              onLongPress: longPressOptions(post),
              child: ValueListenableBuilder<bool>(
                  valueListenable: FeedActionsSettings.enabled,
                  builder: (context, actionsEnabled, _) {
                    final showActions = widget.showMetrics && actionsEnabled;
                    final topBadges = buildPostCardTopBadges(context,
                        post: post,
                        fallback: fallback,
                        pinned: pinned,
                        scope: scope,
                        strings: strings,
                        ownerUid: _audienceStore?.owner.value,
                        getJson: getJson);
                    return Padding(
                        padding: EdgeInsets.fromLTRB(
                            appPageGutter,
                            topBadges != null ? 10 : 14,
                            appPageGutter,
                            showActions ? 0 : 14),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (topBadges != null) topBadges,
                              Row(children: [
                                GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: openAuthor,
                                    child: CachedAvatar(
                                        url: post.avatarUrl,
                                        radius: 21,
                                        backgroundColor:
                                            theme.colorScheme.primaryContainer,
                                        child:
                                            postAvatarFallback(context, post))),
                                const SizedBox(width: 12),
                                Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                      GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: openAuthor,
                                          child: UserName(
                                              name: post.author,
                                              identity: post.identity,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 15))),
                                      if (!widget.detailLayout &&
                                          metadata.isNotEmpty)
                                        Padding(
                                            padding:
                                                const EdgeInsets.only(top: 3),
                                            child: metadataLine(TextStyle(
                                                fontSize: 11, color: muted))),
                                    ])),
                                if (isFavorited)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                        start: 8),
                                    child: Tooltip(
                                      message: strings.bookmarked,
                                      child: Icon(
                                        Icons.bookmark,
                                        key: ValueKey(
                                            'post-bookmarked-${post.id}'),
                                        size: 16,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                              ]),
                              if (post.text.isNotEmpty ||
                                  (!widget.detailLayout &&
                                      widget.showFullTextLink &&
                                      post.isLongText))
                                Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: _postText(
                                      post,
                                      widget.detailLayout
                                          ? const TextStyle(
                                              fontSize: 16, height: 1.58)
                                          : const TextStyle(
                                              fontSize: 16, height: 1.5),
                                      onOpen,
                                    )),
                              if (ownArticle case final article?)
                                PostArticleCard(article: article),
                              if (ownPoll case final poll?)
                                PostPollCard(
                                    poll: poll,
                                    postId: post.id,
                                    compact: !widget.detailLayout),
                              if (ownLive case final live?)
                                PostLiveCard(live: live),
                              if (ownMedia.isNotEmpty)
                                _media(post, ownMedia, top: 10),
                              if (post.retweet case final retweet?)
                                AppLongPressDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onLongPress: longPressOptions(retweet),
                                    onTap: onOpenRetweet == null
                                        ? null
                                        : () => onOpenRetweet!(retweet),
                                    child: Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(top: 10),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                          color: theme
                                              .colorScheme.surfaceContainerLow,
                                          border: Border.fromBorderSide(
                                              appSurfaceBorder(
                                                  theme.colorScheme)),
                                          borderRadius: BorderRadius.circular(
                                              appInnerRadius)),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            postRetweetHeader(
                                              this.context,
                                              retweet,
                                              edited: widget.showEditBadge &&
                                                  (retweet.editCount > 0 ||
                                                      retweetLocalEdit),
                                              onAuthorTap: _authorTap(
                                                  this.context, retweet),
                                            ),
                                            if (retweet.text.isNotEmpty ||
                                                (!widget.detailLayout &&
                                                    widget.showFullTextLink &&
                                                    retweet.isLongText)) ...[
                                              const SizedBox(height: 6),
                                              _postText(
                                                retweet,
                                                const TextStyle(
                                                    fontSize: 14, height: 1.5),
                                                onOpenRetweet == null
                                                    ? null
                                                    : () =>
                                                        onOpenRetweet!(retweet),
                                              ),
                                            ],
                                            if (quotedArticle
                                                case final article?)
                                              PostArticleCard(article: article),
                                            if (quotedPoll case final poll?)
                                              PostPollCard(
                                                  poll: poll,
                                                  postId: retweet.id,
                                                  compact:
                                                      !widget.detailLayout),
                                            if (quotedLive case final live?)
                                              PostLiveCard(live: live),
                                            if (quotedMedia.isNotEmpty)
                                              _media(retweet, quotedMedia,
                                                  top: 10),
                                          ]),
                                    )),
                              if (widget.detailLayout &&
                                  (metadata.isNotEmpty || edited))
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: metadataLine(theme.textTheme.bodySmall
                                      ?.copyWith(color: muted)),
                                ),
                              if (showActions) buildPostActions(context),
                              if (widget.footer case final footer?) footer,
                            ]));
                  })),
        ));
  }
}
