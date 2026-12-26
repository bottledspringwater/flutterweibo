import 'package:flutterweibo/feed/feed_data.dart';

/// Single-pass equivalent of removing zero-width characters, normalizing
/// line endings, collapsing runs of spaces/tabs, then trimming.
String _normalizeFingerprintText(String input) {
  final length = input.length;
  final buffer = StringBuffer();
  var previousBlank = false;
  for (var i = 0; i < length; i++) {
    final unit = input.codeUnitAt(i);
    if ((unit >= 0x200B && unit <= 0x200D) || unit == 0xFEFF) continue;
    if (unit == 0x20 || unit == 0x09) {
      if (!previousBlank) buffer.writeCharCode(0x20);
      previousBlank = true;
      continue;
    }
    previousBlank = false;
    if (unit == 0x0D) {
      var next = i + 1;
      while (next < length) {
        final following = input.codeUnitAt(next);
        if ((following >= 0x200B && following <= 0x200D) ||
            following == 0xFEFF) {
          next++;
        } else {
          break;
        }
      }
      if (next < length && input.codeUnitAt(next) == 0x0A) i = next;
      buffer.writeCharCode(0x0A);
    } else {
      buffer.writeCharCode(unit);
    }
  }
  return buffer.toString().trim();
}

Map<String, String> _unmodifiableStringMap(Map<String, String> source) =>
    source.isEmpty ? const {} : Map<String, String>.unmodifiable(source);

Map<String, String> _mergeStringMaps(
  Map<String, String> base,
  Map<String, String> overlay,
) {
  if (base.isEmpty && overlay.isEmpty) return const {};
  if (overlay.isEmpty) return Map<String, String>.unmodifiable(base);
  if (base.isEmpty) return Map<String, String>.unmodifiable(overlay);
  return Map<String, String>.unmodifiable({...base, ...overlay});
}

class EditHistoryEntry {
  const EditHistoryEntry({
    required this.text,
    this.rawTime = '',
    this.createdAt,
    this.source = '',
    this.region = '',
    this.emojiImages = const {},
    this.mentionLinks = const {},
    this.superTopicLinks = const {},
    this.shortLinks = const {},
    List<PostImage> images = const [],
    List<String> imageUrls = const [],
  })  : _images = images,
        _legacyImageUrls = imageUrls;

  final String text;
  final String rawTime;
  final DateTime? createdAt;
  final String source;
  final String region;
  final Map<String, String> emojiImages;
  final Map<String, String> mentionLinks;
  final Map<String, String> superTopicLinks;
  final Map<String, String> shortLinks;
  final List<PostImage> _images;
  final List<String> _legacyImageUrls;

  List<PostImage> get images {
    if (_images.isNotEmpty) return _images;
    if (_legacyImageUrls.isEmpty) return const [];
    return List<PostImage>.unmodifiable([
      for (final url in _legacyImageUrls)
        if (url.isNotEmpty)
          PostImage(thumbnailUrl: url, fullUrl: url).withLargeFallback(),
    ]);
  }

  List<String> get imageUrls {
    if (_images.isNotEmpty) {
      return List<String>.unmodifiable(
        _images.map((img) => img.thumbnailUrl).where((u) => u.isNotEmpty),
      );
    }
    return _legacyImageUrls;
  }

  String get _fingerprint {
    final normalizedText = _normalizeFingerprintText(text);
    final imgs = images;
    String? lastPathSegment(String rawUrl) {
      final uri = Uri.tryParse(rawUrl);
      if (uri == null) return null;
      try {
        return uri.pathSegments.isNotEmpty ? uri.pathSegments.last : null;
      } on FormatException {
        return null;
      } on ArgumentError {
        return null;
      }
    }

    final imageKeys = imgs.isNotEmpty
        ? imgs.map((img) {
            if (img.picId != null && img.picId!.isNotEmpty) {
              return img.picId!;
            }
            return lastPathSegment(img.fullUrl) ?? img.fullUrl;
          })
        : imageUrls.map((url) => lastPathSegment(url) ?? url);
    return '$normalizedText\u0000${imageKeys.join('\u0001')}';
  }

