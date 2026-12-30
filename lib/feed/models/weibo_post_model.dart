import 'dart:math' as math;

import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
import 'weibo_rich_text.dart' show PostMarkup, entitySuperTopicLinks;

import 'post_embeds_model.dart';
import 'post_feed_context.dart';
import 'post_image_media.dart';
import 'post_video_model.dart';
import 'weibo_primitives_and_text.dart';

final _richTextTag = RegExp('<img|<a\\s', caseSensitive: false);

class WeiboPost {
  const WeiboPost({
    required this.id,
    required this.author,
    this.identity = const UserIdentity(),
    required this.text,
    this.emojiImages = const {},
    this.superTopicLinks = const {},
    this.mentionLinks = const {},
    this.avatarUrl,
    this.authorUid,
    this.createdAt,
    this.rawTime = '',
    this.source = '',
    this.region = '',
    List<PostImage> images = const [],
    List<PostVideo> videos = const [],
    List<PostMedia>? mediaItems,
    this.picNum,
    this.hasStructuredMedia = false,
    this.shortLinks = const {},
    this.article,
    this.poll,
    this.live,
    this.retweet,
    this.comments = 0,
    this.reposts = 0,
    this.likes = 0,
    this.liked,
    this.favorited,
    this.favoritedObservedAt,
    this.favoriteTags,
    this.canRepost,
    this.isLongText = false,
    this.receivedAt,
    this.editCount = 0,
    this.feedContext,
    this.negativeFeedback,
    this.pinned,
    this.pinnedObservedAt,
    this.visibilityType,
    this.visibilityLabel,
    this.visibilityObservedAt,
  })  : _images = images,
        _videos = videos,
        _mediaItems = mediaItems;

  final String id;
  final String author;
  final UserIdentity identity;
  final bool? pinned;
  final int? pinnedObservedAt;
  PostPin? get pin => pinned != null && pinnedObservedAt != null
      ? (pinned: pinned!, observedAt: pinnedObservedAt!)
      : null;
  final int? visibilityType;
  final String? visibilityLabel;
  final int? visibilityObservedAt;
  PostAudience? get audience =>
      visibilityType == null || visibilityObservedAt == null
          ? null
          : (
              type: visibilityType!,
              label: visibilityLabel,
              canRepost: canRepost,
              observedAt: visibilityObservedAt!
            );
  final String text;
  final Map<String, String> emojiImages;
  final Map<String, String> superTopicLinks;
  final Map<String, String> mentionLinks;
  final Map<String, String> shortLinks;
  final String? avatarUrl;
  final String? authorUid;
  final DateTime? createdAt;
  final String rawTime;
  final String source;
  final String region;
  final List<PostImage> _images;
  final List<PostVideo> _videos;
  final List<PostMedia>? _mediaItems;
  final int? picNum;
  int get totalMediaCount => math.max(picNum ?? 0, mediaItems.length);
  bool get hasTruncatedMedia => totalMediaCount > mediaItems.length;
  final bool hasStructuredMedia;
  List<PostMedia> get mediaItems =>
      _mediaItems ?? orderPostMedia(_images, _videos);
  List<PostImage> get images => _mediaItems == null
      ? _images
      : List.unmodifiable(
          _mediaItems.whereType<PostMediaImage>().map((item) => item.image));
  List<PostVideo> get videos => _mediaItems == null
      ? _videos
      : List.unmodifiable(
          _mediaItems.whereType<PostMediaVideo>().map((item) => item.video));
  final PostArticle? article;
  final PostPoll? poll;
  final PostLive? live;
  final WeiboPost? retweet;
  final int comments;
  final int reposts;
  final int likes;
  final bool? liked, favorited, canRepost;
  final int? favoritedObservedAt;
  PostFavorite? get favorite => favorited != null && favoritedObservedAt != null
      ? (favorited: favorited!, observedAt: favoritedObservedAt!)
      : null;
  // Null is an unknown assignment, while an empty list is explicitly untagged.
  final List<FavoriteTag>? favoriteTags;
  final bool isLongText;
  // Only a live response can skip the initial detail read, never a disk snapshot.
  final DateTime? receivedAt;
  final int editCount;
  final PostFeedContext? feedContext;
  final PostNegativeFeedback? negativeFeedback;

