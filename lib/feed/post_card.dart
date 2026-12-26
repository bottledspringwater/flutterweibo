import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;

import 'package:clock/clock.dart';

import '../sharing/share_content.dart';
import '../sharing/share_menu.dart';
import '../identity/user_name.dart';
import 'media_viewer_surface.dart';
import '../reading/cached_image.dart';
import 'keyword_filters.dart';
import 'filtered_content.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import '../l10n/ui_text.dart';
import '../l10n/app_localizations.dart';
import '../detail/action_composer.dart';
import '../detail/edit_history.dart';
import '../detail/edit_history_page.dart';
import '../detail/post_action_button.dart';
import '../detail/post_actions.dart';
import '../detail/post_detail_api.dart';
import '../emoji/emoji_text.dart';
import '../emoji/safe_emoji_text.dart';
import '../profile/profile_navigation.dart';
import '../session/weibo_site.dart';
import '../ui/app_theme_data.dart'
    show appCardDividerColor, appCardDividerThickness, appInputRadius;
import 'package:material_ui/material_ui.dart';
import 'batch_media_saver.dart';
import 'feed_data.dart';
import 'saved_image_tracker.dart';
import 'feed_actions_settings.dart';
import 'ip_location_settings.dart';
import 'post_snapshot.dart';
import 'timeline_image_settings.dart';
import 'image_viewer.dart';
import 'floating_video_overlay.dart';
import 'live_photo_indicator.dart';
import 'post_videos.dart';
import 'post_embed_cards.dart';
import '../ui/app_ui.dart';

enum _FeedCardAction { notInterested, bookmark, saveAllImages, share, block }

