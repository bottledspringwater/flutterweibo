import '../../performance/fast_patterns.dart';
import 'post_video_model.dart';
import 'weibo_primitives_and_text.dart';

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

  // Galleries compare each immutable image against multiple siblings.
  static final _keys = Expando<Set<String>>();
  Set<String> get _assetKeys => _keys[this] ??= {
        if (picId?.isNotEmpty == true) 'sinaimg:$picId',
        for (final url in {thumbnailUrl, viewerUrl, fullUrl})
          if (mediaAssetKey(url) case final key?) key,
      };

  bool matches(PostImage other) {
    final hasId = picId?.isNotEmpty == true;
    final otherHasId = other.picId?.isNotEmpty == true;
    if (hasId && otherHasId) return picId == other.picId;
    final fullKey = mediaAssetKey(fullUrl);
    final otherFullKey = mediaAssetKey(other.fullUrl);
    if (!hasId &&
        !otherHasId &&
        fullKey != null &&
        otherFullKey != null &&
        fullKey != otherFullKey) {
      return false;
    }
    final keys = _assetKeys;
    return keys.isNotEmpty && other._assetKeys.any(keys.contains);
  }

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

PostImage? parsePostImageInfo(Map<String, dynamic> info,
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
      final id = parseMediaPicId(pic['pid'] ?? pic['pic_id']);
      final image = parsePostImageInfo({...asMap(infos[id]), ...pic},
              previewUrl: imageUrl(pic['url']), picId: id) ??
          (id == null ? null : weiboImageFromPicId(id));
      if (image != null) images.add(image);
    }
  }
  if (json['pic_ids'] is List) {
    final hasPics = images.isNotEmpty;
    for (final id in (json['pic_ids'] as List).toSet()) {
      final pid = parseMediaPicId(id);
      if (hasPics && (pid == null || images.any((pic) => pic.picId == pid))) {
        continue;
      }
      final image = parsePostImageInfo(asMap(infos['$id']), picId: pid) ??
          (pid == null ? null : weiboImageFromPicId(pid));
      if (image != null) images.add(image);
    }
  }
  if (images.isEmpty && json['pic_urls'] is List) {
    for (final raw in (json['pic_urls'] as List)) {
      final pic = asMap(raw);
      final pid = parseMediaPicId(pic['pic_id'] ?? pic['pid']);
      final image = parsePostImageInfo(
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
    final directPicId = parseMediaPicId(infos['pid'] ?? infos['pic_id']);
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
      final image =
          parsePostImageInfo(infos, picId: directPicId)?.withLargeFallback();
      if (image != null) images.add(image);
    } else {
      for (final entry in infos.entries) {
        final image = parsePostImageInfo(asMap(entry.value),
            picId: parseMediaPicId(entry.key));
        if (image != null) images.add(image);
      }
    }
  }
  if (images.isEmpty &&
      (json['thumbnail_pic'] != null ||
          json['bmiddle_pic'] != null ||
          json['original_pic'] != null)) {
    final image = parsePostImageInfo({
      'thumbnail_pic': json['thumbnail_pic'],
      'bmiddle_pic': json['bmiddle_pic'],
      'original_pic': json['original_pic'],
    })?.withLargeFallback();
    if (image != null) images.add(image);
  }
  return deduplicatePostMedia(images.map(PostMediaImage.new))
      .whereType<PostMediaImage>()
      .map((item) => item.image)
      .toList(growable: false);
}

String? parseMediaPicId(Object? value) => switch (value) {
      String id when id.isNotEmpty && id != '0' => id,
      int id when id > 0 => '$id',
      _ => null,
    };

String? mediaAssetKey(String? url) {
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
  if (segments.isEmpty || segments.last.isEmpty) return null;
  if (uri.host.endsWith('.sinaimg.cn') || uri.host.endsWith('.sinaimg.com')) {
    final last = segments.last;
    if (uri.hasQuery && !last.contains('.') && last.length < 16) {
      return 'sinaimg:${uri.path}?${uri.query}';
    }
    final id = last.split('.').first.split('&').first;
    return id.isEmpty ? null : 'sinaimg:$id';
  }
  return '${uri.host}${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
}