  factory WeiboPost.fromJson(Map<String, dynamic> json,
      {bool includeRetweet = true,
      Object? fallbackUrlEntities,
      bool followingFeed = false,
      String? viewerUid}) {
    final user = asMap(json['user']);
    final page = asMap(json['page_info']);
    final media = parsePostMedia(json);
    final rawPicNum = integer(json['pic_num']);
    final emojiImages = <String, String>{};
    final imageAnchors = <(int, int), String>{};
    final webAnchors = <(int, int), String>{};
    final raw = json['text_raw'];
    final body = '${json['text'] ?? ''}';
    final markup = PostMarkup(body);
    final parsed = raw is! String || _richTextTag.hasMatch(body)
        ? markup.render(
            emojiImages: emojiImages,
            imageAnchors: imageAnchors,
            webAnchors: webAnchors)
        : '';
    final text = markup.labelLinks(raw is String ? raw : parsed, json,
        parsed: parsed,
        imageAnchors: imageAnchors,
        webAnchors: webAnchors,
        fallbackEntities: fallbackUrlEntities,
        pageInfo: page,
        standaloneVideo:
            media.items.length == 1 && media.items.single is PostMediaVideo);
    final superTopicLinks = <String, String>{
      ...entitySuperTopicLinks(fallbackUrlEntities),
      ...entitySuperTopicLinks(json['url_struct']),
      if (markup.hasAnchors) ...parseSuperTopicLinks(body),
    };
    final retweet = asMap(json['retweeted_status']);
    var parsedRetweet = includeRetweet && retweet.isNotEmpty
        ? WeiboPost.fromJson(retweet,
            includeRetweet: false, fallbackUrlEntities: json['url_struct'])
        : null;
    var article = PostArticle.fromPage(page, status: json);
    var poll =
        PostPoll.fromPage(page, postId: '${json['idstr'] ?? json['id'] ?? ''}');
    var live = PostLive.fromPage(page, status: json);
    if (parsedRetweet != null) {
      var quotedArticle = parsedRetweet.article;
      var quotedPoll = parsedRetweet.poll;
      var quotedLive = parsedRetweet.live;
      if (article != null &&
          quotedArticle != null &&
          article.matches(quotedArticle)) {
        quotedArticle = quotedArticle.withFallback(article);
        article = null;
      }
      if (poll != null && quotedPoll != null && poll.matches(quotedPoll)) {
        quotedPoll = quotedPoll.withFallback(poll);
        poll = null;
      }
      if (live != null && quotedLive != null && live.matches(quotedLive)) {
        quotedLive = quotedLive.withFallback(live);
        live = null;
      }
      if (quotedArticle != parsedRetweet.article ||
          quotedPoll != parsedRetweet.poll ||
          quotedLive != parsedRetweet.live) {
        parsedRetweet =
            parsedRetweet._withEmbeds(quotedArticle, quotedPoll, quotedLive);
      }
    }
    final time = '${json['created_at'] ?? ''}';
    final visible = asMap(json['visible']);
    final visibilityLabel =
        plainText('${visible['text'] ?? visible['label'] ?? ''}').trim();
    final pinLabel = asMap(json['title'])['text'] ?? json['mblogtypename'];
    final hasExplicitMediaList = json['pics'] is List ||
        json['pic_ids'] is List ||
        json['pic_urls'] is List ||
        asMap(json['pic_infos']).isNotEmpty ||
        asMap(json['mix_media_info'])['items'] is List;
    final canHaveTruncatedAlbum = media.items.length >= 9 ||
        (!hasExplicitMediaList && media.items.isNotEmpty);
    return WeiboPost(
      id: '${json['idstr'] ?? json['id'] ?? ''}',
      author: '${user['screen_name'] ?? '微博用户'}',
      identity: UserIdentity.fromJson(user),
      authorUid: user['idstr'] != null || user['id'] != null
          ? '${user['idstr'] ?? user['id']}'
          : null,
      text: text.value,
      shortLinks: text.links,
      emojiImages:
          emojiImages.isEmpty ? const {} : Map.unmodifiable(emojiImages),
      superTopicLinks: superTopicLinks.isEmpty
          ? const {}
          : Map.unmodifiable(superTopicLinks),
      mentionLinks: markup.mentions(text.value),
      avatarUrl:
          imageUrl(user['profile_image_url']) ?? imageUrl(user['avatar_hd']),
      rawTime: time,
      createdAt: parseWeiboTime(time),
      source: plainText('${json['source'] ?? ''}'),
      region: normalizeRegion(
          json['region_name'] ?? json['ip_location'] ?? json['region']),
      picNum: canHaveTruncatedAlbum &&
              rawPicNum != null &&
              rawPicNum > media.items.length
          ? rawPicNum
          : null,
      mediaItems: media.items,
      hasStructuredMedia: media.structured,
      article: article,
      poll: poll,
      live: live,
      retweet: parsedRetweet,
      comments: integer(json['comments_count']) ?? 0,
      reposts: integer(json['reposts_count']) ?? 0,
      likes: integer(json['attitudes_count']) ?? 0,
      pinned: weiboFlag(json['isTop']) ??
          weiboFlag(json['is_top']) ??
          (pinLabel == '置顶' ? true : null),
      visibilityType: integer(visible['type']),
      visibilityObservedAt: integer(visible['type']) == null
          ? null
          : DateTime.now().microsecondsSinceEpoch,
      visibilityLabel: visibilityLabel.isEmpty ? null : visibilityLabel,
      isLongText: weiboFlag(json['isLongText']) == true ||
          asMap(json['longText']).isNotEmpty ||
          asMap(json['continue_tag']).isNotEmpty ||
          markup.hasFullTextMarker,
      receivedAt: DateTime.now(),
      editCount: _parseEditCount(json),
      feedContext: includeRetweet
          ? parsePostFeedContext(json,
              followingFeed: followingFeed, viewerUid: viewerUid)
          : null,
      negativeFeedback: parsePostNegativeFeedback(json),
      liked: weiboFlag(json['liked']) ?? weiboFlag(json['attitudes_status']),
      favorited: weiboFlag(json['favorited']) ?? weiboFlag(json['is_favorite']),
      favoriteTags: parseFavoriteTagRows(json['tags']),
      canRepost: (integer(asMap(json['visible'])['type']) ?? 0) > 0
          ? false
          : weiboFlag(json['can_repost']),
    );
  }
  WeiboPost _withEmbeds(PostArticle? article, PostPoll? poll, PostLive? live) =>
      WeiboPost(
        id: id,
        author: author,
        identity: identity,
        text: text,
        emojiImages: emojiImages,
        superTopicLinks: superTopicLinks,
        mentionLinks: mentionLinks,
        avatarUrl: avatarUrl,
        authorUid: authorUid,
        createdAt: createdAt,
        rawTime: rawTime,
        source: source,
        region: region,
        images: _images,
        videos: _videos,
        picNum: picNum,
        mediaItems: _mediaItems,
        hasStructuredMedia: hasStructuredMedia,
        shortLinks: shortLinks,
        article: article,
        poll: poll,
        live: live,
        retweet: retweet,
        comments: comments,
        reposts: reposts,
        likes: likes,
        liked: liked,
        favorited: favorited,
        favoritedObservedAt: favoritedObservedAt,
        favoriteTags: favoriteTags,
        canRepost: canRepost,
        isLongText: isLongText,
        editCount: editCount,
        feedContext: feedContext,
        negativeFeedback: negativeFeedback,
        pinned: pinned,
        pinnedObservedAt: pinnedObservedAt,
        visibilityType: visibilityType,
        visibilityLabel: visibilityLabel,
        visibilityObservedAt: visibilityObservedAt,
      );
}

int _parseEditCount(Map<String, dynamic> json) {
  final count = integer(json['edit_count']);
  if (count != null) return count > 0 ? count : 0;
  if (weiboFlag(asMap(json['edit_config'])['edited']) == true ||
      weiboFlag(json['edited']) == true) {
    return 1;
  }
  return 0;
}