class PostCard extends StatefulWidget {
  const PostCard(
      {super.key,
      required this.post,
      this.metadataFallback,
      this.onOpen,
      this.onOpenRetweet,
      this.showMetrics = true,
      this.detailLayout = false,
      this.showBottomDivider = true,
      this.timelineImages = false,
      this.showFullTextLink = false,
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

final _fullTextSuffix = RegExp(r'(?:查看|展开)?全文$');
final _fullTextBoundary = RegExp(r'[.。…\s]$');

RegExpMatch? _fullTextMarker(WeiboPost post) {
  final match = _fullTextSuffix.firstMatch(post.text.trimRight());
  if (match == null ||
      post.isLongText ||
      match.start == 0 ||
      match[0] != '全文' ||
      _fullTextBoundary.hasMatch(post.text.substring(0, match.start))) {
    return match;
  }
  return null;
}

Future<void> openInlineImageLink(
  BuildContext context,
  Uri uri, {
  bool Function()? stillActive,
}) async {
  final route = ModalRoute.of(context);
  PostImage? resolvedImage = _directInlinePostImage(uri);
  if (resolvedImage == null) {
    final unwrapped = unwrapWeiboInlineRedirectUrl(uri.toString());
    final initial = unwrapped != null ? (Uri.tryParse(unwrapped) ?? uri) : uri;
    resolvedImage = _directInlinePostImage(initial);
    if (resolvedImage == null &&
        (initial.host == 't.cn' || isPostImageLink(initial))) {
      resolvedImage = await _resolveImageLinkRedirect(initial);
    } else if (resolvedImage == null) {
      final url = initial.toString();
      resolvedImage =
          PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback();
    }
  }
  if (!context.mounted ||
      route?.isCurrent == false ||
      stillActive?.call() == false) {
    return;
  }
  if (resolvedImage == null) {
    final embed = PostEmbedScope.of(context);
    if (embed != null) {
      embed.onOpenWeb(context, uri);
    } else {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(context, strings.imageFailedToLoadTapToRetry,
          tone: AppToastTone.error);
    }
    return;
  }
  final image = resolvedImage;
  unawaited(Navigator.of(context).push(MediaViewerRoute<void>(
    builder: (_) => ImageViewer(
      images: [image],
      initialIndex: 0,
    ),
  )));
}

PostImage? _directInlinePostImage(Uri uri) {
  final unwrapped = unwrapWeiboInlineRedirectUrl(uri.toString());
  final target = unwrapped != null ? (Uri.tryParse(unwrapped) ?? uri) : uri;
  if (isPostImageUrl(target) && target.host != 't.cn') {
    final url = target.toString();
    return PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback();
  }
  final picId = extractWeiboPicIdFromUri(target);
  if (picId != null) {
    return weiboImageFromPicId(picId);
  }
  return null;
}

bool _isAllowedInlineRedirectHost(Uri uri) {
  if (uri.hasPort) return false;
  final host = uri.host.toLowerCase();
  return host == 't.cn' ||
      host == 'weibo.cn' ||
      host.endsWith('.weibo.cn') ||
      host == 'weibo.com' ||
      host.endsWith('.weibo.com');
}

Future<String> _readInlineHtmlSnippet(HttpClientResponse response) async {
  final builder = BytesBuilder(copy: false);
  final completer = Completer<void>();
  late StreamSubscription<List<int>> sub;
  sub = response.listen(
    (chunk) {
      if (builder.length < 65536) {
        builder.add(chunk);
      }
      if (builder.length >= 65536) {
        unawaited(sub.cancel().then<void>((_) {}, onError: (_) {}));
        if (!completer.isCompleted) completer.complete();
      }
    },
    onDone: () {
      if (!completer.isCompleted) completer.complete();
    },
    onError: (_) {
      if (!completer.isCompleted) completer.complete();
    },
    cancelOnError: true,
  );
  await completer.future.timeout(
    const Duration(seconds: 4),
    onTimeout: () =>
        unawaited(sub.cancel().then<void>((_) {}, onError: (_) {})),
  );
  return utf8.decode(builder.takeBytes(), allowMalformed: true);
}

({PostImage? image, Uri? nextUri}) _extractImageOrRedirectFromHtml(
  String body,
  Uri baseUri,
) {
  // 1. Check meta/JS redirects (often used by t.cn / sinaurl interstitials).
  final metaRefresh = RegExp(
    r'''<meta[^>]+http-equiv=["']?refresh["']?[^>]+content=["'][^"']*url=([^"'\s>]+)''',
    caseSensitive: false,
  ).firstMatch(body);
  final jsRedirect = RegExp(
    r'''(?:location\.replace|window\.location(?:\.href)?\s*=|location\.href\s*=)\s*\(?\s*["']([^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(body);
  for (final raw in [metaRefresh?.group(1), jsRedirect?.group(1)]) {
    if (raw == null || raw.isEmpty) continue;
    final cleaned = raw.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
    final resolved = baseUri.resolve(cleaned);
    if (webUrl(resolved.toString()) == null) continue;
    final direct = _directInlinePostImage(resolved);
    if (direct != null) return (image: direct, nextUri: null);
    if (_isAllowedInlineRedirectHost(resolved)) {
      return (image: null, nextUri: resolved);
    }
  }

  // 2. Check og:image / sinaimg.cn image assets in HTML (skipping icons/avatars).
  final ogImage = RegExp(
    r'''<meta[^>]+(?:property|name)=["']og:image["'][^>]+content=["']([^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(body);
  if (ogImage != null) {
    final candidate = imageUrl(ogImage.group(1)?.replaceAll('&amp;', '&'));
    if (candidate != null && !_isUiAssetImageUrl(candidate)) {
      return (
        image: PostImage(thumbnailUrl: candidate, fullUrl: candidate)
            .withLargeFallback(),
        nextUri: null,
      );
    }
  }

  final sinaImgMatches = RegExp(
    r'''(?:https?:)?//(?:wx|ww|ss|n)[0-9]*\.sinaimg\.cn/(?:large|mw2000|mw1024|mw690|bmiddle|orj360|orj480|wap720|wap360)/[A-Za-z0-9_.-]+(?:\.(?:jpg|jpeg|png|gif|webp))?''',
    caseSensitive: false,
  ).allMatches(body.replaceAll(r'\/', '/'));
  for (final m in sinaImgMatches) {
    final candidate = imageUrl(m[0]);
    if (candidate != null && !_isUiAssetImageUrl(candidate)) {
      return (
        image: PostImage(thumbnailUrl: candidate, fullUrl: candidate)
            .withLargeFallback(),
        nextUri: null,
      );
    }
  }

  // 3. Check embedded pic_id / pid in JSON blobs on photo.weibo.com pages.
  final picIdMatch = RegExp(
    r'''["'](?:pic_id|pid)["']\s*:\s*["']([A-Za-z0-9]{20,64})["']''',
  ).firstMatch(body);
  if (picIdMatch != null) {
    final direct = weiboImageFromPicId(picIdMatch.group(1)!);
    if (direct != null) return (image: direct, nextUri: null);
  }
  return (image: null, nextUri: null);
}

bool _isUiAssetImageUrl(String url) {
  final lower = url.toLowerCase();
  return lower.contains('avatar') ||
      lower.contains('favicon') ||
      lower.contains('emoticon') ||
      lower.contains('/face/') ||
      lower.contains('/default_') ||
      lower.contains('timeline_card_small');
}

Future<PostImage?> _resolveImageLinkRedirect(Uri uri) async {
  const timeout = Duration(seconds: 8);
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    var current = uri.replace(scheme: 'https');
    final seen = <Uri>{};
    for (var hop = 0; hop < 5; hop++) {
      final direct = _directInlinePostImage(current);
      if (direct != null) return direct;
      if (!seen.add(current)) return null;
      final request = await client.getUrl(current).timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.refererHeader, 'https://m.weibo.cn/');
      request.headers
          .set(HttpHeaders.userAgentHeader, WeiboSite.mobileUserAgent);
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      final response = await request.close().timeout(timeout);
      Future<void> discard() =>
          response.listen((_) {}).cancel().then<void>((_) {}, onError: (_) {});
      if (response.statusCode == HttpStatus.ok) {
        if (response.headers.contentType?.primaryType == 'image') {
          unawaited(discard());
          final url = current.toString();
          return PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback();
        }
        final subtype = response.headers.contentType?.subType.toLowerCase();
        if (subtype == null || subtype == 'html' || subtype == 'plain') {
          final body = await _readInlineHtmlSnippet(response);
          final extracted = _extractImageOrRedirectFromHtml(body, current);
          if (extracted.image != null) return extracted.image;
          if (extracted.nextUri != null) {
            current = extracted.nextUri!.replace(scheme: 'https');
            continue;
          }
          return null;
        }
        unawaited(discard());
        return null;
      }
      const redirects = {301, 302, 303, 307, 308};
      if (!redirects.contains(response.statusCode)) {
        unawaited(discard());
        return null;
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      unawaited(discard());
      if (location == null) return null;
      final resolvedNext = current.resolve(location);
      if (webUrl(resolvedNext.toString()) == null) return null;
      final unwrapped = unwrapWeiboInlineRedirectUrl(resolvedNext.toString());
      final next = unwrapped != null
          ? (Uri.tryParse(unwrapped) ?? resolvedNext)
          : resolvedNext;
      final directNext = _directInlinePostImage(next);
      if (directNext != null) return directNext;
      if (!_isAllowedInlineRedirectHost(next)) return null;
      current = next.replace(scheme: 'https');
    }
  } on Exception {
    return null;
  } finally {
    client.close(force: true);
  }
  return null;
}

class PostBodyText extends StatefulWidget {
  const PostBodyText({
    super.key,
    required this.post,
    this.style,
    this.onOpen,
    this.showFullTextLink = false,
  });

  final bool showFullTextLink;

  final WeiboPost post;
  final TextStyle? style;
  final VoidCallback? onOpen;

  @override
  State<PostBodyText> createState() => _PostBodyTextState();
}

class _PostBodyTextState extends State<PostBodyText> {
  bool _resolvingImage = false;

  Future<void> _openImage(Uri uri) async {
    if (_resolvingImage) return;
    final postId = widget.post.id;
    _resolvingImage = true;
    try {
      await openInlineImageLink(
        context,
        uri,
        stillActive: () => widget.post.id == postId,
      );
    } finally {
      _resolvingImage = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final embed = post.shortLinks.isEmpty ? null : PostEmbedScope.of(context);
    final marker = _fullTextMarker(post);
    var displayText = post.text;
    ({int start, int end, VoidCallback? onTap})? trailing;
    if (marker != null) {
      trailing = (start: marker.start, end: marker.end, onTap: widget.onOpen);
    } else if (widget.showFullTextLink && post.isLongText) {
      final label = ui(context, Copy.viewFullText);
      final base = post.text.trimRight();
      if (base.isEmpty) {
        displayText = label;
        trailing = (start: 0, end: label.length, onTap: widget.onOpen);
      } else {
        final hasEllipsis = base.endsWith('…') || base.endsWith('...');
        final isZh = Localizations.maybeLocaleOf(context)?.languageCode == 'zh' ||
            label == '查看全文';
        final prefix = hasEllipsis ? (isZh ? '' : ' ') : (isZh ? '……' : '… ');
        displayText = '$base$prefix$label';
        final start = base.length + prefix.length;
        trailing = (start: start, end: displayText.length, onTap: widget.onOpen);
      }
    }
    return EmojiText(
      displayText,
      observed: post.emojiImages,
      mentions: post.mentionLinks,
      webLinks: post.shortLinks,
      superTopicLinks: post.superTopicLinks,
      onOpenWeb: embed == null ? null : (uri) => embed.onOpenWeb(context, uri),
      imageLinkAction: (label, uri) =>
          label == postImageLinkLabel && isPostImageLink(uri)
              ? () => unawaited(_openImage(uri))
              : null,
      trailingAction: trailing,
      style: widget.style,
    );
  }
}

class _PostCardState extends State<PostCard> {
  static final _validPostId = RegExp(r'^[1-9]\d*$');
  ReadingStore? _audienceStore;
  WeiboPost get post {
    final audience = _audienceStore?.audiences.value[widget.post.id];
    var value = audience != null &&
            audience.observedAt > (widget.post.visibilityObservedAt ?? 0)
        ? applyPostAudience(widget.post, audience)
        : widget.post;
    final pin = _audienceStore?.pins.value[value.id];
    if (pin != null && pin.observedAt > (value.pinnedObservedAt ?? 0)) {
      value = applyPostPin(value, pin);
    }
    final favorite = _audienceStore?.favorites.value[value.id];
    if (favorite != null &&
        favorite.observedAt > (value.favoritedObservedAt ?? 0)) {
      value = applyPostFavorite(value, favorite);
    }
    return value;
  }

  void _audienceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = ReadingScope.of(context);
    if (identical(store, _audienceStore)) return;
    _audienceStore?.audiences.removeListener(_audienceChanged);
    _audienceStore?.pins.removeListener(_audienceChanged);
    _audienceStore?.favorites.removeListener(_favoritesChanged);
    _audienceStore = store;
    _bookmarkOverrides.clear();
    store?.audiences.addListener(_audienceChanged);
    store?.pins.addListener(_audienceChanged);
    store?.favorites.addListener(_favoritesChanged);
  }

  @override
  void initState() {
    super.initState();
    IpLocationSettings.enabled.addListener(_audienceChanged);
    EditHistoryStore.instance.addListener(_audienceChanged);
  }

  @override
  void dispose() {
    IpLocationSettings.enabled.removeListener(_audienceChanged);
    EditHistoryStore.instance.removeListener(_audienceChanged);
    _audienceStore?.audiences.removeListener(_audienceChanged);
    _audienceStore?.pins.removeListener(_audienceChanged);
    _audienceStore?.favorites.removeListener(_favoritesChanged);
    super.dispose();
  }

  VoidCallback? get onOpen => widget.onOpen;
  ValueChanged<WeiboPost>? get onOpenRetweet => widget.onOpenRetweet;
  Future<Map<String, dynamic>> Function(Uri)? get getJson => widget.getJson;
  bool _busy = false;
  bool _menuOpen = false;
  (PostActionsApi?, int?)? _bookmarkSession;
  final _bookmarkOverrides = <String, bool>{};
  bool? _liked;
  DateTime? _likedAt;
  int? _likes;
  int _commentsAdded = 0;
  int _repostsAdded = 0;

  Future<List<EditHistoryEntry>> _fetchEditHistory(String id) async {
    final fetch = getJson;
    if (fetch == null) return const [];
    return fetchWeiboEditHistory(fetch, id);
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.post, widget.post)) {
      _liked = null;
      if (oldWidget.post.id != widget.post.id) {
        _likedAt = null;
        _bookmarkOverrides.clear();
      } else if (widget.post.favorited != null &&
          widget.post.favorited != oldWidget.post.favorited) {
        _bookmarkOverrides.remove(oldWidget.post.id);
      }
      _likes = null;
      _commentsAdded = 0;
      _repostsAdded = 0;
    }
  }

  void _favoritesChanged() {
    if (!mounted) return;
    final states = _audienceStore?.favorites.value ?? const {};
    setState(() {
      if (states.isEmpty) {
        _bookmarkOverrides.clear();
      } else {
        _bookmarkOverrides.removeWhere((id, value) {
          final state = states[id];
          return state != null && state.favorited != value;
        });
      }
    });
  }

  bool _favoritedFor(WeiboPost target) {
    if (_bookmarkOverrides[target.id] case final override?) return override;
    final favorite = _audienceStore?.favorites.value[target.id];
    if (favorite != null &&
        favorite.observedAt > (target.favoritedObservedAt ?? 0)) {
      return favorite.favorited;
    }
    return target.favorited ??
        (target.id == widget.post.id
            ? widget.metadataFallback?.favorited
            : null) ??
        false;
  }

  void _recordFavorite(String id, bool favorited) {
    setState(() => _bookmarkOverrides[id] = favorited);
    if (_audienceStore?.owner.value case final uid?) {
      _audienceStore!.recordFavorite(uid, id, favorited);
    }
  }

  Future<void> _act(PostActionsApi api, PostAction action) async {
    if (_busy) return;
    final id = post.id;
    final generation = api.generation?.call();
    bool current() =>
        mounted && post.id == id && api.generation?.call() == generation;
    setState(() => _busy = true);
    try {
      if (action == PostAction.like) {
        final liked = _liked ?? post.liked;
        final count = _likes ?? post.likes;
        if (!current()) return;
        // If neither desktop nor mobile returned an explicit like flag,
        // treat the displayed unliked button as false: `/api/attitudes/create`
        // is idempotent on Weibo, so it will never accidentally unlike a post.
        final target = !(liked ?? false);
        await api.setLiked(id, target);
        if (current()) {
          setState(() {
            _liked = target;
            _likes = (count + (target ? 1 : -1)).clamp(0, count + 1);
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
        }
        return;
      }

      final repost = action == PostAction.repost;
      var effectivePost = post;
      if (repost &&
          getJson != null &&
          (post.canRepost == null ||
              (post.retweet != null && post.isLongText))) {
        final detail = await PostDetailApi(getJson: getJson!).fetchPost(id);
        if (!current()) return;
        if (detail.canRepost == false) {
          throw const FeedException(Copy.repostingIsUnavailableForThisPost2);
        }
        effectivePost = detail.post;
      }
      if (!current()) return;
      final sent = await openInteractionComposer(
        context,
        actions: api,
        title: action.label,
        target:
            DraftTarget(postId: id, quote: ComposerQuote.post(effectivePost)),
        quoteBelow: repost,
        allowEmpty: repost,
        initialText: repost ? repostChainPrefix(effectivePost) : '',
        cursorAtStart: repost && effectivePost.retweet != null,
        offerLongPressGuard: true,
        sendWithPhotoOptions: (text, photo, originalPhotos) {
          if (!current()) {
            throw const FeedException(
                Copy.yourLoginHasChangedReopenTheComposer2);
          }
          return repost
              ? api.repost(id, text,
                  photo: photo, originalPhotos: originalPhotos)
              : api.comment(id, text,
                  photo: photo, originalPhotos: originalPhotos);
        },
      );
      if (sent == true && current()) {
        setState(() {
          if (repost) {
            _repostsAdded++;
          } else {
            _commentsAdded++;
          }
        });
        showAppToast(
            context, ui(context, repost ? Copy.reposted : Copy.commentSent),
            tone: AppToastTone.success);
      }
    } catch (error) {
      if (current()) {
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _actions(BuildContext context) {
    final api = PostActions.maybeOf(context);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    Widget row(bool longPressActions) {
      VoidCallback? press(PostAction action) =>
          api == null || _busy || !_validPostId.hasMatch(post.id)
              ? null
              : () => _act(api, action);
      void showLongPressHint() =>
          showAppToast(context, strings.longPressToRepostAndCommentHint);
      return Row(
        children: [
          Expanded(
            child: PostActionButton(
              action: PostAction.repost,
              count: post.reposts + _repostsAdded,
              longPress: longPressActions,
              onShortTap: longPressActions ? showLongPressHint : null,
              onPressed:
                  post.canRepost == false ? null : press(PostAction.repost),
            ),
          ),
          Expanded(
            child: PostActionButton(
              action: PostAction.comment,
              count: post.comments + _commentsAdded,
              longPress: longPressActions,
              onShortTap: longPressActions ? showLongPressHint : null,
              onPressed: press(PostAction.comment),
            ),
          ),
          Expanded(
            child: PostActionButton(
              action: PostAction.like,
              count: _likes ?? post.likes,
              liked: _liked ?? post.liked ?? false,
              label: (_liked ?? post.liked) == true ? null : Copy.likes,
              longPress: longPressActions,
              onShortTap: longPressActions ? showLongPressHint : null,
              onPressed: press(PostAction.like),
            ),
          ),
          if (widget.detailLayout)
            ShareButton(
              getJson: getJson,
              content: ShareContent.validId(post.id)
                  ? ShareContent.post(post)
                  : null,
            ),
        ],
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: FeedActionsSettings.longPressActions,
      builder: (_, longPressActions, __) => row(longPressActions),
    );
  }

  VoidCallback? _authorTap(BuildContext context, WeiboPost post) => profileTap(
        context,
        uid: post.authorUid,
        name: post.author,
        avatar: post.avatarUrl,
        getJson: getJson,
      );

  VoidCallback? _longPressOptions(WeiboPost post) {
    if (widget.detailLayout || !ShareContent.validId(post.id)) return null;
    return () => unawaited(_showCardMenu(post));
  }

  Future<void> _showCardMenu(WeiboPost target) async {
    if (_menuOpen) return;
    _menuOpen = true;
    try {
      final cardId = post.id;
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('zh'));
      final api = PostActions.maybeOf(context);
      final generation = api?.generation?.call();
      final desktopGeneration = api?.desktopGeneration?.call();
      final store = _audienceStore;
      final owner = store?.owner.value;
      final storeGeneration = store?.generation;
      final bookmarkSession = (api, generation);
      if (_bookmarkSession != bookmarkSession) {
        _bookmarkSession = bookmarkSession;
        _bookmarkOverrides.clear();
      }
      final filters = KeywordFilterScope.of(context);
      final favorited = _favoritedFor(target);
      final targetImages = collectPostOriginalImages(target);
      final onNotInterested =
          target.id == cardId ? widget.onNotInterested : null;

      unawaited(AppHaptics.medium(context));
      final choice = await showAppActionSheet<_FeedCardAction>(
        context,
        actions: [
          if (onNotInterested != null)
            AppSheetAction(
              value: _FeedCardAction.notInterested,
              label: strings.feedNotInterested,
              icon: Icons.thumb_down_outlined,
            ),
          AppSheetAction(
            value: _FeedCardAction.bookmark,
            hapticOnSelect: false,
            label: favorited ? strings.removeBookmark : strings.bookmark,
            icon: favorited ? Icons.bookmark : Icons.bookmark_border,
            highlighted: favorited,
            enabled: api != null && widget.canBookmark,
          ),
          if (targetImages.length >= 2)
            AppSheetAction(
              value: _FeedCardAction.saveAllImages,
              label: strings.mediaSaveAllOriginalsCount(targetImages.length),
              icon: Icons.collections_outlined,
            ),
          AppSheetAction(
            value: _FeedCardAction.share,
            label: strings.share,
            icon: Icons.ios_share_outlined,
          ),
          AppSheetAction(
            value: _FeedCardAction.block,
            label: strings.feedBlock,
            icon: Icons.block_outlined,
            enabled: filters != null,
          ),
        ],
      );
      bool current() =>
          mounted && post.id == cardId && api?.generation?.call() == generation;
      if (choice == null || !current()) return;
      switch (choice) {
        case _FeedCardAction.notInterested:
          final submit = widget.onNotInterested;
          if (submit == null) return;
          final toastContext = Navigator.of(context).context;
          try {
            await submit();
            if (toastContext.mounted && api?.generation?.call() == generation) {
              showAppToast(toastContext, strings.feedNotInterestedSaved,
                  tone: AppToastTone.success);
            }
          } catch (_) {
            if (current()) {
              showAppToast(context,
                  ui(context, Copy.actionFailedCheckTheResultBeforeTrying),
                  tone: AppToastTone.error);
            }
          }
        case _FeedCardAction.bookmark:
          bool bookmarkCurrent() =>
              current() &&
              identical(_audienceStore, store) &&
              store?.owner.value == owner &&
              store?.generation == storeGeneration &&
              api?.desktopGeneration?.call() == desktopGeneration;
          if (!widget.canBookmark || !bookmarkCurrent()) return;
          try {
            unawaited(AppHaptics.light(context));
            await api!.setFavorited(target.id, !favorited);
            if (bookmarkCurrent()) {
              _recordFavorite(target.id, !favorited);
              showAppToast(
                context,
                favorited ? strings.bookmarkRemoved : strings.bookmarked,
                tone: AppToastTone.success,
              );
            }
          } catch (error) {
            if (bookmarkCurrent()) {
              if (inferredFavoriteStateFromError(error) case final inferred?) {
                _recordFavorite(target.id, inferred);
              }
              showAppToast(
                context,
                error is FeedException
                    ? ui(context, error.displayMessage)
                    : strings.unableToUpdateBookmarkTryAgain,
                tone: AppToastTone.error,
              );
            }
          }
        case _FeedCardAction.saveAllImages:
          await saveAllOriginalImages(context, targetImages);
        case _FeedCardAction.share:
          await showShareMenu(context, ShareContent.post(target),
              getJson: getJson);
        case _FeedCardAction.block:
          await showPostBlockMenu(context, filters!, target);
      }
    } finally {
      _menuOpen = false;
    }
  }

  Widget _postText(WeiboPost post, TextStyle style, VoidCallback? onTap) {
    final body = AppLongPressDetector(
      onTap: onTap,
      onLongPress: _longPressOptions(post),
      child: PostBodyText(
        post: post,
        style: style,
        onOpen: onTap,
        showFullTextLink: !widget.detailLayout && widget.showFullTextLink,
      ),
    );
    return widget.detailLayout
        ? FilterableSelection(enableTranslation: true, child: body)
        : body;
  }

  Widget _postLabel(IconData icon, String label) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 4),
      Text(label, style: theme.textTheme.labelSmall?.copyWith(color: color)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final isFavorited = _favoritedFor(post);
    final openAuthor = _authorTap(context, post);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final quotedMedia = [...?post.retweet?.mediaItems];
    final ownMedia = <PostMedia>[];
    for (final item in post.mediaItems) {
      if (!post.hasStructuredMedia && item is PostMediaVideo) {
        final match = quotedMedia.indexWhere((quoted) =>
            quoted is PostMediaVideo && item.video.matches(quoted.video));
        if (match >= 0) {
          final quoted = quotedMedia[match] as PostMediaVideo;
          quotedMedia[match] =
              PostMediaVideo(quoted.video.withFallback(item.video));
          continue;
        }
      }
      ownMedia.add(item);
    }
    var ownArticle = post.article;
    var quotedArticle = post.retweet?.article;
    if (ownArticle != null &&
        quotedArticle != null &&
        ownArticle.matches(quotedArticle)) {
      quotedArticle = quotedArticle.withFallback(ownArticle);
      ownArticle = null;
    }
    var ownPoll = post.poll;
    var quotedPoll = post.retweet?.poll;
    if (ownPoll != null && quotedPoll != null && ownPoll.matches(quotedPoll)) {
      quotedPoll = quotedPoll.withFallback(ownPoll);
      ownPoll = null;
    }
    var ownLive = post.live;
    var quotedLive = post.retweet?.live;
    if (ownLive != null && quotedLive != null && ownLive.matches(quotedLive)) {
      quotedLive = quotedLive.withFallback(ownLive);
      ownLive = null;
    }
    final fallback = widget.metadataFallback;
    final pinned = post.pinned ?? fallback?.pinned ?? false;
    final visibility = post.visibilityType ?? fallback?.visibilityType;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final scope = switch (visibility) {
      0 => null,
      1 => strings.postVisibilityOnlyMe,
      6 => strings.postVisibilityFriendsOnly,
      9 => strings.postVisibilityPaidMembersOnly,
      10 => strings.postVisibilityFollowersOnly,
      _ => post.visibilityLabel ??
          (post.visibilityType == null ? fallback?.visibilityLabel : null),
    };
    final edited = widget.showEditBadge &&
        (post.editCount > 0 ||
            EditHistoryStore.instance.hasLocalHistory(post.id));
    final metadata = [
      if (post.rawTime.isNotEmpty) ...[
        ui(context, formatWeiboTime(post.rawTime, parsed: post.createdAt)),
        if (!widget.detailLayout && edited) strings.postEdited,
      ],
      if (post.source.isNotEmpty) post.source,
      if (post.region.isNotEmpty && IpLocationSettings.enabled.value)
        post.region,
      if (post.rawTime.isEmpty && !widget.detailLayout && edited)
        strings.postEdited,
    ].join(' · ');

    Widget retweetHeader(WeiboPost retweet) {
      final retweetEdited = widget.showEditBadge &&
          (retweet.editCount > 0 ||
              EditHistoryStore.instance.hasLocalHistory(retweet.id));
      final author = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _authorTap(context, retweet),
        child: UserName(
          name: '@${retweet.author}',
          identity: retweet.identity,
          style: TextStyle(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
              fontSize: 13),
        ),
      );
      if (!retweetEdited) return author;
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 2,
        children: [
          author,
          SafeEmojiText(
            [
              if (retweet.rawTime.isNotEmpty)
                ui(context,
                    formatWeiboTime(retweet.rawTime, parsed: retweet.createdAt)),
              strings.postEdited,
            ].join(' · '),
            style: TextStyle(fontSize: 11, color: muted),
          ),
        ],
      );
    }

    void openEditHistory() {
      Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => EditHistoryPage(
          post: post,
          loadHistory: () => _fetchEditHistory(post.id),
          getJson: getJson,
        ),
      ));
    }

    Widget metadataLine(TextStyle? style) => Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 2,
          children: [
            if (metadata.isNotEmpty)
              SafeEmojiText(
                metadata,
                style: style,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            if (widget.detailLayout && edited)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: openEditHistory,
                child: Text(
                  strings.postEdited,
                  key: const ValueKey('detail-post-edited-badge'),
                  style: (style ?? const TextStyle(fontSize: 11)).copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        );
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
              onLongPress: _longPressOptions(post),
              child: ValueListenableBuilder<bool>(
                  valueListenable: FeedActionsSettings.enabled,
                  builder: (context, actionsEnabled, _) {
                    final showActions = widget.showMetrics && actionsEnabled;
                    return Padding(
                        padding: EdgeInsets.fromLTRB(
                            16, 14, 16, showActions ? 0 : 14),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (pinned || scope != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Wrap(
                                    spacing: 12,
                                    runSpacing: 4,
                                    children: [
                                      if (pinned)
                                        _postLabel(Icons.push_pin_outlined,
                                            strings.postPinned),
                                      if (scope != null)
                                        _postLabel(Icons.lock_outline, scope),
                                    ],
                                  ),
                                ),
                              Row(children: [
                                GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: openAuthor,
                                    child: CachedAvatar(
                                        url: post.avatarUrl,
                                        radius: 21,
                                        backgroundColor:
                                            theme.colorScheme.primaryContainer,
                                        child: _avatarFallback(context))),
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
                                  (widget.showFullTextLink && post.isLongText))
                                Padding(
                                    padding: const EdgeInsets.only(top: 14),
                                    child: _postText(
                                      post,
                                      const TextStyle(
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
                                _postMedia(post, ownMedia, top: 12),
                              if (post.retweet case final retweet?)
                                AppLongPressDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onLongPress: _longPressOptions(retweet),
                                    onTap: onOpenRetweet == null
                                        ? null
                                        : () => onOpenRetweet!(retweet),
                                    child: Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(top: 12),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                          color: theme
                                              .colorScheme.surfaceContainerLow,
                                          border: Border.fromBorderSide(
                                              appSurfaceBorder(
                                                  theme.colorScheme)),
                                          borderRadius: BorderRadius.circular(
                                              appInputRadius)),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            retweetHeader(retweet),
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
                                              _postMedia(retweet, quotedMedia,
                                                  top: 10),
                                          ]),
                                    )),
                              if (widget.detailLayout &&
                                  (metadata.isNotEmpty || edited))
                                Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: metadataLine(theme.textTheme.bodySmall
                                      ?.copyWith(color: muted)),
                                ),
                              if (showActions) _actions(context),
                              if (widget.footer case final footer?) footer,
                            ]));
                  })),
        ));
  }

  Widget _postMedia(WeiboPost value, List<PostMedia> media,
      {required double top}) {
    if (media case [PostMediaVideo(:final video)]) {
      return PostVideos(
          top: top, videos: [video], postId: value.id, getJson: getJson);
    }
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: media.any((item) => item is PostMediaVideo)
          ? _PostMediaGrid(
              media: media,
              detailLayout: widget.detailLayout,
              timelineImages: widget.timelineImages,
              refresh: getJson == null
                  ? null
                  : (video) => refreshPostVideo(getJson!, value.id, video),
            )
          : PostImages(
              images: [
                for (final PostMediaImage(:image)
                    in media.whereType<PostMediaImage>())
                  image
              ],
              detailLayout: widget.detailLayout,
              timelineImages: widget.timelineImages,
            ),
    );
  }

  Widget _avatarFallback(BuildContext context) => SafeEmojiText(
      post.author.isEmpty ? ui(context, Copy.w) : post.author.characters.first,
      style:
          TextStyle(color: Theme.of(context).colorScheme.onPrimaryContainer));
}

