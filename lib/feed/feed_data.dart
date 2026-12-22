import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../diagnostics/diagnostic_log.dart';
import '../identity/user_identity.dart';
import '../supertopics/supertopic_link.dart';
import '../text/mention_links.dart';
import '../text/topic_links.dart';
import 'package:flutter/widgets.dart' show Locale;

import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../emoji/emoji_catalog.dart';

enum FeedKind { following, recommended, hot }

enum FeedErrorKind {
  network,
  timeout,
  rateLimited,
  wafChallenge,
  sessionExpired,
  serverError,
  invalidResponse,
  parseError,
  accountChanged,
  unknown,
}

bool stopsFetch(Object error) =>
    error is FeedException &&
    (error.rateLimited ||
        error.needsSession ||
        const {
          FeedErrorKind.accountChanged,
          FeedErrorKind.rateLimited,
          FeedErrorKind.wafChallenge,
          FeedErrorKind.sessionExpired
        }.contains(error.effectiveKind));

const restrictionCodes = {418, 429, 432, 100005, 100006, 20003};
bool restrictedResponse(Map<String, dynamic> json, {bool webIm = false}) {
  final code = DiagnosticLog.numericCode(json['errno']) ??
      DiagnosticLog.numericCode(json['error_code']) ??
      DiagnosticLog.numericCode(json['ok']);
  final data = json['data'];
  final message = json['msg'] ?? json['message'] ?? json['errmsg'];
  // WebIM also uses 20003 as a business error without a restriction signal.
  return (restrictionCodes.contains(code) && !(webIm && code == 20003)) ||
      (json['ok'] == 0 || json['ok'] == '0') &&
          ((data is Map &&
                  data['url'] is String &&
                  (data['url'] as String).isNotEmpty) ||
              message is String &&
                  RegExp(r'请求(过于|太)?频繁|操作(过于|太)频繁').hasMatch(message));
}

class FeedException implements Exception {
  const FeedException(
    this.displayMessage, {
    this.needsSession = false,
    this.rateLimited = false,
    this.localPauseUntilMs,
    this.kind,
    this.httpStatus,
    this.weiboCode,
    this.endpoint,
    this.source,
    this.errorType,
  });

  final Object displayMessage;

  String get message =>
      resolveCopy(displayMessage, lookupAppLocalizations(const Locale('zh')));
  final bool needsSession;
  final bool rateLimited;
  final int? localPauseUntilMs;
  final FeedErrorKind? kind;
  final int? httpStatus;
  final int? weiboCode;
  final String? endpoint;
  final String? source;
  final String? errorType;

  FeedErrorKind get effectiveKind =>
      kind ??
      (rateLimited
          ? FeedErrorKind.rateLimited
          : needsSession
              ? FeedErrorKind.sessionExpired
              : FeedErrorKind.unknown);

  String? get diagnosticTag {
    if (kind == null &&
        httpStatus == null &&
        weiboCode == null &&
        endpoint == null &&
        errorType == null &&
        !rateLimited &&
        !needsSession) {
      return null;
    }
    final kindLabel =
        errorType != null && effectiveKind == FeedErrorKind.parseError
            ? '${effectiveKind.name} ($errorType)'
            : effectiveKind.name;
    final parts = <String>[
      if (httpStatus != null) 'HTTP $httpStatus',
      if (weiboCode != null) 'code=$weiboCode',
      kindLabel,
      if (errorType != null && effectiveKind != FeedErrorKind.parseError)
        errorType!,
      if (endpoint != null) endpoint!,
    ];
    final prefix = source != null && source!.isNotEmpty ? '[$source] ' : '';
    return '$prefix${parts.join(' · ')}';
  }

  FeedException withContext({String? endpoint, String? source}) {
    final nextEndpoint = this.endpoint ?? DiagnosticLog.sanitizePath(endpoint);
    final nextSource = this.source ?? source;
    if (nextEndpoint == this.endpoint && nextSource == this.source) return this;
    return FeedException(
      displayMessage,
      needsSession: needsSession,
      rateLimited: rateLimited,
      localPauseUntilMs: localPauseUntilMs,
      kind: kind,
      httpStatus: httpStatus,
      weiboCode: weiboCode,
      endpoint: nextEndpoint,
      source: nextSource,
      errorType: errorType,
    );
  }

  @override
  String toString() => message;
}

class FeedCursor {
  const FeedCursor(this.parameters);

  final Map<String, String> parameters;

  bool sameAs(FeedCursor? other) =>
      other != null &&
      parameters.length == other.parameters.length &&
      parameters.entries
          .every((entry) => other.parameters[entry.key] == entry.value);
}

/// Upgrades known Weibo CDN thumbnails while preserving larger variants.
String? upgradeWeiboImageToLarge(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !(uri.host.endsWith('.sinaimg.cn') ||
          uri.host.endsWith('.sinaimg.com'))) {
    return null;
  }
  final List<String> segments;
  try {
    segments = uri.pathSegments;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
  if (segments.length < 2 ||
      !const {
        'thumb150',
        'thumb180',
        'thumbnail',
        'small',
        'square',
        'orj360',
        'orj480',
        'bmiddle',
        'mw690',
        'wap360',
        'wap720',
      }.contains(segments.first)) {
    return null;
  }
  return url.replaceFirst('/${segments.first}/', '/large/');
}

class PostImage {
  const PostImage(
      {required this.thumbnailUrl,
      required this.fullUrl,
      String? viewerUrl,
      this.liveVideoUrl,
      this.mediaType,
      this.width,
      this.height,
      this.picId,
      this.originPostId})
      : viewerUrl = viewerUrl ?? fullUrl;

  final String thumbnailUrl;
  final String viewerUrl;
  final String fullUrl;
  final String? liveVideoUrl;
  final String? mediaType;
  bool get isGif =>
      const {'gif', 'gifvideos', 'dynamic'}.contains(mediaType) ||
      [thumbnailUrl, viewerUrl, fullUrl].any((url) =>
          Uri.tryParse(url)?.path.toLowerCase().endsWith('.gif') == true);
  // GIFs can also have an MP4 URL; only the explicit web type identifies Live Photo.
  bool get isLivePhoto =>
      mediaType == 'livephoto' && !isGif && webUrl(liveVideoUrl) != null;
  final int? width;
  final int? height;
  final String? picId;
  final String? originPostId;

  bool matches(PostImage other) =>
      (picId != null && picId!.isNotEmpty && picId == other.picId) ||
      _sameMediaAsset(thumbnailUrl, other.thumbnailUrl);

  /// Opens known Weibo CDN thumbnails at the large size.
  PostImage withLargeFallback() {
    if (viewerUrl != thumbnailUrl || fullUrl != thumbnailUrl) {
      return this;
    }
    final large = upgradeWeiboImageToLarge(thumbnailUrl);
    if (large == null) return this;
    return PostImage(
      thumbnailUrl: thumbnailUrl,
      viewerUrl: large,
      fullUrl: large,
      liveVideoUrl: liveVideoUrl,
      mediaType: mediaType,
      width: width,
      height: height,
      picId: picId,
      originPostId: originPostId,
    );
  }

  PostImage withFallback(PostImage other) => PostImage(
        thumbnailUrl: thumbnailUrl,
        viewerUrl: viewerUrl == thumbnailUrl ? other.viewerUrl : viewerUrl,
        fullUrl: fullUrl == thumbnailUrl ? other.fullUrl : fullUrl,
        liveVideoUrl: liveVideoUrl ?? other.liveVideoUrl,
        mediaType: mediaType ?? other.mediaType,
        width: width ?? other.width,
        height: height ?? other.height,
        picId: picId ?? other.picId,
        originPostId: originPostId ?? other.originPostId,
      );
}

PostImage? _postImage(Map<String, dynamic> info,
    {String? previewUrl, String? picId}) {
  String? variantUrl(Object? value) =>
      imageUrl(asMap(value)['url']) ?? imageUrl(value);
  final thumb = variantUrl(info['thumbnail']) ??
      variantUrl(info['orj360']) ??
      variantUrl(info['orj480']) ??
      variantUrl(info['wap360']) ??
      variantUrl(info['pic_small']) ??
      imageUrl(info['thumb_url']) ??
      imageUrl(info['thumbnail_pic']);
  final middle = variantUrl(info['bmiddle']) ??
      variantUrl(info['mw690']) ??
      variantUrl(info['wap720']) ??
      variantUrl(info['pic_middle']) ??
      imageUrl(info['bmiddle_pic']);
  final large = asMap(info['large']);
  final largeUrl = variantUrl(info['large']) ??
      variantUrl(info['pic_large']) ??
      variantUrl(info['pic_big']) ??
      imageUrl(info['large_url']);
  final high = variantUrl(info['mw2000']);
  final original = variantUrl(info['original']) ??
      variantUrl(info['largest']) ??
      variantUrl(info['pic_ori']) ??
      imageUrl(info['original_pic']);
  final variants =
      [middle, largeUrl, high, original].whereType<String>().toSet().toList();
  final preview = previewUrl ??
      middle ??
      thumb ??
      variants.firstOrNull ??
      imageUrl(info['url']) ??
      imageUrl(info['pic_url']) ??
      imageUrl(info['image_url']);
  if (preview == null) return null;
  // A desktop feed can already be using bmiddle. Start above the preview.
  final abovePreview = variants.skip(variants.indexOf(preview) + 1);
  final liveVideo = mediaUrl(info['video']) ??
      mediaUrl(info['videoSrc']) ??
      mediaUrl(info['video_src']) ??
      mediaUrl(info['livephoto']) ??
      mediaUrl(info['live_photo']);
  final rawType = normalizePostMediaType(info['type']);
  return PostImage(
    thumbnailUrl: preview,
    viewerUrl: abovePreview.firstOrNull ?? preview,
    fullUrl: abovePreview.lastOrNull ?? preview,
    liveVideoUrl: liveVideo,
    mediaType: rawType ??
        (isLikelyLivePhotoVideoUrl(liveVideo) &&
                !_isGifUrl(preview) &&
                !_isGifUrl(abovePreview.lastOrNull)
            ? 'livephoto'
            : null),
    width: integer(large['width']) ??
        integer(asMap(info['largest'])['width']) ??
        integer(asMap(info['original'])['width']) ??
        integer(asMap(info['bmiddle'])['width']) ??
        integer(asMap(info['geo'])['width']),
    height: integer(large['height']) ??
        integer(asMap(info['largest'])['height']) ??
        integer(asMap(info['original'])['height']) ??
        integer(asMap(info['bmiddle'])['height']) ??
        integer(asMap(info['geo'])['height']),
    picId: picId,
  );
}