bool sameMediaAsset(String? a, String? b) {
  final asset = mediaAssetKey(a);
  return asset != null && asset == mediaAssetKey(b);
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
    List.unmodifiable(parsePostMedia(json)
        .items
        .whereType<PostMediaImage>()
        .map((item) => item.image));

List<PostMedia> deduplicatePostMedia(Iterable<PostMedia> items) {
  final result = <PostMedia>[];
  for (final item in items) {
    final index = result.indexWhere((existing) => switch ((existing, item)) {
          (PostMediaImage a, PostMediaImage b) => a.image.matches(b.image),
          (PostMediaVideo a, PostMediaVideo b) => a.video.matches(b.video),
          _ => false,
        });
    if (index < 0) {
      result.add(item);
    } else {
      final old = result[index];
      result[index] = switch (item) {
        PostMediaImage(:final image) =>
          PostMediaImage((old as PostMediaImage).image.withFallback(image)),
        PostMediaVideo(:final video) =>
          PostMediaVideo((old as PostMediaVideo).video.withFallback(video)),
      };
    }
  }
  return List.unmodifiable(result);
}

List<PostMedia> orderPostMedia(List<PostImage> images, List<PostVideo> videos) {
  final remaining = [...videos];
  return deduplicatePostMedia([
    for (final image in images)
      if (remaining.indexWhere((video) => video.matchesCover(image))
          case final index when index >= 0)
        PostMediaVideo(remaining.removeAt(index).withCover(image.thumbnailUrl))
      else if (!videos.any((video) => video.matchesCover(image)))
        PostMediaImage(image),
    for (final video in remaining) PostMediaVideo(video),
  ]);
}

({List<PostMedia> items, bool structured}) parsePostMedia(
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
          final id =
              parseMediaPicId(data['pic_id'] ?? data['pid'] ?? item['id']);
          final fallback = pictures
              .where((picture) => id != null && picture.picId == id)
              .firstOrNull;
          final image =
              parsePostImageInfo({...asMap(infos[id]), ...data}, picId: id);
          if (image != null) {
            mixed.add(PostMediaImage(
                fallback == null ? image : image.withFallback(fallback)));
          } else if (fallback != null) {
            mixed.add(PostMediaImage(fallback));
          }
        case 'video':
          final parsed = parsePageVideo(data);
          final video = videos.where(parsed.matches).firstOrNull ?? parsed;
          final cover = pictures.where(video.matchesCover).firstOrNull;
          if (video.hasSource || video.coverUrl != null || cover != null) {
            mixed.add(PostMediaVideo(
                cover == null ? video : video.withCover(cover.thumbnailUrl)));
          }
      }
    }
    if (mixed.isNotEmpty) {
      return (items: deduplicatePostMedia(mixed), structured: true);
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
    if (!isPositiveNumericId(id) ||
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

bool _isExactPerPostNotInterested(String name, Object? actionlog) {
  if (name == '对此条不感兴趣' || name == '不感兴趣') return true;
  if (actionlog is Map) {
    final unlikeType = '${actionlog['unLike_type'] ?? ''}'.trim();
    if (unlikeType == 'not_interest') return true;
    final ext = '${actionlog['ext'] ?? ''}';
    if (ext.contains('not_interest')) return true;
  } else if (actionlog is String && actionlog.contains('not_interest')) {
    return true;
  }
  return false;
}

PostNegativeFeedback? parsePostNegativeFeedback(Map<String, dynamic> json) {
  PostNegativeFeedback? fallback;
  for (final key in const [
    'mblog_feed_back_menus_format',
    'mblogFeedBackMenusFormat',
    'mblog_menus_new',
    'mblog_menus',
  ]) {
    final rawList = json[key];
    if (rawList is! List) continue;
    for (final raw in rawList) {
      final item = asMap(raw);
      final type = '${item['type'] ?? ''}';
      final name = '${item['name'] ?? ''}'.trim();
      if (type == 'mblog_menus_hide_status' && name == '不感兴趣') {
        final needBack = '${item['need_back'] ?? ''}'.trim();
        return PostNegativeFeedback(
          kind: PostNegativeFeedbackKind.menuBack,
          actionlog: item['actionlog'],
          menuKey: needBack.isEmpty ? '1' : needBack,
          label: name,
        );
      }
      final isThrowBatch = type == 'mblog_menus_no_interst' ||
          type == 'mblog_menus_no_interst_filter' ||
          ((name == '对此条不感兴趣' || name == '不感兴趣') && item['actionlog'] != null);
      if (isThrowBatch) {
        final candidate = PostNegativeFeedback(
          kind: PostNegativeFeedbackKind.throwBatch,
          actionlog: item['actionlog'],
          label: name.isEmpty ? null : name,
        );
        if (_isExactPerPostNotInterested(name, item['actionlog'])) {
          return candidate;
        }
        fallback ??= candidate;
      }
    }
    if (fallback != null) return fallback;
  }
  final menus = json['menus'];
  if (menus is List) {
    for (final raw in menus) {
      final item = asMap(raw);
      final type = '${item['type'] ?? ''}';
      final name = '${item['name'] ?? ''}'.trim();
      if (name == '今日不再出现此类内容' && item['actionlog'] != null) {
        return PostNegativeFeedback(
          kind: PostNegativeFeedbackKind.negativesUpdate,
          actionlog: item['actionlog'],
          label: name,
        );
      }
      if (type == 'mblog_menus_no_interst' ||
          type == 'mblog_menus_no_interst_filter' ||
          ((name == '对此条不感兴趣' || name == '不感兴趣') &&
              item['actionlog'] != null)) {
        final candidate = PostNegativeFeedback(
          kind: PostNegativeFeedbackKind.throwBatch,
          actionlog: item['actionlog'],
          label: name.isEmpty ? null : name,
        );
        if (_isExactPerPostNotInterested(name, item['actionlog'])) {
          return candidate;
        }
        fallback ??= candidate;
      }
    }
  }
  return fallback;
}

bool _isGifUrl(String? url) =>
    url != null &&
    Uri.tryParse(url)?.path.toLowerCase().endsWith('.gif') == true;