class PostImages extends StatelessWidget {
  const PostImages(
      {super.key,
      required this.images,
      this.detailLayout = false,
      this.squarePreview = false,
      this.timelineImages = false});
  final List<PostImage> images;
  final bool detailLayout;
  final bool squarePreview;
  final bool timelineImages;

  @override
  Widget build(BuildContext context) => _PostMediaGrid(
        media: [for (final image in images) PostMediaImage(image)],
        images: images,
        detailLayout: detailLayout,
        squarePreview: squarePreview,
        timelineImages: timelineImages,
      );
}

class _PostMediaGrid extends StatefulWidget {
  const _PostMediaGrid({
    required this.media,
    this.images,
    this.detailLayout = false,
    this.squarePreview = false,
    this.timelineImages = false,
    this.refresh,
  });

  final List<PostMedia> media;
  final List<PostImage>? images;
  final bool detailLayout, squarePreview, timelineImages;
  final Future<PostVideo?> Function(PostVideo)? refresh;

  @override
  State<_PostMediaGrid> createState() => _PostMediaGridState();
}

class _PostMediaGridState extends State<_PostMediaGrid> {
  final _failedCells = <int>{};
  final _cellRetryGenerations = <int, int>{};

  @override
  void didUpdateWidget(_PostMediaGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    final count = widget.media.length;
    if (count < oldWidget.media.length) {
      _failedCells.removeWhere((index) => index >= count);
      _cellRetryGenerations.removeWhere((index, _) => index >= count);
    }
  }