List<PostImage> _topLevelImages(Map<String, dynamic> json) {
  final pics = json['pics'];
  final infos = asMap(json['pic_infos']);
  final images = <PostImage>[];
  if (pics is List) {
    for (final raw in pics) {
      final pic = asMap(raw);
      final id = _picId(pic['pid'] ?? pic['pic_id']);
      final image = _postImage({...asMap(infos[id]), ...pic},
              previewUrl: imageUrl(pic['url']), picId: id) ??
          (id == null ? null : weiboImageFromPicId(id));
      if (image != null) images.add(image);
    }
  }
  if (images.isEmpty && json['pic_ids'] is List) {
    for (final id in (json['pic_ids'] as List).toSet()) {
      final pid = _picId(id);
      final image = _postImage(asMap(infos['$id']), picId: pid) ??
          (pid == null ? null : weiboImageFromPicId(pid));
      if (image != null) images.add(image);
    }
  }
  if (images.isEmpty && json['pic_urls'] is List) {
    for (final raw in (json['pic_urls'] as List)) {
      final pic = asMap(raw);
      final pid = _picId(pic['pic_id'] ?? pic['pid']);
      final image = _postImage(
            {if (pid != null) ...asMap(infos[pid]), ...pic},
            picId: pid,
          )?.withLargeFallback() ??
          (pid == null ? null : weiboImageFromPicId(pid));
      if (image != null) images.add(image);
    }
  }
  final explicitEmptyPicIds =
      json['pic_ids'] is List && (json['pic_ids'] as List).isEmpty;
  if (images.isEmpty && infos.isNotEmpty && !explicitEmptyPicIds) {
    final directPicId = _picId(infos['pid'] ?? infos['pic_id']);
    final looksFlatSingle = directPicId != null ||
        const {
          'thumbnail',
          'bmiddle',
          'large',
          'original',
          'largest',
          'mw690',
          'mw2000',
          'url',
          'thumbnail_pic',
          'bmiddle_pic',
          'original_pic',
        }.any((k) =>
            imageUrl(infos[k]) != null ||
            (infos[k] is Map && imageUrl(asMap(infos[k])['url']) != null));
    if (looksFlatSingle) {
      final image = _postImage(infos, picId: directPicId)?.withLargeFallback();
      if (image != null) images.add(image);
    } else {
      for (final entry in infos.entries) {
        final image = _postImage(asMap(entry.value), picId: _picId(entry.key));
        if (image != null) images.add(image);
      }
    }
  }
  if (images.isEmpty &&
      (json['thumbnail_pic'] != null ||
          json['bmiddle_pic'] != null ||
          json['original_pic'] != null)) {
    final image = _postImage({
      'thumbnail_pic': json['thumbnail_pic'],
      'bmiddle_pic': json['bmiddle_pic'],
      'original_pic': json['original_pic'],
    })?.withLargeFallback();
    if (image != null) images.add(image);
  }
  return List.unmodifiable(images);
}

String? _picId(Object? value) => switch (value) {
      String id when id.isNotEmpty && id != '0' => id,
      int id when id > 0 => '$id',
      _ => null,
    };