  int get _richnessScore {
    var score = 0;
    if (source.isNotEmpty) score += 1;
    if (region.isNotEmpty) score += 1;
    score += emojiImages.length +
        mentionLinks.length +
        superTopicLinks.length +
        shortLinks.length;
    for (final img in _images) {
      score += 2;
      if (img.viewerUrl != img.thumbnailUrl ||
          img.fullUrl != img.thumbnailUrl) {
        score += 1;
      }
      if (img.liveVideoUrl != null) score += 1;
      if (img.width != null && img.height != null) score += 1;
      if (img.picId != null) score += 1;
    }
    return score;
  }

  /// Reconstructs a full [WeiboPost] representing this historical revision,
  /// inheriting author identity and structural attachments from [base].
  WeiboPost toPost(WeiboPost base) {
    final effectiveRawTime = rawTime.isNotEmpty ? rawTime : base.rawTime;
    final effectiveCreatedAt = rawTime.isNotEmpty
        ? (createdAt ?? parseWeiboTime(rawTime))
        : (createdAt ?? base.createdAt);
    return WeiboPost(
      id: base.id,
      author: base.author,
      identity: base.identity,
      text: text,
      emojiImages: _mergeStringMaps(base.emojiImages, emojiImages),
      superTopicLinks: _mergeStringMaps(base.superTopicLinks, superTopicLinks),
      mentionLinks: _mergeStringMaps(base.mentionLinks, mentionLinks),
      shortLinks: _mergeStringMaps(base.shortLinks, shortLinks),
      avatarUrl: base.avatarUrl,
      authorUid: base.authorUid,
      rawTime: effectiveRawTime,
      createdAt: effectiveCreatedAt,
      source: source.isNotEmpty ? source : base.source,
      region: region.isNotEmpty ? region : base.region,
      images: images,
      article: base.article,
      poll: base.poll,
      retweet: base.retweet,
      editCount: 0,
    );
  }

  Map<String, dynamic> toJson() {
    final resolvedImages = images;
    final resolvedUrls = imageUrls;
    return {
      'text': text,
      'raw_time': rawTime,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (source.isNotEmpty) 'source': source,
      if (region.isNotEmpty) 'region': region,
      if (emojiImages.isNotEmpty) 'emoji': emojiImages,
      if (mentionLinks.isNotEmpty) 'mention_links': mentionLinks,
      if (superTopicLinks.isNotEmpty) 'super_topic_links': superTopicLinks,
      if (shortLinks.isNotEmpty) 'short_links': shortLinks,
      if (resolvedUrls.isNotEmpty) 'images': resolvedUrls,
      if (resolvedImages.isNotEmpty)
        'image_items': [
          for (final img in resolvedImages)
            {
              'thumbnail': img.thumbnailUrl,
              'full': img.fullUrl,
              if (img.viewerUrl != img.fullUrl) 'viewer': img.viewerUrl,
              if (img.liveVideoUrl != null) 'live_video': img.liveVideoUrl,
              if (img.mediaType != null) 'media_type': img.mediaType,
              if (img.width != null) 'width': img.width,
              if (img.height != null) 'height': img.height,
              if (img.picId != null) 'pid': img.picId,
            },
        ],
    };
  }

  static Map<String, String> _stringMap(Object? raw) {
    final map = asMap(raw);
    if (map.isEmpty) return const {};
    return Map<String, String>.unmodifiable({
      for (final entry in map.entries)
        if (entry.value is String && (entry.value as String).isNotEmpty)
          entry.key: entry.value as String,
    });
  }

  factory EditHistoryEntry.fromJson(Map<String, dynamic> json) {
    final rawImageItems = json['image_items'];
    final parsedImages = <PostImage>[];
    if (rawImageItems is List) {
      for (final item in rawImageItems.map(asMap)) {
        final thumb = item['thumbnail'] as String? ?? '';
        final full = item['full'] as String? ?? thumb;
        if (thumb.isEmpty && full.isEmpty) continue;
        parsedImages.add(
          PostImage(
            thumbnailUrl: thumb.isNotEmpty ? thumb : full,
            fullUrl: full.isNotEmpty ? full : thumb,
            viewerUrl: item['viewer'] as String?,
            liveVideoUrl: item['live_video'] as String?,
            mediaType: item['media_type'] as String?,
            width: item['width'] as int?,
            height: item['height'] as int?,
            picId: item['pid'] as String?,
          ).withLargeFallback(),
        );
      }
    }
    final rawImages = json['images'];
    return EditHistoryEntry(
      text: '${json['text'] ?? ''}',
      rawTime: '${json['raw_time'] ?? ''}',
      createdAt: json['created_at'] is String
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
      source: '${json['source'] ?? ''}',
      region: '${json['region'] ?? ''}',
      emojiImages: _stringMap(json['emoji']),
      mentionLinks: _stringMap(json['mention_links']),
      superTopicLinks: _stringMap(json['super_topic_links']),
      shortLinks: _stringMap(json['short_links']),
      images: parsedImages.isEmpty
          ? const []
          : List<PostImage>.unmodifiable(parsedImages),
      imageUrls: rawImages is List
          ? List<String>.unmodifiable(rawImages.whereType<String>())
          : const [],
    );
  }