  bool _isLongImage(PostImage image) =>
      (image.width ?? 0) > 0 && (image.height ?? 0) >= 2 * image.width!;

  Widget _image(BuildContext context, int cellIndex, PostImage image,
      String url, BoxFit fit, Alignment alignment, int cacheWidth) {
    final candidates = <String>[
      url,
      if (url != image.thumbnailUrl) image.thumbnailUrl,
      if (url != image.viewerUrl && image.viewerUrl != image.thumbnailUrl)
        image.viewerUrl,
      if (image.fullUrl != url &&
          image.fullUrl != image.thumbnailUrl &&
          image.fullUrl != image.viewerUrl)
        image.fullUrl,
    ];
    final unique = <String>[];
    for (final candidate in candidates) {
      if (!unique.contains(candidate)) unique.add(candidate);
    }
    return _imageChain(
        context, cellIndex, unique, 0, fit, alignment, cacheWidth);
  }

  Widget _imageChain(BuildContext context, int cellIndex, List<String> urls,
      int index, BoxFit fit, Alignment alignment, int cacheWidth) {
    final url = urls[index];
    if (index + 1 >= urls.length) {
      return _thumbnail(context, cellIndex, url, fit, alignment, cacheWidth);
    }
    final surface = Theme.of(context).colorScheme.surfaceContainerLow;
    final placeholder = ColoredBox(color: surface);
    return CachedImage(url,
        key: ValueKey(url),
        retryGeneration: _cellRetryGenerations[cellIndex] ?? 0,
        thumbnail: true,
        fit: fit,
        alignment: alignment,
        cacheWidth: cacheWidth,
        placeholder: placeholder,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : placeholder,
        errorBuilder: (context, _, __) => _imageChain(
            context, cellIndex, urls, index + 1, fit, alignment, cacheWidth));
  }