String? _mediaAsset(String? url) {
  final uri = url == null ? null : Uri.tryParse(url);
  if (uri == null) return null;
  final List<String> segments;
  try {
    segments = uri.pathSegments;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
  if (segments.isEmpty) return null;
  if (uri.host.endsWith('.sinaimg.cn') || uri.host.endsWith('.sinaimg.com')) {
    final last = segments.last;
    if (uri.hasQuery && !last.contains('.') && last.length < 16) {
      return 'sinaimg:${uri.path}?${uri.query}';
    }
    return 'sinaimg:${last.split('.').first}';
  }
  return '${uri.host}${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
}

bool _sameMediaAsset(String? a, String? b) {
  final asset = _mediaAsset(a);
  return asset != null && asset == _mediaAsset(b);
}

sealed class PostMedia {
  const PostMedia();
}

class PostMediaImage extends PostMedia {
  const PostMediaImage(this.image);
  final PostImage image;
}

class PostMediaVideo extends PostMedia {
  const PostMediaVideo(this.video);
  final PostVideo video;
}

List<PostImage> parsePostImages(Map<String, dynamic> json) =>
    List.unmodifiable(_parsePostMedia(json)
        .items
        .whereType<PostMediaImage>()
        .map((item) => item.image));

List<PostMedia> orderPostMedia(List<PostImage> images, List<PostVideo> videos) {
  final remaining = [...videos];
  return List.unmodifiable([
    for (final image in images)
      if (remaining.indexWhere((video) => video.matchesCover(image))
          case final index when index >= 0)
        PostMediaVideo(remaining.removeAt(index).withCover(image.thumbnailUrl))
      else if (!videos.any((video) => video.matchesCover(image)))
        PostMediaImage(image),
    for (final video in remaining) PostMediaVideo(video),
  ]);
}

({List<PostMedia> items, bool structured}) _parsePostMedia(
    Map<String, dynamic> json) {
  final videos = parsePostVideos(json);
  final pictures = _topLevelImages(json);
  final raw = asMap(json['mix_media_info'])['items'];
  if (raw is List) {
    final infos = asMap(json['pic_infos']);
    final mixed = <PostMedia>[];
    for (final item in raw.map(asMap)) {
      final data = asMap(item['data']);
      switch (item['type']) {
        case 'pic':
          final id = _picId(data['pic_id'] ?? data['pid'] ?? item['id']);
          final fallback = pictures
              .where((picture) => id != null && picture.picId == id)
              .firstOrNull;
          final image = _postImage({...asMap(infos[id]), ...data}, picId: id);
          if (image != null) {
            mixed.add(PostMediaImage(
                fallback == null ? image : image.withFallback(fallback)));
          } else if (fallback != null) {
            mixed.add(PostMediaImage(fallback));
          }
        case 'video':
          final parsed = _pageVideo(data);
          final video = videos.where(parsed.matches).firstOrNull ?? parsed;
          final cover = pictures.where(video.matchesCover).firstOrNull;
          if (video.hasSource || video.coverUrl != null || cover != null) {
            mixed.add(PostMediaVideo(
                cover == null ? video : video.withCover(cover.thumbnailUrl)));
          }
      }
    }
    if (mixed.isNotEmpty) {
      return (items: List.unmodifiable(mixed), structured: true);
    }
  }
  return (items: orderPostMedia(pictures, videos), structured: false);
}

typedef PostAudience = ({
  int type,
  String? label,
  bool? canRepost,
  int observedAt
});

typedef PostPin = ({bool pinned, int observedAt});
typedef PostFavorite = ({bool favorited, int observedAt});

class FavoriteTag {
  const FavoriteTag({required this.id, required this.name, this.count});
  final String id, name;
  final int? count;
}

List<FavoriteTag>? parseFavoriteTagRows(Object? rows) {
  if (rows is! List) return null;
  final tags = <FavoriteTag>[];
  final ids = <String>{};
  for (final row in rows) {
    final data = asMap(row);
    final id = '${data['id'] ?? ''}';
    final label = data['tag'];
    final name = label is String ? plainText(label).trim() : '';
    final count = integer(data['count']);
    if (!RegExp(r'^[1-9]\d*$').hasMatch(id) ||
        !ids.add(id) ||
        name.isEmpty ||
        data['count'] != null && (count == null || count < 0)) {
      return null;
    }
    tags.add(FavoriteTag(id: id, name: name, count: count));
  }
  return List.unmodifiable(tags);
}

enum PostNegativeFeedbackKind { throwBatch, menuBack, negativesUpdate }

/// Official Weibo negative-feedback menu metadata delivered on a feed item
/// (`mblog_menus_new` / `mblog_menus` / `menus`).
class PostNegativeFeedback {
  const PostNegativeFeedback({
    required this.kind,
    this.actionlog,
    this.menuKey,
    this.label,
  });

  final PostNegativeFeedbackKind kind;
  final Object? actionlog;
  final String? menuKey;
  final String? label;

  Map<String, dynamic> toSnapshot() => {
        'kind': kind.name,
        if (actionlog != null) 'actionlog': actionlog,
        if (menuKey != null && menuKey!.isNotEmpty) 'menuKey': menuKey,
        if (label != null && label!.isNotEmpty) 'label': label,
      };

  static PostNegativeFeedback? fromSnapshot(Object? raw) {
    final map = asMap(raw);
    if (map.isEmpty) return null;
    final kind = switch (map['kind']) {
      'throwBatch' => PostNegativeFeedbackKind.throwBatch,
      'menuBack' => PostNegativeFeedbackKind.menuBack,
      'negativesUpdate' => PostNegativeFeedbackKind.negativesUpdate,
      _ => null,
    };
    if (kind == null) return null;
    return PostNegativeFeedback(
      kind: kind,
      actionlog: map['actionlog'],
      menuKey: map['menuKey'] as String?,
      label: map['label'] as String?,
    );
  }
}

PostNegativeFeedback? _parseNegativeFeedback(Map<String, dynamic> json) {
  for (final key in const ['mblog_menus_new', 'mblog_menus']) {
    final rawList = json[key];
    if (rawList is! List) continue;
    for (final raw in rawList) {
      final item = asMap(raw);
      final type = '${item['type'] ?? ''}';
      final name = '${item['name'] ?? ''}'.trim();
      if (type == 'mblog_menus_no_interst' ||
          type == 'mblog_menus_no_interst_filter') {
        return PostNegativeFeedback(
          kind: PostNegativeFeedbackKind.throwBatch,
          actionlog: item['actionlog'],
          label: name.isEmpty ? null : name,
        );
      }
      if (type == 'mblog_menus_hide_status' && name == '不感兴趣') {
        return PostNegativeFeedback(
          kind: PostNegativeFeedbackKind.menuBack,
          actionlog: item['actionlog'],
          menuKey: '1',
          label: name,
        );
      }
    }
  }
  final menus = json['menus'];
  if (menus is List) {
    for (final raw in menus) {
      final item = asMap(raw);
      final name = '${item['name'] ?? ''}'.trim();
      if (name == '今日不再出现此类内容' && item['actionlog'] != null) {
        return PostNegativeFeedback(
          kind: PostNegativeFeedbackKind.negativesUpdate,
          actionlog: item['actionlog'],
          label: name,
        );
      }
    }
  }
  return null;
}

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
  final PostNegativeFeedback? negativeFeedback;

  factory WeiboPost.fromJson(Map<String, dynamic> json,
      {bool includeRetweet = true, Object? fallbackUrlEntities}) {
    final user = asMap(json['user']);
    final page = asMap(json['page_info']);
    final media = _parsePostMedia(json);
    final emojiImages = <String, String>{};
    final imageAnchors = <(int, int), String>{};
    final webAnchors = <(int, int), String>{};
    final raw = json['text_raw'];
    final body = '${json['text'] ?? ''}';
    final parsed =
        raw is! String || body.toLowerCase().contains(RegExp('<img|<a\\s'))
            ? plainText(body,
                emojiImages: emojiImages,
                imageAnchors: imageAnchors,
                webAnchors: webAnchors)
            : '';
    final text = _labelShortLinks(raw is String ? raw : parsed, body, json,
        parsed: parsed,
        imageAnchors: imageAnchors,
        webAnchors: webAnchors,
        fallbackEntities: fallbackUrlEntities,
        pageInfo: page,
        standaloneVideo:
            media.items.length == 1 && media.items.single is PostMediaVideo);
    final superTopicLinks = <String, String>{...parseSuperTopicLinks(body)};
    if (json['url_struct'] is List) {
      for (final entity in (json['url_struct'] as List).map(asMap)) {
        final label =
            plainText('${entity['url_title'] ?? entity['title'] ?? ''}').trim();
        if (label.isEmpty) continue;
        final cid = superTopicContainerId(entity['long_url']) ??
            superTopicContainerId(entity['h5_target_url']);
        if (cid != null) {
          superTopicLinks.putIfAbsent(label, () => cid);
        }
      }
    }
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
    return WeiboPost(
      id: '${json['idstr'] ?? json['id'] ?? ''}',
      author: '${user['screen_name'] ?? '微博用户'}',
      identity: UserIdentity.fromJson(user),
      authorUid: user['idstr'] != null || user['id'] != null
          ? '${user['idstr'] ?? user['id']}'
          : null,
      text: text.value,
      shortLinks: text.links,
      emojiImages: Map.unmodifiable(emojiImages),
      superTopicLinks: Map.unmodifiable(superTopicLinks),
      mentionLinks: parseMentionLinks(body, text: text.value),
      avatarUrl:
          imageUrl(user['profile_image_url']) ?? imageUrl(user['avatar_hd']),
      rawTime: time,
      createdAt: parseWeiboTime(time),
      source: plainText('${json['source'] ?? ''}'),
      region: normalizeRegion(
          json['region_name'] ?? json['ip_location'] ?? json['region']),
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
      isLongText: weiboFlag(json['isLongText']) == true,
      receivedAt: DateTime.now(),
      editCount: _parseEditCount(json),
      negativeFeedback: _parseNegativeFeedback(json),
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

class PostVideo {
  const PostVideo({
    required this.title,
    this.pageUrl,
    this.streamUrl,
    this.streamCandidates = const [],
    this.coverUrl,
    this.duration,
    this.objectId,
    this.coverPicId,
    this.isLive = false,
    this.liveId,
  });

  final String title;
  final String? pageUrl;
  final String? streamUrl;
  final List<String> streamCandidates;
  final String? coverUrl;
  final Duration? duration;
  final String? objectId;
  final String? coverPicId;
  final bool isLive;
  final String? liveId;

  List<String> get effectiveStreamCandidates {
    final result = <String>[];
    final seen = <String>{};
    void add(String? url) {
      if (url == null || url.isEmpty) return;
      if (seen.add(url)) result.add(url);
    }

    add(streamUrl);
    for (final candidate in streamCandidates) {
      add(candidate);
    }
    return List.unmodifiable(result);
  }

  bool get hasSource =>
      pageUrl != null ||
      streamUrl != null ||
      (objectId != null && RegExp(r'^\d+:\d+$').hasMatch(objectId!));

  bool matchesCover(PostImage image) =>
      !image.isLivePhoto &&
      ((coverPicId != null && coverPicId == image.picId) ||
          _sameMediaAsset(coverUrl, image.thumbnailUrl) ||
          _sameMediaAsset(coverUrl, image.fullUrl));

  bool matches(PostVideo other) {
    final id = objectId ?? _videoObjectId(pageUrl);
    final otherId = other.objectId ?? _videoObjectId(other.pageUrl);
    if (id != null && otherId != null) return id == otherId;
    return (pageUrl != null && pageUrl == other.pageUrl) ||
        (streamUrl != null && streamUrl == other.streamUrl) ||
        (coverPicId != null && coverPicId == other.coverPicId) ||
        _sameMediaAsset(coverUrl, other.coverUrl);
  }

  PostVideo withCover(String url) =>
      withFallback(PostVideo(title: '微博视频', coverUrl: url));

  PostVideo withFallback(PostVideo other) {
    final merged = <String>[];
    final seen = <String>{};
    for (final candidate in effectiveStreamCandidates) {
      if (seen.add(candidate)) merged.add(candidate);
    }
    for (final candidate in other.effectiveStreamCandidates) {
      if (seen.add(candidate)) merged.add(candidate);
    }
    return PostVideo(
      title: title == '微博视频' ? other.title : title,
      pageUrl: pageUrl ?? other.pageUrl,
      streamUrl: merged.firstOrNull,
      streamCandidates: List.unmodifiable(merged),
      coverUrl: coverUrl ?? other.coverUrl,
      duration: duration ?? other.duration,
      objectId: objectId ?? other.objectId,
      coverPicId: coverPicId ?? other.coverPicId,
      isLive: isLive || other.isLive,
      liveId: liveId ?? other.liveId,
    );
  }
}

List<PostVideo> parsePostVideos(Map<String, dynamic> json) {
  final markup = '${json['text'] ?? ''}';
  final rawText = '${json['text_raw'] ?? ''}';
  final anchors = html.parseFragment(markup).querySelectorAll('a[href]');
  final shortVideoLinks = anchors
      .where((anchor) => plainText(anchor.innerHtml).contains('微博视频'))
      .map((anchor) => webUrl(anchor.attributes['href']))
      .whereType<String>()
      .where((url) => Uri.parse(url).host == 't.cn')
      .toSet();
  final videos = <PostVideo>[];
  void add(PostVideo video) {
    if (!video.hasSource) return;
    final index = videos.indexWhere((old) =>
        old.matches(video) ||
        (video.objectId == null &&
            video.pageUrl != null &&
            shortVideoLinks.length == 1 &&
            old.streamUrl != null &&
            old.objectId != null &&
            Uri.parse(video.pageUrl!).host == 't.cn' &&
            video.title != '微博视频' &&
            video.title == old.title &&
            videos.where((item) => item.title == video.title).length == 1));
    if (index < 0) {
      videos.add(video);
    } else {
      videos[index] = videos[index].withFallback(video);
    }
  }

  final page = asMap(json['page_info']);
  if (page['type'] == 'video' || page['object_type'] == 'video') {
    add(_pageVideo(page));
  }
  final mixed = asMap(json['mix_media_info'])['items'];
  if (mixed is List) {
    for (final raw in mixed) {
      final item = asMap(raw);
      if (item['type'] == 'video') add(_pageVideo(asMap(item['data'])));
    }
  }

  final expandedLinks = <String, PostVideo>{};
  final entities = json['url_struct'];
  if (entities is List) {
    for (final raw in entities) {
      final entity = asMap(raw);
      final short = webUrl(entity['short_url']);
      if (short == null ||
          ![
            short,
            Uri.parse(short).replace(scheme: 'http').toString(),
            Uri.parse(short).replace(scheme: 'https').toString()
          ].any((url) => markup.contains(url) || rawText.contains(url))) {
        continue;
      }
      final target = webUrl(entity['long_url']) ??
          webUrl(entity['h5_target_url']) ??
          short;
      final title = _videoTitle(entity['url_title'] ?? entity['title']);
      if (entity['object_type'] == 'video' ||
          _isVideoPage(target) ||
          title.contains('微博视频')) {
        final video = PostVideo(
            title: title, pageUrl: target, objectId: _videoObjectId(target));
        expandedLinks[short] = video;
        add(video);
      }
    }
  }
  for (final anchor in anchors) {
    final url = webUrl(anchor.attributes['href']);
    if (url == null) continue;
    if (expandedLinks[url] case final expanded?) {
      add(expanded);
      continue;
    }
    final title = _videoTitle(anchor.innerHtml);
    if (_isVideoPage(url) ||
        (Uri.parse(url).host == 't.cn' && title.contains('微博视频'))) {
      add(PostVideo(title: title, pageUrl: url, objectId: _videoObjectId(url)));
    }
  }
  // Some responses provide only text_raw; recognize explicit video page URLs.
  for (final match in RegExp(r'https?://[^\s<>"\x27]+').allMatches(rawText)) {
    final url = webUrl(match[0]);
    if (url != null && _isVideoPage(url)) {
      add(PostVideo(
          title: '微博视频', pageUrl: url, objectId: _videoObjectId(url)));
    }
  }
  return List.unmodifiable(videos.map((video) => PostVideo(
      title: video.title,
      pageUrl: video.pageUrl ??
          (video.objectId != null &&
                  RegExp(r'^\d+:\d+$').hasMatch(video.objectId!)
              ? Uri.https('video.weibo.com', '/show', {'fid': video.objectId!})
                  .toString()
              : null),
      streamUrl: video.streamUrl,
      streamCandidates: video.streamCandidates,
      coverUrl: video.coverUrl,
      duration: video.duration,
      objectId: video.objectId,
      coverPicId: video.coverPicId,
      isLive: video.isLive,
      liveId: video.liveId)));
}

PostVideo _pageVideo(Map<String, dynamic> page) {
  final media = asMap(page['media_info']);
  final goto =
      media['goto'] == true || media['goto'] == 1 || media['goto'] == '1';
  final candidates = <String>[];
  final seenCandidates = <String>{};
  void addCandidate(Object? raw, {List<String>? into}) {
    final url = mediaUrl(raw);
    if (url == null || _isVideoPage(url) || isFlvUrl(url)) return;
    if (seenCandidates.add(url)) {
      (into ?? candidates).add(url);
    }
  }

  if (!goto) {
    for (final key in [
      'mp4_720p_mp4',
      'mp4_hd_url',
      'mp4_sd_url',
      'stream_url_hd',
      'stream_url',
    ]) {
      addCandidate(media[key]);
    }
    final urlsMap = asMap(media['urls']);
    if (urlsMap.isNotEmpty) {
      for (final key in ['mp4_720p_mp4', 'mp4_hd_mp4', 'mp4_ld_mp4']) {
        addCandidate(urlsMap[key]);
      }
      for (final entry in urlsMap.entries) {
        if (entry.key.toLowerCase().contains('mp4')) {
          addCandidate(entry.value);
        }
      }
    }
    final playbackList = media['playback_list'];
    if (playbackList is List) {
      final avcCandidates = <String>[];
      final hevcCandidates = <String>[];
      for (final raw in playbackList) {
        final playInfo = asMap(asMap(raw)['play_info']);
        if (playInfo.isEmpty) continue;
        final mime = '${playInfo['mime'] ?? ''}'.trim().toLowerCase();
        if (mime.isNotEmpty &&
            !mime.startsWith('video/') &&
            !mime.contains('mpegurl')) {
          continue;
        }
        if (mime.contains('flv')) continue;
        final codecMeta =
            '${playInfo['video_codecs'] ?? ''} ${playInfo['label'] ?? ''}'
                .toLowerCase();
        final isHevc = codecMeta.contains('hev') ||
            codecMeta.contains('hvc') ||
            codecMeta.contains('265');
        addCandidate(
          playInfo['url'],
          into: isHevc ? hevcCandidates : avcCandidates,
        );
      }
      candidates.addAll(avcCandidates);
      candidates.addAll(hevcCandidates);
    }
  }
  final stream = candidates.firstOrNull;
  final pageUrl = webUrl(page['page_url']) ??
      webUrl(media['h5_url']) ??
      (goto ? webUrl(media['stream_url']) : null);
  final rawId = page['object_id'] is String
      ? (page['object_id'] as String).trim()
      : _videoObjectId(pageUrl);
  final id = rawId != null && rawId.isNotEmpty ? rawId : null;
  final pic = page['page_pic'];
  final picInfo = asMap(page['pic_info']);
  final bigPic = asMap(asMap(media['big_pic_info'])['pic_big']);
  final titles = media['titles'];
  final title = media['video_title'] ??
      (titles is List && titles.isNotEmpty
          ? asMap(titles.first)['title']
          : null) ??
      page['page_title'] ??
      page['content1'];
  final seconds = num.tryParse(
      '${media['duration'] ?? page['video_duration'] ?? page['duration']}');
  return PostVideo(
    title: _videoTitle(title),
    pageUrl: pageUrl,
    streamUrl: stream,
    streamCandidates: List.unmodifiable(candidates),
    coverUrl: imageUrl(pic is String ? pic : asMap(pic)['url']) ??
        imageUrl(asMap(picInfo['pic_middle'])['url']) ??
        imageUrl(asMap(picInfo['pic_small'])['url']) ??
        imageUrl(bigPic['url']),
    duration: seconds != null && seconds.isFinite && seconds > 0
        ? Duration(milliseconds: (seconds * 1000).round())
        : null,
    objectId: id,
    coverPicId: _picId(page['pic_id'] ??
        page['pid'] ??
        asMap(pic)['pid'] ??
        asMap(pic)['pic_id'] ??
        picInfo['pic_id'] ??
        bigPic['pid']),
  );
}

const postImageLinkLabel = '查看图片';

final _imageExtension =
    RegExp(r'\.(?:avif|gif|heic|jpeg|jpg|png|webp)$', caseSensitive: false);

bool _isWeiboHost(String host) {
  final normalized = host.toLowerCase();
  return normalized == 'weibo.cn' ||
      normalized.endsWith('.weibo.cn') ||
      normalized == 'weibo.com' ||
      normalized.endsWith('.weibo.com');
}

Map<String, String> _safeInlineQueryParams(Uri uri) {
  try {
    return uri.queryParameters;
  } on FormatException {
    return const {};
  } on ArgumentError {
    return const {};
  }
}

/// Converts a Weibo [id] (`pic_id` / `pid`) into CDN image URLs matching
/// Weibo's shard + extension rules.
PostImage? weiboImageFromPicId(String id) {
  if (!RegExp(r'^[A-Za-z0-9]{20,64}$').hasMatch(id)) return null;
  final String Function(String) url;
  final isModern =
      id[9] == 'w' || id[9] == 'y' || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(id);
  if (isModern) {
    // Match the desktop site's image shard and GIF selection for Weibo IDs.
    var crc = 0xffffffff;
    for (final value in id.codeUnits) {
      crc ^= value;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc >>> 1) ^ ((crc & 1) != 0 ? 0xedb88320 : 0);
      }
    }
    final shard = ((crc ^ 0xffffffff) & 3) + 1;
    final host = id[9] == 'w' ? 'ww' : 'wx';
    final extension = id.length > 21 && id[21] == 'g' ? 'gif' : 'jpg';
    url = (size) => 'https://$host$shard.sinaimg.cn/$size/$id.$extension';
  } else {
    final suffix = int.tryParse(id.substring(id.length - 2), radix: 16);
    if (suffix == null) return null;
    final shard = (suffix & 15) + 1;
    url = (size) => 'https://ss$shard.sinaimg.cn/$size/$id&690';
  }
  return PostImage(
    thumbnailUrl: url('orj360'),
    viewerUrl: url('large'),
    fullUrl: url('mw2000'),
    picId: id,
  );
}

String? _validWeiboPicId(String? candidate) {
  if (candidate == null) return null;
  final trimmed = candidate.trim();
  if (!RegExp(r'^(?=.*[A-Za-z])[A-Za-z0-9]{20,64}$|^[0-9a-fA-F]{32}$')
      .hasMatch(trimmed)) {
    return null;
  }
  return weiboImageFromPicId(trimmed) != null ? trimmed : null;
}

/// Extracts a `pic_id` from a Weibo photo/image URI when present.
String? extractWeiboPicIdFromUri(Uri uri) {
  if (!_isWeiboHost(uri.host)) return null;
  final params = _safeInlineQueryParams(uri);
  for (final key in const ['pic_id', 'picid', 'pid']) {
    final picId = _validWeiboPicId(params[key]);
    if (picId != null) return picId;
  }
  final host = uri.host.toLowerCase();
  if (host == 'photo.weibo.com' || host.endsWith('.photo.weibo.com')) {
    final List<String> segments;
    try {
      segments = uri.pathSegments;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    for (var i = 0; i < segments.length - 1; i++) {
      final key = segments[i].toLowerCase();
      if (const {'pic_id', 'picid', 'pid', 'pic', 'compic_id'}.contains(key)) {
        final picId = _validWeiboPicId(segments[i + 1]);
        if (picId != null) return picId;
      }
    }
  }
  return null;
}

/// Unwraps Weibo intermediate redirect wrappers (`sinaurl`, `openapp`, etc.).
String? unwrapWeiboInlineRedirectUrl(String? rawUrl) {
  var current = webUrl(rawUrl);
  if (current == null) return null;
  final seen = <String>{};
  for (var hop = 0; hop < 4; hop++) {
    if (!seen.add(current!)) break;
    final uri = Uri.tryParse(current);
    if (uri == null || !_isWeiboHost(uri.host)) break;
    final path = uri.path.toLowerCase();
    if (!path.contains('sinaurl') &&
        !path.contains('openapp') &&
        !path.contains('dispatch')) {
      break;
    }
    final params = _safeInlineQueryParams(uri);
    String? next;
    for (final key in const [
      'u',
      'url',
      'toasturl',
      'target',
      'target_url',
      'redirect',
      'redirect_url',
    ]) {
      next = webUrl(params[key]);
      if (next != null) break;
    }
    if (next == null) {
      final scheme = params['scheme'];
      if (scheme != null && scheme.toLowerCase().startsWith('sinaweibo://')) {
        final schemeUri = Uri.tryParse(scheme);
        if (schemeUri != null) {
          final schemeParams = _safeInlineQueryParams(schemeUri);
          next = webUrl(schemeParams['url'] ?? schemeParams['u']);
          if (next == null) {
            final picId = _validWeiboPicId(
              schemeParams['pic_id'] ??
                  schemeParams['picid'] ??
                  schemeParams['pid'],
            );
            if (picId != null) {
              next = weiboImageFromPicId(picId)?.viewerUrl;
            }
          }
        }
      }
    }
    if (next == null) break;
    current = next;
  }
  return current;
}

final _missingSinaimgAsset =
    RegExp(r'^(?:null|undefined)(?:[.&]|$)', caseSensitive: false);

bool _isMalformedSinaimgUri(Uri uri) {
  final host = uri.host.toLowerCase();
  if (host != 'sinaimg.cn' &&
      !host.endsWith('.sinaimg.cn') &&
      host != 'sinaimg.com' &&
      !host.endsWith('.sinaimg.com')) {
    return false;
  }
  try {
    final segments = uri.pathSegments;
    if (segments.isEmpty || uri.path.endsWith('/')) return true;
    final last = segments.last.trim();
    return last.isEmpty ||
        last.startsWith('&') ||
        last.startsWith('.') ||
        _missingSinaimgAsset.hasMatch(last);
  } on FormatException {
    return true;
  } on ArgumentError {
    return true;
  }
}

bool isPostImageUrl(Uri uri) =>
    !_isMalformedSinaimgUri(uri) &&
    (uri.host == 'sinaimg.cn' ||
        uri.host.endsWith('.sinaimg.cn') ||
        _imageExtension.hasMatch(uri.path));

bool isPostImageLink(Uri uri) {
  if (uri.host == 't.cn' || isPostImageUrl(uri)) return true;
  final unwrapped = unwrapWeiboInlineRedirectUrl(uri.toString());
  final target = unwrapped != null ? (Uri.tryParse(unwrapped) ?? uri) : uri;
  if (target.host == 't.cn' || isPostImageUrl(target)) return true;
  final host = target.host.toLowerCase();
  if (!_isWeiboHost(host)) return false;
  return host == 'photo.weibo.com' ||
      host.endsWith('.photo.weibo.com') ||
      target.path.toLowerCase().startsWith('/sinaurl') ||
      extractWeiboPicIdFromUri(target) != null;
}

String? _resolveEntityInlineImageUrl(
    Map<String, dynamic> entity, List<String> sources) {
  final candidates = <String>[
    for (final source in sources) source,
    for (final source in sources)
      if (unwrapWeiboInlineRedirectUrl(source) case final unwrapped?
          when unwrapped != source)
        unwrapped,
  ];
  for (final url in candidates) {
    final uri = Uri.tryParse(url);
    if (uri != null && isPostImageUrl(uri)) return url;
  }
  final picInfos = entity['pic_infos'];
  if (picInfos is Map) {
    for (final entry in picInfos.entries) {
      final image = _postImage(asMap(entry.value), picId: '${entry.key}');
      if (image != null) return image.viewerUrl;
    }
  }
  final picIds = entity['pic_ids'];
  if (picIds is List) {
    for (final entry in picIds) {
      final picId = _validWeiboPicId('$entry');
      final url = picId == null ? null : weiboImageFromPicId(picId)?.viewerUrl;
      if (url != null) return url;
    }
  }
  final entityPicId = _validWeiboPicId('${entity['pic_id'] ?? ''}');
  if (entityPicId != null) {
    final url = weiboImageFromPicId(entityPicId)?.viewerUrl;
    if (url != null) return url;
  }
  for (final url in candidates) {
    final uri = Uri.tryParse(url);
    if (uri == null) continue;
    final picId = extractWeiboPicIdFromUri(uri);
    if (picId != null) {
      final resolved = weiboImageFromPicId(picId)?.viewerUrl;
      if (resolved != null) return resolved;
    }
  }
  for (final url in candidates) {
    final uri = Uri.tryParse(url);
    if (uri != null && isPostImageLink(uri)) return url;
  }
  return null;
}

({String value, Map<String, String> links}) _labelShortLinks(
    String text, String markup, Map<String, dynamic> json,
    {required String parsed,
    required Map<(int, int), String> imageAnchors,
    required Map<(int, int), String> webAnchors,
    required bool standaloneVideo,
    Object? fallbackEntities,
    Map<String, dynamic> pageInfo = const {}}) {
  const shortPattern = r'https?://t\.cn/[A-Za-z0-9_-]+';
  final shortLink = RegExp(shortPattern, caseSensitive: false);
  bool isShort(String url) => Uri.parse(url).host == 't.cn';
  String linkKey(String url) => isShort(url) ? Uri.parse(url).path : url;

  final targets = <String, ({String label, String url, bool video})>{};
  final directImages = <String>{};
  final entityImages = <String>{};
  void registerEntities(Object? entities, {bool fallback = false}) {
    if (entities is! List) return;
    for (final entity in entities.map(asMap)) {
      final short = webUrl(entity['short_url']);
      final long = webUrl(entity['long_url']);
      final h5 = webUrl(entity['h5_target_url']);
      final label =
          plainText('${entity['url_title'] ?? entity['title'] ?? ''}');
      if (label.isEmpty) continue;
      if (label == postImageLinkLabel) {
        final sources = [long, h5, short].whereType<String>().toList();
        final url = _resolveEntityInlineImageUrl(entity, sources);
        if (url == null) continue;
        if (!fallback) entityImages.add(url);
        final target = (label: label, url: url, video: false);
        for (final source in sources) {
          final parsedSource = Uri.tryParse(source);
          if (parsedSource != null &&
              parsedSource.host != 't.cn' &&
              isPostImageLink(parsedSource)) {
            directImages.add(source);
          }
          for (final alias in {source, unwrapWeiboInlineRedirectUrl(source)}
              .whereType<String>()) {
            if (fallback) {
              targets.putIfAbsent(linkKey(alias), () => target);
            } else {
              targets[linkKey(alias)] = target;
            }
          }
        }
      } else {
        final sources = [short, long, h5].whereType<String>().toList();
        if (sources.isEmpty) continue;
        final url = long ?? h5 ?? short!;
        final video = entity['object_type'] == 'video' ||
            _isVideoPage(url) ||
            label.contains('微博视频');
        for (final source in sources) {
          targets.putIfAbsent(
            linkKey(source),
            () => (label: label, url: url, video: video),
          );
        }
      }
    }
  }

  registerEntities(json['url_struct']);
  registerEntities(fallbackEntities, fallback: true);
  for (final anchor in html.parseFragment(markup).querySelectorAll('a')) {
    final hrefAttr = anchor.attributes['href'];
    final dataUrlAttr = anchor.attributes['data-url'];
    final hrefUrl = webUrl(hrefAttr);
    final dataUrl = webUrl(dataUrlAttr);
    final unwrappedHref = unwrapWeiboInlineRedirectUrl(hrefUrl);
    final unwrappedData = unwrapWeiboInlineRedirectUrl(dataUrl);
    final sources =
        {hrefUrl, dataUrl, unwrappedHref, unwrappedData}.whereType<String>();
    if ([hrefAttr, dataUrlAttr, ...sources].any((value) =>
        isMentionAnchorHref(value) || superTopicContainerId(value) != null)) {
      continue;
    }
    final image = _postImageAnchor(anchor);
    final nonShort = [unwrappedHref, unwrappedData]
        .whereType<String>()
        .where((url) => !isShort(url))
        .firstOrNull;
    final resolvedUrl = image ?? nonShort ?? hrefUrl ?? dataUrl;
    if (resolvedUrl == null) continue;
    final label =
        image == null ? plainText(anchor.innerHtml).trim() : postImageLinkLabel;
    if (image != null) {
      directImages.addAll(sources.where((url) => !isShort(url)));
    }
    if (label.isEmpty || shortLink.hasMatch(label)) continue;
    final target =
        (label: label, url: resolvedUrl, video: label.contains('微博视频'));
    for (final source in {...sources, resolvedUrl}) {
      targets.putIfAbsent(linkKey(source), () => target);
    }
  }
  final pageTitle =
      _embedText(pageInfo['content1']) ?? _embedText(pageInfo['page_title']);
  if (pageTitle != null &&
      !const {'微博视频', '查看视频', postImageLinkLabel}.contains(pageTitle)) {
    for (final url in [
      webUrl(pageInfo['page_url']),
      webUrl(pageInfo['short_url']),
      webUrl(asMap(pageInfo['media_info'])['h5_url']),
    ].whereType<String>().where(isShort)) {
      targets.putIfAbsent(
          linkKey(url), () => (label: pageTitle, url: url, video: false));
    }
  }
  final output = StringBuffer();
  final links = <String, String>{};
  var cursor = 0;
  final pattern = directImages.isEmpty
      ? shortLink
      : RegExp(
          [
            ...directImages.map(RegExp.escape),
            shortPattern,
          ].join('|'),
          caseSensitive: false);
  for (final match in pattern.allMatches(text)) {
    final short = match[0]!;
    final target = targets[linkKey(short)];
    if (target == null) continue;
    if (standaloneVideo && target.video && text.trim() == short) {
      return (value: '', links: const {});
    }
    output.write(text.substring(cursor, match.start));
    final start = output.length;
    output.write(target.label);
    links['$start:${output.length}'] = target.url;
    cursor = match.end;
  }
  output.write(text.substring(cursor));
  final value = output.toString();
  void mergeAnchorMap(Map<(int, int), String> anchors,
      {bool imageOnly = false}) {
    for (final MapEntry(key: (start, end), value: url) in anchors.entries) {
      // HTML offsets can only be reused where the rendered prefix agrees.
      if (end <= value.length &&
          end <= parsed.length &&
          value.startsWith(parsed.substring(0, end))) {
        final target = targets[linkKey(url)];
        final resolved = imageOnly
            ? (target?.label == postImageLinkLabel ? target!.url : url)
            : (Uri.parse(url).host == 't.cn' && target != null
                ? target.url
                : url);
        links.putIfAbsent('$start:$end', () => resolved);
      }
    }
  }

  mergeAnchorMap(imageAnchors, imageOnly: true);
  mergeAnchorMap(webAnchors);
  if (links.isEmpty && entityImages.length == 1) {
    final start = value.indexOf(postImageLinkLabel);
    if (start >= 0 && start == value.lastIndexOf(postImageLinkLabel)) {
      links['$start:${start + postImageLinkLabel.length}'] =
          entityImages.single;
    }
  }
  for (final entry in extractBareWebLinks(value, existing: links).entries) {
    links.putIfAbsent(entry.key, () => entry.value);
  }
  return (value: value, links: Map.unmodifiable(links));
}

String _videoTitle(Object? value) {
  final title = value is String ? plainText(value) : '';
  return title.isEmpty ? '微博视频' : title;
}

/// Only web links are navigable. Relative links belong to the mobile site.
String? webUrl(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  final raw = value.trim();
  if (RegExp(r'[\x00-\x20\\]').hasMatch(raw)) return null;
  final normalized = raw.startsWith('//')
      ? 'https:$raw'
      : raw.startsWith('/')
          ? 'https://m.weibo.cn$raw'
          : raw;
  final uri = Uri.tryParse(normalized);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      !['http', 'https'].contains(uri.scheme)) return null;
  return uri.toString();
}

/// Validates a media URL and upgrades cleartext HTTP to HTTPS so Android/iOS
/// players, disk caching, and Sina CDN referer checks all accept it.
String? mediaUrl(Object? value) {
  final url = webUrl(value);
  if (url == null) return null;
  final uri = Uri.parse(url);
  return uri.scheme == 'http' ? uri.replace(scheme: 'https').toString() : url;
}

String? normalizePostMediaType(Object? value) {
  if (value is! String) return null;
  final normalized = value.trim().toLowerCase();
  if (normalized.isEmpty) return null;
  if (normalized == 'live_photo') return 'livephoto';
  return normalized;
}

bool isLikelyLivePhotoVideoUrl(String? url) {
  if (url == null) return false;
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  return uri.host.toLowerCase().startsWith('livephoto.') ||
      uri.path.toLowerCase().endsWith('.mov');
}

bool isHlsUrl(String? url) =>
    url != null &&
    Uri.tryParse(url)?.path.toLowerCase().endsWith('.m3u8') == true;

bool isFlvUrl(String? url) =>
    url != null &&
    Uri.tryParse(url)?.path.toLowerCase().endsWith('.flv') == true;

bool isVideoStreamUrlExpired(
  String? rawUrl, {
  DateTime? now,
  Duration margin = const Duration(seconds: 30),
}) {
  if (rawUrl == null || rawUrl.isEmpty) return false;
  final uri = Uri.tryParse(rawUrl);
  if (uri == null) return false;
  try {
    String? rawExpires;
    for (final entry in uri.queryParameters.entries) {
      if (entry.key.toLowerCase() == 'expires') {
        rawExpires = entry.value.trim();
        break;
      }
    }
    if (rawExpires == null || rawExpires.isEmpty) return false;
    final epochSeconds = int.tryParse(rawExpires);
    if (epochSeconds == null || epochSeconds <= 0) return false;
    final currentSeconds =
        (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    return epochSeconds <= currentSeconds + margin.inSeconds;
  } on FormatException {
    return false;
  } on ArgumentError {
    return false;
  }
}

bool _isGifUrl(String? url) =>
    url != null &&
    Uri.tryParse(url)?.path.toLowerCase().endsWith('.gif') == true;

bool _isVideoPage(String url) {
  final uri = Uri.parse(url);
  return (uri.host == 'video.weibo.com' && uri.path == '/show') ||
      (['weibo.com', 'www.weibo.com'].contains(uri.host) &&
          uri.path.startsWith('/tv/show/')) ||
      (uri.host == 'm.weibo.cn' && uri.path.startsWith('/s/video/'));
}

String? _videoObjectId(String? url) {
  if (url == null || !_isVideoPage(url)) return null;
  final uri = Uri.parse(url);
  try {
    final value = uri.queryParameters['fid'] ??
        uri.queryParameters['object_id'] ??
        (uri.path.startsWith('/tv/show/') && uri.pathSegments.isNotEmpty
            ? uri.pathSegments.last
            : null);
    return value != null && value.isNotEmpty ? value : null;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

class FeedPage {
  const FeedPage({required this.posts, this.next});

  final List<WeiboPost> posts;
  final FeedCursor? next;

  factory FeedPage.fromJson(Map<String, dynamic> json) {
    requireSuccess(json);
    final data = asMap(json['data']);
    if (data['cards'] is! List &&
        data['statuses'] is! List &&
        data['trends'] is! List) {
      throw const FeedException(Copy.unableToFindPostsInTheResponse);
    }
    final posts = <String, WeiboPost>{};
    Object? firstParseError;
    void collect(Object? value) {
      if (value is List) {
        for (final item in value) {
          collect(item);
        }
      } else if (value is Map) {
        final item = asMap(value);
        final mblog = asMap(item['mblog']);
        if (mblog.isNotEmpty) {
          collect(mblog);
        } else if ((item['id'] != null || item['idstr'] != null) &&
            (item['text'] != null || item['text_raw'] != null)) {
          try {
            final post = WeiboPost.fromJson(item);
            if (post.id.isNotEmpty) posts.putIfAbsent(post.id, () => post);
          } catch (error) {
            if (error is FeedException) rethrow;
            firstParseError ??= error;
          }
        } else {
          collect(item['card_group']);
          collect(item['feeds']);
        }
      }
    }

    collect(data['trends']);
    collect(data['cards'] ?? data['statuses']);
    if (posts.isEmpty && firstParseError != null) {
      throw firstParseError!;
    }
    final info = asMap(data['cardlistInfo']);
    final since = '${info['since_id'] ?? ''}';
    final page = integer(data['page'] ?? info['page']);
    final max = '${data['max_id'] ?? ''}';
    FeedCursor? next;
    if (posts.isNotEmpty) {
      if (since.isNotEmpty && since != '0') {
        next = FeedCursor(Map.unmodifiable({'since_id': since}));
      } else if (page != null && page > 0) {
        next = FeedCursor(Map.unmodifiable({'page': '$page'}));
      } else if (max.isNotEmpty && max != '0') {
        next = FeedCursor(Map.unmodifiable({'max_id': max}));
      }
    }
    return FeedPage(posts: List.unmodifiable(posts.values), next: next);
  }
}

void requireSuccess(
  Map<String, dynamic> json, {
  String? endpoint,
  String? source,
}) {
  if (json['ok'] == 1 || json['ok'] == true) return;
  final errno = integer(json['errno'] ?? json['error_code']);
  final ok = DiagnosticLog.numericCode(json['ok']);
  final code = errno ?? ok;
  final rateLimited = restrictedResponse(json);
  final needsSession =
      json['ok'] == -100 || json['ok'] == '-100' || json['url'] != null;
  final safeEndpoint = DiagnosticLog.sanitizePath(endpoint);
  final kind = rateLimited
      ? FeedErrorKind.rateLimited
      : needsSession
          ? FeedErrorKind.sessionExpired
          : FeedErrorKind.invalidResponse;
  throw FeedException(
    needsSession
        ? Copy.pleaseLogInAgainOrCompleteVerification
        : rateLimited
            ? Copy.weiboRateLimitedTryAgainLater
            : Copy.noUsableContentReturnedTryAgainLater,
    needsSession: needsSession,
    rateLimited: rateLimited,
    kind: kind,
    weiboCode: code,
    endpoint: safeEndpoint,
    source: source,
  );
}

FeedException classifyUnexpectedError(
  Object error, {
  required Object fallbackMessage,
  String? endpoint,
  String? source,
  DiagnosticLog? diagnostics,
  DiagnosticEvent event = DiagnosticEvent.feed,
  DiagnosticTarget? target,
}) {
  if (error is FeedException) {
    return error.withContext(endpoint: endpoint, source: source);
  }
  final safeEndpoint = DiagnosticLog.sanitizePath(endpoint);
  final safeType =
      DiagnosticLog.sanitizeErrorType('${error.runtimeType}') ?? 'Error';
  final diagSource = switch (source) {
    'mobile' => DiagnosticSource.mobile,
    'desktop' => DiagnosticSource.desktop,
    'search' => DiagnosticSource.search,
    'webim' => DiagnosticSource.webim,
    _ => null,
  };
  if (error is TimeoutException) {
    diagnostics?.record(
      event,
      DiagnosticOutcome.timedOut,
      target: target,
      source: diagSource,
      path: safeEndpoint,
      reason: DiagnosticReason.timeout,
      stage: DiagnosticStage.request,
      errorType: safeType,
    );
    return FeedException(
      Copy.requestTimedOutCheckYourConnectionAnd,
      kind: FeedErrorKind.timeout,
      endpoint: safeEndpoint,
      source: source,
      errorType: safeType,
    );
  }
  if (error is SocketException ||
      error is HandshakeException ||
      error is HttpException) {
    diagnostics?.record(
      event,
      DiagnosticOutcome.failed,
      target: target,
      source: diagSource,
      path: safeEndpoint,
      reason: DiagnosticReason.network,
      stage: DiagnosticStage.request,
      errorType: safeType,
    );
    return FeedException(
      Copy.unableToConnectToWeiboCheckYour,
      kind: FeedErrorKind.network,
      endpoint: safeEndpoint,
      source: source,
      errorType: safeType,
    );
  }
  if (error is FormatException || error is Error) {
    diagnostics?.record(
      event,
      DiagnosticOutcome.parseError,
      target: target,
      source: diagSource,
      path: safeEndpoint,
      reason: DiagnosticReason.parseError,
      stage: DiagnosticStage.parse,
      errorType: safeType,
    );
    return FeedException(
      Copy.unableToParseResponseTryAgain,
      kind: FeedErrorKind.parseError,
      endpoint: safeEndpoint,
      source: source,
      errorType: safeType,
    );
  }
  diagnostics?.record(
    event,
    DiagnosticOutcome.failed,
    target: target,
    source: diagSource,
    path: safeEndpoint,
    reason: DiagnosticReason.unknown,
    errorType: safeType,
  );
  return FeedException(
    fallbackMessage,
    kind: FeedErrorKind.unknown,
    endpoint: safeEndpoint,
    source: source,
    errorType: safeType,
  );
}

Map<String, dynamic> asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};

bool? weiboFlag(Object? value) => switch (value) {
      true || 1 || '1' => true,
      false || 0 || '0' => false,
      _ => null,
    };

int? integer(Object? value) => value is int ? value : int.tryParse('$value');

String? imageUrl(Object? value) {
  if (value is! String || value.isEmpty) return null;
  final normalized = value.startsWith('//') ? 'https:$value' : value;
  final uri = Uri.tryParse(normalized);
  if (uri == null ||
      uri.host.isEmpty ||
      _isMalformedSinaimgUri(uri) ||
      uri.userInfo.isNotEmpty ||
      !['http', 'https'].contains(uri.scheme)) return null;
  return uri.replace(scheme: 'https').toString();
}

String? _postImageAnchor(dom.Element anchor) {
  final label = anchor.querySelector('.surl-text')?.text ?? anchor.text;
  if (label.trim() != postImageLinkLabel) return null;
  final attrPicId = _validWeiboPicId(
    anchor.attributes['data-pid'] ??
        anchor.attributes['pic-id'] ??
        anchor.attributes['pic_id'],
  );
  if (attrPicId != null) {
    final direct = weiboImageFromPicId(attrPicId)?.viewerUrl;
    if (direct != null) return direct;
  }
  for (final attr in [
    anchor.attributes['href'],
    anchor.attributes['data-url']
  ]) {
    final rawUrl = webUrl(attr);
    if (rawUrl == null) continue;
    final unwrapped = unwrapWeiboInlineRedirectUrl(rawUrl) ?? rawUrl;
    final uri = Uri.tryParse(unwrapped);
    if (uri == null || !isPostImageLink(uri)) continue;
    final picId = extractWeiboPicIdFromUri(uri);
    if (picId != null) {
      final direct = weiboImageFromPicId(picId)?.viewerUrl;
      if (direct != null) return direct;
    }
    return unwrapped;
  }
  return null;
}

String plainText(String value,
    {Map<String, String>? emojiImages,
    Map<(int, int), String>? imageAnchors,
    Map<(int, int), String>? webAnchors}) {
  final output = StringBuffer();
  final anchors = <int, String>{};
  final rawWebAnchors = <(int, int, String)>[];
  void visit(dom.Node node, [StringBuffer? target]) {
    final buf = target ?? output;
    if (node is dom.Text) {
      buf.write(node.data);
    } else if (node is dom.Element) {
      if (node.localName == 'script' || node.localName == 'style') return;
      final url = imageAnchors != null && node.localName == 'a'
          ? _postImageAnchor(node)
          : null;
      if (url != null) {
        if (target == null) anchors[buf.length] = url;
        buf.write(postImageLinkLabel);
      } else if (node.localName == 'a') {
        final hrefAttr = node.attributes['href'];
        final dataUrlAttr = node.attributes['data-url'];
        final resolvedUrl = webUrl(hrefAttr) ?? webUrl(dataUrlAttr);
        final isSuperTopicAnchor = superTopicContainerId(hrefAttr) != null ||
            superTopicContainerId(dataUrlAttr) != null ||
            superTopicContainerId(resolvedUrl) != null;
        if (isSuperTopicAnchor) {
          final labelBuf = StringBuffer();
          for (final child in node.nodes) {
            visit(child, labelBuf);
          }
          final rawLabel = labelBuf.toString();
          final visible = rawLabel.trim();
          if (visible.isNotEmpty &&
              !(visible.startsWith('#') && visible.endsWith('#'))) {
            var base = visible;
            if (base.endsWith('[超话]') && base.length > 4) {
              base = base.substring(0, base.length - 4).trim();
            } else if (base.endsWith('超话') && base.length > 2) {
              base = base.substring(0, base.length - 2).trim();
            }
            buf.write(base == '超话' || base.isEmpty ? '#超话#' : '#$base[超话]#');
          } else {
            buf.write(rawLabel);
          }
        } else if (webAnchors != null && target == null) {
          final rawStart = buf.length;
          for (final child in node.nodes) {
            visit(child, buf);
          }
          final rawEnd = buf.length;
          if (resolvedUrl != null &&
              !isMentionAnchorHref(hrefAttr) &&
              !isMentionAnchorHref(dataUrlAttr)) {
            final visible = buf.toString().substring(rawStart, rawEnd).trim();
            final uri = Uri.tryParse(resolvedUrl);
            final isFullTextLink =
                const {'全文', '查看全文', '展开全文'}.contains(visible) &&
                    uri != null &&
                    RegExp(r'^/(?:status|detail)/').hasMatch(uri.path);
            final isTopicSearch = RegExp(r'^#[^#\n]+#$').hasMatch(visible) &&
                isWeiboTopicSearchUri(uri);
            if (visible.isNotEmpty && !isFullTextLink && !isTopicSearch) {
              rawWebAnchors.add((rawStart, rawEnd, resolvedUrl));
            }
          }
        } else {
          for (final child in node.nodes) {
            visit(child, buf);
          }
        }
      } else if (node.localName == 'img') {
        final alt = node.attributes['alt'] ?? '';
        buf.write(alt);
        final token = alt.trim();
        if (emojiImages != null &&
            emojiImages.length < 100 &&
            EmojiCatalog.isToken(token)) {
          final url = EmojiCatalog.allowedUrl(node.attributes['src']);
          if (url != null) emojiImages.putIfAbsent(token, () => url);
        }
      } else if (node.localName == 'br') {
        buf.writeln();
      } else {
        for (final child in node.nodes) {
          visit(child, buf);
        }
        if (['p', 'div', 'li'].contains(node.localName)) buf.writeln();
      }
    }
  }

  for (final node in html.parseFragment(value).nodes) {
    visit(node);
  }
  final raw = output.toString();
  final newlines = RegExp(r'\n{3,}');
  String normalize(String text) => text.replaceAll(newlines, '\n\n');
  final normalized = normalize(raw);
  final trimmed = normalized.trim();
  if (anchors.isNotEmpty || rawWebAnchors.isNotEmpty) {
    final leading = normalized.length - normalized.trimLeft().length;
    for (final entry in anchors.entries) {
      final start = normalize(raw.substring(0, entry.key)).length - leading;
      if (start >= 0 && start + postImageLinkLabel.length <= trimmed.length) {
        imageAnchors![(start, start + postImageLinkLabel.length)] = entry.value;
      }
    }
    for (final (rawStart, rawEnd, linkUrl) in rawWebAnchors) {
      final segment = raw.substring(rawStart, rawEnd);
      final leadTrim = segment.length - segment.trimLeft().length;
      final trailTrim = segment.length - segment.trimRight().length;
      final adjustedStart = rawStart + leadTrim;
      final adjustedEnd = rawEnd - trailTrim;
      if (adjustedStart >= adjustedEnd) continue;
      final start = normalize(raw.substring(0, adjustedStart)).length - leading;
      final end = normalize(raw.substring(0, adjustedEnd)).length - leading;
      if (start >= 0 &&
          start < end &&
          end <= trimmed.length &&
          !(imageAnchors?.containsKey((start, end)) ?? false)) {
        webAnchors![(start, end)] = linkUrl;
      }
    }
  }
  return trimmed;
}

DateTime? parseWeiboTime(String value) {
  final match = RegExp(
          r'^\w{3} (\w{3})\s+(\d{1,2}) (\d{2}):(\d{2}):(\d{2}) ([+-])(\d{2})(\d{2}) (\d{4})$')
      .firstMatch(value);
  if (match == null) return DateTime.tryParse(value);
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];
  final month = months.indexOf(match[1]!);
  if (month < 0) return null;
  final local = DateTime.utc(
      int.parse(match[9]!),
      month + 1,
      int.parse(match[2]!),
      int.parse(match[3]!),
      int.parse(match[4]!),
      int.parse(match[5]!));
  final offset = Duration(
      minutes: (int.parse(match[7]!) * 60 + int.parse(match[8]!)) *
          (match[6] == '+' ? 1 : -1));
  return local.subtract(offset);
}

Object formatWeiboTime(String raw, {DateTime? parsed}) {
  final date = (parsed ?? parseWeiboTime(raw.trim()))?.toLocal();
  if (date == null) {
    if (raw.trim() == '刚刚') return Copy.justNow;
    final relative = RegExp(r'^(\d+)(分钟前|小时前|天前)$').firstMatch(raw.trim());
    if (relative == null) return raw;
    return CopyMessage(
        switch (relative[2]) {
          '分钟前' => Copy.message0minago,
          '小时前' => Copy.message0hrago,
          _ => Copy.message0daysago,
        },
        [relative[1]!]);
  }
  final now = DateTime.now();
  String two(int value) => '$value'.padLeft(2, '0');
  final clock = '${two(date.hour)}:${two(date.minute)}';
  if (date.year == now.year && date.month == now.month && date.day == now.day)
    return CopyMessage(Copy.todayAt, [clock]);
  return '${date.year == now.year ? '' : '${date.year}-'}${two(date.month)}-${two(date.day)} $clock';
}

String? _nonEmptyEmbedValue(String? value) =>
    value == null || value.trim().isEmpty ? null : value;

String? _normalizedEmbedUrl(String? url) {
  final value = _nonEmptyEmbedValue(url)?.trim();
  if (value == null) return null;
  return (webUrl(value) ?? value)
      .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
      .replaceFirstMapped(RegExp(r'^([^?#]*?)/+([?#].*)?$'),
          (match) => '${match[1]}${match[2] ?? ''}');
}

class PostArticle {
  const PostArticle({
    required this.title,
    this.summary,
    this.author,
    this.coverUrl,
    this.id,
    this.url,
    this.webOnly = false,
  });

  final String title;
  final String? summary, author, coverUrl, id, url;

  final bool webOnly;

  bool matches(PostArticle other) {
    final ownId = _nonEmptyEmbedValue(id);
    final otherId = _nonEmptyEmbedValue(other.id);
    final ownUrl = _normalizedEmbedUrl(url);
    final otherUrl = _normalizedEmbedUrl(other.url);
    if (ownId != null && ownId == otherId ||
        ownUrl != null && ownUrl == otherUrl) {
      return true;
    }
    if (ownId != null && otherId != null ||
        ownUrl != null && otherUrl != null) {
      return false;
    }
    return title.trim().toLowerCase() == other.title.trim().toLowerCase();
  }

  PostArticle withFallback(PostArticle other) => PostArticle(
        title: _nonEmptyEmbedValue(title) ?? other.title,
        summary: _nonEmptyEmbedValue(summary) ?? other.summary,
        author: _nonEmptyEmbedValue(author) ?? other.author,
        coverUrl: _nonEmptyEmbedValue(coverUrl) ?? other.coverUrl,
        id: _nonEmptyEmbedValue(id) ?? other.id,
        url: _nonEmptyEmbedValue(url) ?? other.url,
        webOnly: webOnly,
      );

  static PostArticle? fromPage(Map<String, dynamic> page,
      {Map<String, dynamic> status = const {}}) {
    if (page['object_type'] != 'article' && page['type'] != 'article') {
      return null;
    }
    final title =
        _embedText(page['content1']) ?? _embedText(page['page_title']);
    if (title == null) return null;
    var url = webUrl(page['page_url']);
    final links = status['url_struct'];
    if (articleIdFromUrl(Uri.tryParse(url ?? '')) == null && links is List) {
      String? fallback;
      String? resolved;
      for (final link in links.map(asMap)) {
        final samePage =
            page['page_id'] != null && link['page_id'] == page['page_id'];
        if (!samePage && (url == null || webUrl(link['short_url']) != url)) {
          continue;
        }
        for (final field in ['long_url', 'h5_target_url']) {
          final candidate = webUrl(link[field]);
          if (candidate == null) continue;
          fallback ??= candidate;
          if (articleIdFromUrl(Uri.tryParse(candidate)) != null) {
            resolved = candidate;
            break;
          }
        }
        if (resolved != null) break;
      }
      url = resolved ?? url ?? fallback;
    }
    final id = articleIdFromUrl(Uri.tryParse(url ?? '')) ??
        _articleId(page['page_id']) ??
        _articleId(page['object_id']);
    return PostArticle(
      title: title,
      summary: _embedText(page['content2']) ??
          _embedText(page['content2_html']) ??
          _embedText(page['page_desc']),
      author: _embedText(page['author_name']) ??
          _embedText(asMap(page['author'])['screen_name']) ??
          _embedText(asMap(page['user'])['screen_name']),
      coverUrl: imageUrl(asMap(page['page_pic'])['url']) ??
          imageUrl(page['page_pic']),
      id: id,
      // Do not block native authenticated article loading on mblog_vip_type & 2;
      // the logged-in server response determines unlocked vs locked + preview.
      webOnly: false,
      url: url ??
          (id == null ? null : 'https://weibo.com/ttarticle/p/show?id=$id'),
    );
  }
}

String? _articleId(Object? value) {
  final raw = '${value ?? ''}'.replaceFirst(RegExp(r'^1022:'), '');
  return RegExp(r'^[0-9]{10,32}$').hasMatch(raw) ? raw : null;
}

String? articleIdFromUrl(Uri? uri) {
  try {
    if (uri == null || uri.userInfo.isNotEmpty) return null;
    final https = uri.scheme == 'https' && uri.port == 443;
    final http = uri.scheme == 'http' && uri.port == 80;
    if (!https && !http) return null;
    if (uri.host == 'card.weibo.com') {
      final match =
          RegExp(r'^/article/m/show/id/([0-9]+)$').firstMatch(uri.path);
      return _articleId(match?[1]);
    }
    if (uri.host == 'media.weibo.cn' && uri.path == '/article') {
      return _articleId(uri.queryParameters['id']);
    }
    if (const {'weibo.com', 'www.weibo.com', 'm.weibo.cn'}.contains(uri.host)) {
      final geoMatch =
          RegExp(r'^/ttarticle/x/m/geoshow/id/([0-9]+)$').firstMatch(uri.path);
      if (geoMatch != null) return _articleId(geoMatch[1]);
      if (const {'/ttarticle/p/show', '/ttarticle/x/m/show'}
          .contains(uri.path)) {
        final queryId = uri.queryParameters['id'];
        if (queryId != null) return _articleId(queryId);
        if (uri.path == '/ttarticle/x/m/show') {
          return _articleId(RegExp(r'^/?(?:.*&)?id=([0-9]+)(?:&|$)')
              .firstMatch(uri.fragment)?[1]);
        }
      }
    }
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
  return null;
}

Map<String, dynamic>? articleDetailData(String source) {
  final payload = jsonDecode(source);
  if (payload is! Map ||
      (payload['code'] != '100000' && payload['code'] != 100000) ||
      payload['data'] is! Map) {
    return null;
  }
  return asMap(payload['data']);
}

bool articleDetailIsLocked(Map<String, dynamic> data) {
  final payInfo = asMap(data['pay_info']);
  final payUnlocked = weiboFlag(data['pay_status']) == true ||
      weiboFlag(payInfo['member']) == true ||
      weiboFlag(payInfo['free_read']) == true;
  return ((weiboFlag(data['is_pay']) == true ||
              weiboFlag(data['is_vclub']) == true) &&
          !payUnlocked) ||
      (weiboFlag(data['is_single_pay_new']) == true &&
          weiboFlag(data['single_pay_new_ispay']) != true) ||
      (weiboFlag(data['is_svip']) == true &&
          weiboFlag(data['is_svip_pay']) != true);
}

/// Parses `#vplus_payread`'s `action-data` JSON payload if present.
Map<String, dynamic> vplusPayreadData(dom.Document document) {
  final vplus = document.querySelector('#vplus_payread');
  final rawAction = vplus?.attributes['action-data'];
  if (rawAction == null || !rawAction.trim().startsWith('{')) return const {};
  try {
    return asMap(jsonDecode(rawAction));
  } catch (_) {
    return const {};
  }
}

class PostPoll {
  const PostPoll({
    required this.title,
    this.options = const [],
    this.participants,
    this.multiple,
    this.ended,
    this.expiresAt,
    this.remaining,
    this.url,
  });

  final String title;
  final List<PostPollOption> options;
  final int? participants;
  final bool? multiple, ended;
  final DateTime? expiresAt;
  final String? remaining, url;

  bool matches(PostPoll other) {
    final ownUrl = _normalizedEmbedUrl(url);
    return ownUrl != null && ownUrl == _normalizedEmbedUrl(other.url) ||
        title.trim().toLowerCase() == other.title.trim().toLowerCase();
  }

  PostPoll withFallback(PostPoll other) => PostPoll(
        title: _nonEmptyEmbedValue(title) ?? other.title,
        options: options.isNotEmpty ? options : other.options,
        participants: participants ?? other.participants,
        multiple: multiple ?? other.multiple,
        ended: ended ?? other.ended,
        expiresAt: expiresAt ?? other.expiresAt,
        remaining: _nonEmptyEmbedValue(remaining) ?? other.remaining,
        url: _nonEmptyEmbedValue(url) ?? other.url,
      );

  static PostPoll? fromPage(Map<String, dynamic> page, {String? postId}) {
    const kinds = {'vote', 'hudongvote'};
    if (!kinds.contains(page['type']) && !kinds.contains(page['object_type'])) {
      return null;
    }
    final card = asMap(page['card_info']);
    final nested = asMap(card['vote_object']);
    final direct = asMap(page['vote_object']);
    final vote = nested.isNotEmpty
        ? nested
        : direct.isNotEmpty
            ? direct
            : page;
    final title = _embedText(page['page_title']) ?? _embedText(vote['content']);
    if (title == null) return null;
    final rawOptions = vote['vote_list'];
    final expires = integer(vote['expire_date']);
    return PostPoll(
      title: title,
      options: List.unmodifiable([
        if (rawOptions is List)
          for (final option in rawOptions.map(asMap))
            if (_embedText(option['content']) case final label?)
              PostPollOption(
                text: label,
                votes: _nonNegative(option['part_num']),
                fraction: _pollFraction(option['part_ratio']),
              ),
      ]),
      participants: _nonNegative(vote['part_info']),
      multiple: weiboFlag(vote['is_multi_select']),
      ended: switch (integer(vote['state'])) {
        0 => true,
        1 => false,
        _ => null,
      },
      expiresAt: expires != null && expires > 0 && expires < 253402300800
          ? DateTime.fromMillisecondsSinceEpoch(expires * 1000, isUtc: true)
          : null,
      remaining: _embedText(vote['remaining_time']),
      url: webUrl(vote['target_url']) ??
          webUrl(page['page_url']) ??
          (postId != null && RegExp(r'^[1-9][0-9]*$').hasMatch(postId)
              ? 'https://m.weibo.cn/detail/$postId'
              : null),
    );
  }
}

class PostPollOption {
  const PostPollOption({required this.text, this.votes, this.fraction});

  final String text;
  final int? votes;
  final double? fraction;
}

String? _embedText(Object? value) {
  if (value is! String) return null;
  final text = plainText(value).trim();
  return text.isEmpty ? null : text;
}

int? _nonNegative(Object? value) {
  final number = integer(value);
  return number != null && number >= 0 ? number : null;
}

double? _pollFraction(Object? value) {
  final fraction = double.tryParse('$value');
  return fraction != null && fraction >= 0 && fraction <= 1 ? fraction : null;
}

/// Normalizes a Weibo IP location label ("发布于 北京", "来自广东" -> "北京").
String normalizeRegion(Object? value) {
  var text = plainText('${value ?? ''}').trim();
  text = text.replaceFirst(RegExp(r'^(发布于|来自)\s*'), '').trim();
  return text;
}

final _bareUrlPattern = RegExp(
  r'''https?://[^\s<>"'，。！？、；：）】《》「」]+''',
  caseSensitive: false,
);
final _bareUrlTrailingPunct = RegExp(r'[.,!?;:)\]]+$');

/// Scans [text] for bare `http(s)://...` URLs that do not overlap [existing]
/// `start:end` ranges, returning `start:end -> validatedUrl`.
Map<String, String> extractBareWebLinks(
  String text, {
  Map<String, String> existing = const {},
}) {
  if (!text.contains('http://') &&
      !text.contains('https://') &&
      !text.contains('HTTP://') &&
      !text.contains('HTTPS://')) {
    return const {};
  }
  final occupied = <(int, int)>[];
  for (final key in existing.keys) {
    final parts = key.split(':');
    if (parts.length != 2) continue;
    final a = int.tryParse(parts.first);
    final b = int.tryParse(parts.last);
    if (a != null && b != null && a < b) occupied.add((a, b));
  }
  final result = <String, String>{};
  for (final match in _bareUrlPattern.allMatches(text)) {
    final raw = match[0]!.replaceFirst(_bareUrlTrailingPunct, '');
    if (raw.isEmpty) continue;
    final start = match.start;
    final end = start + raw.length;
    if (occupied.any((range) => start < range.$2 && end > range.$1)) continue;
    final url = webUrl(raw);
    if (url == null) continue;
    result['$start:$end'] = url;
    occupied.add((start, end));
  }
  return result.isEmpty ? const {} : Map.unmodifiable(result);
}

/// Combines parsed HTML image/web anchors with bare URLs inside [text],
/// filtering out any anchor ranges truncated past `text.length`.
Map<String, String> combineTextLinks(
  String text, {
  Map<(int, int), String> imageAnchors = const {},
  Map<(int, int), String> webAnchors = const {},
}) {
  final links = <String, String>{
    for (final entry in imageAnchors.entries)
      if (entry.key.$1 >= 0 &&
          entry.key.$1 < entry.key.$2 &&
          entry.key.$2 <= text.length)
        '${entry.key.$1}:${entry.key.$2}': entry.value,
    for (final entry in webAnchors.entries)
      if (entry.key.$1 >= 0 &&
          entry.key.$1 < entry.key.$2 &&
          entry.key.$2 <= text.length)
        '${entry.key.$1}:${entry.key.$2}': entry.value,
  };
  for (final entry in extractBareWebLinks(text, existing: links).entries) {
    links.putIfAbsent(entry.key, () => entry.value);
  }
  return links.isEmpty ? const {} : Map.unmodifiable(links);
}

const _liveIdPattern = r'[0-9A-Za-z:_-]+';
const _liveRoomHosts = {'live.weibo.com', 'zhibo.weibo.com'};

bool _isWeiboLivePath(String path) =>
    path.startsWith('/l/wblive') || path == '/l/pc/anchor/live';

bool isWeiboLiveUri(Uri? uri) {
  if (uri == null || uri.userInfo.isNotEmpty) return false;
  if (uri.scheme == 'sinaweibo') return uri.host == 'wblive';
  if (!const {'http', 'https'}.contains(uri.scheme) ||
      (uri.hasPort && uri.port != (uri.scheme == 'https' ? 443 : 80))) {
    return false;
  }
  return _liveRoomHosts.contains(uri.host) ||
      (const {'weibo.com', 'www.weibo.com', 'm.weibo.cn'}.contains(uri.host) &&
          _isWeiboLivePath(uri.path));
}

/// Extracts the Weibo Live room ID (`live_id`, e.g. `1022:2321325373960371437702`)
/// from any recognized Weibo Live URL.
String? weiboLiveIdFromUrl(String? raw) {
  final normalized = webUrl(raw);
  if (normalized != null) {
    return weiboLiveIdFromUri(Uri.tryParse(normalized));
  }
  if (raw == null || RegExp(r'[\x00-\x20\\]').hasMatch(raw)) return null;
  final uri = Uri.tryParse(raw.trim());
  return weiboLiveIdFromUri(uri);
}

String? weiboLiveIdFromUri(Uri? uri) {
  if (uri == null || !isWeiboLiveUri(uri)) return null;
  String? candidate;
  try {
    if (uri.scheme == 'sinaweibo') {
      candidate = uri.queryParameters['live_id'] ?? uri.queryParameters['id'];
    } else {
      final path = uri.path;
      final roomMatch = RegExp(
        '^/l/wblive/(?:[pm]/)?(?:show|replay)/($_liveIdPattern)/?\$',
      ).firstMatch(path);
      if (roomMatch != null) {
        candidate = roomMatch[1];
      } else if (_isWeiboLivePath(path)) {
        candidate = uri.queryParameters['live_id'] ?? uri.queryParameters['id'];
      } else if (_liveRoomHosts.contains(uri.host)) {
        candidate = uri.queryParameters['live_id'] ??
            uri.queryParameters['id'] ??
            (uri.pathSegments.length == 1 ? uri.pathSegments.first : null);
      }
    }
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
  if (candidate == null) return null;
  final trimmed = candidate.trim();
  return RegExp('^$_liveIdPattern\$').hasMatch(trimmed) && trimmed.length >= 6
      ? trimmed
      : null;
}

class PostLive {
  const PostLive({
    required this.liveId,
    required this.title,
    this.author,
    this.coverUrl,
    this.pageUrl,
    this.status,
    this.isLive,
  });

  final String liveId;
  final String title;
  final String? author;
  final String? coverUrl;
  final String? pageUrl;
  final int? status;
  final bool? isLive;

  bool matches(PostLive other) => liveId == other.liveId;

  PostLive withFallback(PostLive other) {
    final ownTitle = _nonEmptyEmbedValue(title);
    final fallbackTitle = _nonEmptyEmbedValue(other.title);
    final preferFallbackTitle = ownTitle?.trim() == '微博直播' &&
        fallbackTitle != null &&
        fallbackTitle.trim() != '微博直播';
    return PostLive(
      liveId: liveId,
      title: preferFallbackTitle
          ? fallbackTitle
          : ownTitle ?? fallbackTitle ?? title,
      author: _nonEmptyEmbedValue(author) ?? other.author,
      coverUrl: _nonEmptyEmbedValue(coverUrl) ?? other.coverUrl,
      pageUrl: _nonEmptyEmbedValue(pageUrl) ?? other.pageUrl,
      status: status ?? other.status,
      isLive: isLive ?? other.isLive,
    );
  }

  static PostLive? fromPage(
    Map<String, dynamic> page, {
    Map<String, dynamic> status = const {},
  }) {
    if (page.isEmpty) return null;
    final type = '${page['type'] ?? ''}'.trim().toLowerCase();
    final objectType = '${page['object_type'] ?? ''}'.trim().toLowerCase();
    final pageUrl = webUrl(page['page_url']);
    var liveId = weiboLiveIdFromUrl(pageUrl);
    final isLivePage = type == 'live' || objectType == 'live' || liveId != null;
    if (!isLivePage) return null;
    if (liveId == null) {
      for (final raw in [page['object_id'], page['page_id']]) {
        final value = '${raw ?? ''}'.trim();
        if (RegExp(r'^\d+:\d+$').hasMatch(value)) {
          liveId = value;
          break;
        }
      }
    }
    var resolvedPageUrl = pageUrl;
    if (liveId == null && status['url_struct'] is List) {
      for (final entity in (status['url_struct'] as List).map(asMap)) {
        final longUrl =
            webUrl(entity['long_url']) ?? webUrl(entity['h5_target_url']);
        final id = weiboLiveIdFromUrl(longUrl);
        if (id != null) {
          liveId = id;
          resolvedPageUrl ??= longUrl;
          break;
        }
      }
    }
    if (liveId == null) return null;
    final media = asMap(page['media_info']);
    final user = asMap(page['user']);
    final statusUser = asMap(status['user']);
    final pic = page['page_pic'];
    final author = _embedText(media['author_name']) ??
        _embedText(user['screen_name']) ??
        _embedText(statusUser['screen_name']);
    final title = _embedText(media['live_title']) ??
        _embedText(page['content1']) ??
        _embedText(page['page_title']) ??
        _embedText(page['title']) ??
        (author != null ? '$author的微博直播' : '微博直播');
    final liveStatus = integer(
      media['live_status'] ?? page['live_status'] ?? media['status'],
    );
    final cover = imageUrl(pic is String ? pic : asMap(pic)['url']) ??
        imageUrl(media['cover']) ??
        imageUrl(page['cover']);
    return PostLive(
      liveId: liveId,
      title: title,
      author: author,
      coverUrl: cover,
      pageUrl: resolvedPageUrl ?? 'https://weibo.com/l/wblive/p/show/$liveId',
      status: liveStatus,
      isLive: liveStatus == null ? null : liveStatus == 1,
    );
  }
}