  factory EditHistoryEntry.fromPost(WeiboPost post) => EditHistoryEntry(
        text: post.text,
        rawTime: post.rawTime,
        createdAt: post.createdAt,
        source: post.source,
        region: post.region,
        emojiImages: _unmodifiableStringMap(post.emojiImages),
        mentionLinks: _unmodifiableStringMap(post.mentionLinks),
        superTopicLinks: _unmodifiableStringMap(post.superTopicLinks),
        shortLinks: _unmodifiableStringMap(post.shortLinks),
        images: post.images.isEmpty
            ? const []
            : List<PostImage>.unmodifiable(
                post.images.map((img) => img.withLargeFallback()),
              ),
      );
}

bool sameEditHistoryFingerprint(EditHistoryEntry a, EditHistoryEntry b) =>
    a._fingerprint == b._fingerprint;

List<EditHistoryEntry> mergeEditHistoryEntries(
    Iterable<EditHistoryEntry> items) {
  final merged = <EditHistoryEntry>[];
  final indexByFingerprint = <String, int>{};
  for (final item in items) {
    final fp = item._fingerprint;
    final existingIndex = indexByFingerprint[fp];
    if (existingIndex == null) {
      indexByFingerprint[fp] = merged.length;
      merged.add(item);
    } else if (item._richnessScore > merged[existingIndex]._richnessScore) {
      merged[existingIndex] = item;
    }
  }
  return merged;
}

List<EditHistoryEntry> parseEditHistoryResponse(Map<String, dynamic> json) {
  final data = asMap(json['data']);
  final rawList = json['statuses'] ??
      data['statuses'] ??
      data['list'] ??
      (json['data'] is List ? json['data'] : null);
  if (rawList is! List) return const [];
  final result = <EditHistoryEntry>[];
  for (final item in rawList) {
    final map = asMap(item);
    if (map.isEmpty) continue;
    final hasCreatedAt =
        map['created_at'] is String && (map['created_at'] as String).isNotEmpty;
    final editAt = map['edit_at'];
    final normalized = !hasCreatedAt && editAt is String && editAt.isNotEmpty
        ? {...map, 'created_at': editAt}
        : map;
    final post = WeiboPost.fromJson(normalized, includeRetweet: false);
    if (post.text.isEmpty && post.images.isEmpty) continue;
    result.add(EditHistoryEntry.fromPost(post));
  }
  if (result.isEmpty) return const [];
  return List.unmodifiable(result);
}

/// Fetches server-side edit revisions from desktop `/ajax/statuses/editHistory`.
Future<List<EditHistoryEntry>> fetchWeiboEditHistory(
  Future<Map<String, dynamic>> Function(Uri) getJson,
  String postId, {
  int maxPages = 5,
}) async {
  if (postId.isEmpty) return const [];
  final collected = <EditHistoryEntry>[];
  for (var page = 1; page <= maxPages; page++) {
    final json = await getJson(
      Uri.https('weibo.com', '/ajax/statuses/editHistory', {
        'mid': postId,
        'page': '$page',
      }),
    );
    final batch = parseEditHistoryResponse(json);
    if (batch.isEmpty) break;
    collected.addAll(batch);
    final total =
        integer(json['total']) ?? integer(asMap(json['data'])['total']);
    if (total == null || collected.length >= total) break;
  }
  if (collected.isEmpty) return const [];
  return List<EditHistoryEntry>.unmodifiable(
    mergeEditHistoryEntries(collected),
  );
}