  Widget _thumbnail(BuildContext context, int cellIndex, String url, BoxFit fit,
      Alignment alignment, int cacheWidth) {
    final surface = Theme.of(context).colorScheme.surfaceContainerLow;
    final placeholder = ColoredBox(color: surface);
    return CachedImage(url,
        key: ValueKey(url),
        retryGeneration: _cellRetryGenerations[cellIndex] ?? 0,
        thumbnail: true,
        fit: fit,
        alignment: alignment,
        cacheWidth: cacheWidth,
        placeholder: placeholder,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : placeholder,
        errorBuilder: (_, __, ___) {
          _failedCells.add(cellIndex);
          return ColoredBox(
              color: surface,
              child: const Center(
                  child: Icon(Icons.broken_image_outlined, size: 28)));
        });
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    final images = widget.images;
    final refresh = widget.refresh;
    final detailLayout = widget.detailLayout;
    final squarePreview = widget.squarePreview;
    if (media.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, constraints) {
      final settings =
          widget.timelineImages ? TimelineImageScope.of(context) : null;
      final count = media.length;
      const spacing = 4.0;
      final squareSingle =
          count == 1 && !detailLayout && settings?.squareSingleImage == true;
      final columns = switch (count) {
        1 => squareSingle ? 2 : 1,
        2 || 4 => 2,
        _ => 3,
      };
      final cellWidth =
          ((constraints.maxWidth - (columns - 1) * spacing) / columns)
              .floorToDouble()
              .clamp(1.0, double.infinity);
      final first = switch (media.first) {
        PostMediaImage(:final image) => image,
        PostMediaVideo() => null,
      };
      final hasDimensions = (first?.width ?? 0) > 0 && (first?.height ?? 0) > 0;
      final ratio = hasDimensions ? first!.width! / first.height! : 1.3;
      final detailSingle = detailLayout && count == 1;
      final longImage = count == 1 && first != null && _isLongImage(first);
      final width = detailSingle
          ? (longImage ? 180.0 : 320 * ratio).clamp(0.0, cellWidth).toDouble()
          : cellWidth;
      final height = count != 1 || squareSingle || squarePreview || longImage
          ? width
          : detailSingle
              ? width / ratio
              : (width / ratio).clamp(160.0, 360.0);
      final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context))
          .round()
          .clamp(1, 1200);
      int imageCacheWidth(PostImage image) {
        final w = image.width;
        final h = image.height;
        if (w == null || h == null || w <= 0 || h <= w * 2.5) {
          return cacheWidth;
        }
        final bounded = math.sqrt(1600 * 1600 * w / h).floor();
        final minWidth = math.min(360, cacheWidth);
        return bounded.clamp(minWidth, cacheWidth);
      }

      final imageOccurrences = <String, int>{};
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final (index, item) in media.indexed)
            SizedBox(
              key: switch (item) {
                PostMediaImage(:final image) => ValueKey((
                    image.thumbnailUrl,
                    imageOccurrences.update(
                        image.thumbnailUrl, (count) => count + 1,
                        ifAbsent: () => 0),
                  )),
                PostMediaVideo() => ValueKey('post-media-$index'),
              },
              width: width,
              height: height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(appMediaThumbRadius),
                child: InkWell(
                  onTap: () {
                    if (item is PostMediaVideo) {
                      FloatingVideoManager.instance.close();
                    }
                    Navigator.of(context)
                        .push(MediaViewerRoute<void>(
                      builder: (_) => images == null
                          ? ImageViewer.mixed(
                              media: media,
                              initialIndex: index,
                              refresh: refresh)
                          : ImageViewer(images: images, initialIndex: index),
                    ))
                        .whenComplete(() {
                      if (mounted && _failedCells.remove(index)) {
                        setState(() {
                          _cellRetryGenerations[index] =
                              (_cellRetryGenerations[index] ?? 0) + 1;
                        });
                      }
                    });
                  },
                  child: switch (item) {
                    PostMediaImage(:final image) => LivePhotoIndicator(
                        image: image,
                        showGif: true,
                        child: _image(
                          context,
                          index,
                          image,
                          settings?.imageUrl(image) ?? image.thumbnailUrl,
                          detailSingle && !longImage && !squarePreview
                              ? BoxFit.contain
                              : BoxFit.cover,
                          _isLongImage(image)
                              ? Alignment.topCenter
                              : Alignment.center,
                          imageCacheWidth(image),
                        ),
                      ),
                    PostMediaVideo(:final video) => Tooltip(
                        message: ui(context, Copy.playVideo),
                        child: PostVideoCover(
                          video: video,
                          compact: true,
                          cover: video.coverUrl == null
                              ? null
                              : _thumbnail(context, index, video.coverUrl!,
                                  BoxFit.cover, Alignment.center, cacheWidth),
                        ),
                      ),
                  },
                ),
              ),
            ),
        ],
      );
    });
  }
}
