import 'dart:math' as math;

import 'feed_data.dart';
import 'models/post_image_media.dart' show parseMediaPicId;
import '../identity/user_identity.dart';
import '../text/text_offsets.dart';

WeiboPost applyPostFavorite(WeiboPost original, PostFavorite favorite) =>
    postFromSnapshot({
      ...postToSnapshot(original),
      'favorited': favorite.favorited,
      'favoritedObservedAt': favorite.observedAt,
    }, createdAt: original.createdAt);

WeiboPost applyPostPin(WeiboPost original, PostPin pin) => postFromSnapshot({
      ...postToSnapshot(original),
      'pinned': pin.pinned,
      'pinnedObservedAt': pin.observedAt,
    });

WeiboPost applyPostAudience(WeiboPost original, PostAudience audience) =>
    postFromSnapshot({
      ...postToSnapshot(original),
      'visibilityType': audience.type,
      'visibilityLabel': audience.label,
      'canRepost': audience.canRepost,
      'visibilityObservedAt': audience.observedAt
    });

Map<String, dynamic> postToSnapshot(WeiboPost post) => {
      'id': post.id,
      'author': post.author,
      if (post.identity.known || !post.identity.isEmpty)
        'identity': post.identity.toSnapshot(),
      'pinned': post.pinned,
      'pinnedObservedAt': post.pinnedObservedAt,
      'visibilityType': post.visibilityType,
      'visibilityLabel': post.visibilityLabel,
      'visibilityObservedAt': post.visibilityObservedAt,
      'text': post.text,
      'emoji': post.emojiImages,
      'superTopicLinks': post.superTopicLinks,
      'mentionLinks': post.mentionLinks,
      if (post.shortLinks.isNotEmpty) 'shortLinks': post.shortLinks,
      'avatar': post.avatarUrl,
      'uid': post.authorUid,
      'time': post.rawTime,
      'source': post.source,
      'region': post.region,
      'comments': post.comments,
      'reposts': post.reposts,
      'likes': post.likes,
      'liked': post.liked,
      if (post.favorited != null) 'favorited': post.favorited,
      if (post.favoritedObservedAt != null)
        'favoritedObservedAt': post.favoritedObservedAt,
      if (post.favoriteTags case final tags?)
        'favoriteTags': [
          for (final tag in tags)
            {
              'id': tag.id,
              'name': tag.name,
              if (tag.count != null) 'count': tag.count,
            },
        ],
      'canRepost': post.canRepost,
      if (post.isLongText) 'isLongText': true,
      if (post.editCount > 0) 'editCount': post.editCount,
      if (post.feedContext case final ctx?) 'feedContext': ctx.toSnapshot(),
      if (post.negativeFeedback case final feedback?)
        'negativeFeedback': feedback.toSnapshot(),
      if (post.article case final article?)
        'article': {
          'title': article.title,
          'summary': article.summary,
          'author': article.author,
          'cover': article.coverUrl,
          'id': article.id,
          if (article.webOnly) 'webOnly': true,
          'url': article.url,
        },
      if (post.poll case final poll?)
        'poll': {
          'title': poll.title,
          if (poll.id != null) 'id': poll.id,
          if (poll.parted) 'parted': true,
          if (poll.minSelect != 1) 'minSelect': poll.minSelect,
          if (poll.maxSelect != 1) 'maxSelect': poll.maxSelect,
          if (poll.voteType != null) 'voteType': poll.voteType,
          'participants': poll.participants,
          'multiple': poll.multiple,
          'ended': poll.ended,
          'expiresAt': poll.expiresAt?.toIso8601String(),
          'remaining': poll.remaining,
          'url': poll.url,
          'options': [
            for (final option in poll.options)
              {
                'text': option.text,
                if (option.id != null) 'id': option.id,
                if (option.selected) 'selected': true,
                'votes': option.votes,
                'fraction': option.fraction
              },
          ],
        },
      if (post.live case final live?)
        'live': {
          'liveId': live.liveId,
          'title': live.title,
          if (live.author != null) 'author': live.author,
          if (live.coverUrl != null) 'cover': live.coverUrl,
          if (live.pageUrl != null) 'url': live.pageUrl,
          if (live.status != null) 'status': live.status,
          if (live.isLive != null) 'isLive': live.isLive,
        },
      if (post.hasTruncatedMedia) 'picNum': post.totalMediaCount,
      ..._mediaToSnapshot(
          (items: post.mediaItems, structured: post.hasStructuredMedia)),
      if (post.retweet case final original?)
        'retweet': postToSnapshot(original),
    };

WeiboPost postFromSnapshot(Map<String, dynamic> row, {DateTime? createdAt}) {
  final media = _mediaFromSnapshot(row);
  final tags = row['favoriteTags'];
  return WeiboPost(
    id: row['id'] as String,
    author: row['author'] as String,
    identity: UserIdentity.fromSnapshot(row['identity']),
    pinned: row['pinned'] as bool?,
    pinnedObservedAt: row['pinnedObservedAt'] as int?,
    visibilityType: row['visibilityType'] as int?,
    visibilityLabel: row['visibilityLabel'] as String?,
    visibilityObservedAt: row['visibilityObservedAt'] as int?,
    text: row['text'] as String,
    emojiImages: Map<String, String>.from(asMap(row['emoji'])),
    superTopicLinks: Map<String, String>.from(asMap(row['superTopicLinks'])),
    mentionLinks: Map<String, String>.from(asMap(row['mentionLinks'])),
    shortLinks: Map<String, String>.from(asMap(row['shortLinks'])),
    avatarUrl: row['avatar'] as String?,
    authorUid: row['uid'] as String?,
    rawTime: row['time'] as String,
    createdAt: createdAt ?? parseWeiboTime(row['time'] as String),
    source: row['source'] as String,
    region: row['region'] as String? ?? '',
    comments: row['comments'] as int,
    reposts: row['reposts'] as int,
    likes: row['likes'] as int,
    liked: row['liked'] as bool?,
    favorited: row['favorited'] as bool?,
    favoritedObservedAt: row['favoritedObservedAt'] as int?,
    favoriteTags: tags is List
        ? List<FavoriteTag>.unmodifiable(tags.map((entry) {
            final tag = asMap(entry);
            return FavoriteTag(
                id: tag['id'] as String,
                name: tag['name'] as String,
                count: tag['count'] as int?);
          }))
        : null,
    canRepost: row['canRepost'] as bool?,
    isLongText: row['isLongText'] == true,
    editCount: row['editCount'] as int? ?? 0,
    feedContext: PostFeedContext.fromSnapshot(row['feedContext']),
    negativeFeedback:
        PostNegativeFeedback.fromSnapshot(row['negativeFeedback']),
    article: _articleFromSnapshot(asMap(row['article'])),
    poll: _pollFromSnapshot(asMap(row['poll'])),
    live: _liveFromSnapshot(asMap(row['live'])),
    picNum: integer(row['picNum']),
    mediaItems: media.items,
    hasStructuredMedia: media.structured,
    retweet:
        row['retweet'] == null ? null : postFromSnapshot(asMap(row['retweet'])),
  );
}

typedef _Media = ({List<PostMedia> items, bool structured});

Map<String, dynamic> _mediaToSnapshot(_Media media) => {
      if (media.structured) 'structuredMedia': true,
      if (media.items.length > 1 && media.items.any((v) => v is PostMediaVideo))
        'mediaOrder':
            media.items.map((v) => v is PostMediaVideo ? 'v' : 'i').join(),
      'videos': [
        for (final PostMediaVideo(:video)
            in media.items.whereType<PostMediaVideo>())
          videoToSnapshot(video),
      ],
      'images': [
        for (final PostMediaImage(:image)
            in media.items.whereType<PostMediaImage>())
          imageToSnapshot(image),
      ],
    };

Map<String, dynamic> videoToSnapshot(PostVideo video) => {
      'title': video.title,
      'page': video.pageUrl,
      'stream': video.streamUrl,
      if (video.streamCandidates.length > 1) 'streams': video.streamCandidates,
      'cover': video.coverUrl,
      'duration': video.duration?.inMilliseconds,
      'object': video.objectId,
      if (video.coverPicId != null) 'pid': video.coverPicId,
      if (video.qualities.isNotEmpty)
        'qualities': [
          for (final quality in video.qualities) quality.toSnapshot(),
        ],
      if (video.subtitles.isNotEmpty)
        'subtitles': [
          for (final track in video.subtitles) track.toSnapshot(),
        ],
    };

PostVideo videoFromSnapshot(Map<String, dynamic> video) => PostVideo(
      title: video['title'] as String,
      pageUrl: video['page'] as String?,
      streamUrl: mediaUrl(video['stream']) ?? (video['stream'] as String?),
      streamCandidates: List.unmodifiable(
        (video['streams'] as List?)
                ?.map(mediaUrl)
                .whereType<String>()
                .toList() ??
            const [],
      ),
      coverUrl: video['cover'] as String?,
      duration: video['duration'] is int
          ? Duration(milliseconds: video['duration'] as int)
          : null,
      objectId: video['object'] as String?,
      coverPicId: parseMediaPicId(video['pid']),
      qualities: List.unmodifiable(
        ((video['qualities'] as List?) ?? const [])
            .map(asMap)
            .map(PostVideoQualityOption.fromSnapshot)
            .whereType<PostVideoQualityOption>(),
      ),
      subtitles: List.unmodifiable(
        ((video['subtitles'] as List?) ?? const [])
            .map(asMap)
            .map(PostVideoSubtitleTrack.fromSnapshot)
            .whereType<PostVideoSubtitleTrack>(),
      ),
    );

Map<String, dynamic> imageToSnapshot(PostImage image) => {
      'thumbnail': image.thumbnailUrl,
      'full': image.fullUrl,
      'viewer': image.viewerUrl,
      'liveVideo': image.liveVideoUrl,
      'mediaType': image.mediaType,
      'width': image.width,
      'height': image.height,
      if (image.picId != null) 'pid': image.picId,
    };

PostImage imageFromSnapshot(Map<String, dynamic> image) => PostImage(
      thumbnailUrl: image['thumbnail'] as String,
      fullUrl: image['full'] as String,
      viewerUrl: image['viewer'] as String?,
      liveVideoUrl: mediaUrl(image['liveVideo']),
      mediaType: normalizePostMediaType(image['mediaType']),
      width: image['width'] as int?,
      height: image['height'] as int?,
      picId: parseMediaPicId(image['pid']),
    );

_Media _mediaFromSnapshot(Map<String, dynamic> row) {
  final images = [
    for (final image in ((row['images'] as List?) ?? []).map(asMap))
      imageFromSnapshot(image),
  ];
  final videos = [
    for (final video in ((row['videos'] as List?) ?? []).map(asMap))
      videoFromSnapshot(video),
  ];
  final order = row['mediaOrder'];
  final structured = row['structuredMedia'] == true;
  if (order is String &&
      order.length == images.length + videos.length &&
      'i'.allMatches(order).length == images.length &&
      'v'.allMatches(order).length == videos.length) {
    var image = 0, video = 0;
    return (
      items: deduplicatePostMedia([
        for (final kind in order.split(''))
          if (kind == 'v')
            PostMediaVideo(videos[video++])
          else
            PostMediaImage(images[image++]),
      ]),
      structured: structured
    );
  }
  return (items: orderPostMedia(images, videos), structured: structured);
}

/// Use the richer source's layout, refreshing matching items from the current
/// response. Mobile detail often supplies video covers as ordinary pictures.
_Media _reconcileMedia(_Media current, _Media previous,
    {required bool truncated}) {
  if (previous.items.isEmpty || current.items.isEmpty) {
    final source = current.items.isEmpty ? previous : current;
    return (
      items: deduplicatePostMedia(source.items),
      structured: source.structured
    );
  }
  final currentVideos = current.items.whereType<PostMediaVideo>().length;
  final previousVideos = previous.items.whereType<PostMediaVideo>().length;
  final usePrevious = current.structured != previous.structured
      ? previous.structured
      : previousVideos > currentVideos ||
          ((current.structured || truncated) &&
              previous.items.length > current.items.length);
  final layout = usePrevious ? previous : current;
  final other = usePrevious ? current : previous;
  final images = other.items.whereType<PostMediaImage>();
  final videos = other.items.whereType<PostMediaVideo>();
  return (
    items: deduplicatePostMedia([
      for (final item in layout.items)
        switch (item) {
          PostMediaImage(:final image) => PostMediaImage(switch (
                images.where((v) => image.matches(v.image)).firstOrNull) {
              final match? => image.withFallback(match.image),
              null => image,
            }),
          PostMediaVideo(:final video) => PostMediaVideo(switch (
                videos.where((v) => video.matches(v.video)).firstOrNull) {
              final match? => usePrevious
                  ? match.video.withFallback(video)
                  : video.withFallback(match.video),
              null => video,
            }),
        }
    ]),
    structured: layout.structured,
  );
}

Iterable<({int start, int end, int count})> _inlineImages(
    WeiboPost post) sync* {
  for (final entry in post.shortLinks.entries) {
    final bounds = parseTextLinkRange(entry.key);
    if (bounds == null) continue;
    final (start, end) = bounds;
    if (start < 0 ||
        start >= end ||
        end > post.text.length ||
        !isInlinePostImageLabel(post.text.substring(start, end))) continue;
    final uri = Uri.tryParse(entry.value);
    if (uri == null || !isPostImageLink(uri)) continue;
    yield (start: start, end: end, count: weiboImagesFromInlineUri(uri).length);
  }
}

// Mobile can collapse a whole repost album into a single image link.
bool postMayHaveRicherDesktopInlineLinks(WeiboPost post) =>
    _inlineImages(post).any((link) => link.count <= 1) ||
    (post.retweet != null &&
        postMayHaveRicherDesktopInlineLinks(post.retweet!));

({String masked, int count})? _inlineSummary(WeiboPost post) {
  final links = _inlineImages(post).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final body = StringBuffer();
  var offset = 0;
  var count = 0;
  for (final link in links) {
    if (link.start < offset) return null;
    body.write(post.text.substring(offset, link.start));
    body.write('\uFFFC');
    offset = link.end;
    count += link.count;
  }
  body.write(post.text.substring(offset));
  return (masked: body.toString(), count: count);
}

WeiboPost reconcilePostMedia(WeiboPost post, WeiboPost? fallback) {
  if (fallback == null ||
      post.id != fallback.id ||
      (post.authorUid != null &&
          fallback.authorUid != null &&
          post.authorUid != fallback.authorUid)) return post;
  final media = _reconcileMedia((
    items: post.mediaItems,
    structured: post.hasStructuredMedia
  ), (
    items: fallback.mediaItems,
    structured: fallback.hasStructuredMedia
  ), truncated: post.hasTruncatedMedia);
  final snapshot = {
    ...postToSnapshot(post),
    ..._mediaToSnapshot(media),
    if (fallback.editCount > post.editCount) 'editCount': fallback.editCount,
    if (post.favorited == null && fallback.favorited != null) ...{
      'favorited': fallback.favorited,
      if (fallback.favoritedObservedAt != null)
        'favoritedObservedAt': fallback.favoritedObservedAt,
    },
    if (post.shortLinks.isEmpty &&
        fallback.shortLinks.isNotEmpty &&
        post.text == fallback.text)
      'shortLinks': fallback.shortLinks,
    if (post.superTopicLinks.isEmpty && fallback.superTopicLinks.isNotEmpty)
      'superTopicLinks': fallback.superTopicLinks,
    if (post.retweet case final quote?)
      'retweet': postToSnapshot(reconcilePostMedia(quote, fallback.retweet)),
  };
  final maxTotal = media.items.length >= 9
      ? math.max(post.totalMediaCount, fallback.totalMediaCount)
      : (post.picNum ?? 0);
  if (maxTotal > media.items.length) {
    snapshot['picNum'] = maxTotal;
  } else {
    snapshot.remove('picNum');
  }
  if (!fallback.isLongText && fallback.shortLinks.isNotEmpty) {
    final richer = _inlineSummary(fallback);
    if (richer != null && richer.count > 0) {
      final current = _inlineSummary(post);
      if (current != null &&
          richer.count > current.count &&
          richer.masked == current.masked) {
        snapshot['text'] = fallback.text;
        snapshot['shortLinks'] = fallback.shortLinks;
        snapshot.remove('mentionLinks');
        if (fallback.mentionLinks.isNotEmpty) {
          snapshot['mentionLinks'] = fallback.mentionLinks;
        }
      }
    }
  }
  final mergedIdentity = post.identity.supplementFrom(fallback.identity);
  if (mergedIdentity.known || !mergedIdentity.isEmpty) {
    snapshot['identity'] = mergedIdentity.toSnapshot();
  } else {
    snapshot.remove('identity');
  }
  if (snapshot['article'] == null && fallback.article != null) {
    snapshot['article'] = postToSnapshot(fallback)['article'];
  }
  if (snapshot['poll'] == null && fallback.poll != null) {
    snapshot['poll'] = postToSnapshot(fallback)['poll'];
  }
  if (snapshot['live'] == null && fallback.live != null) {
    snapshot['live'] = postToSnapshot(fallback)['live'];
  }
  return postFromSnapshot(snapshot, createdAt: post.createdAt);
}

Map<String, dynamic> reconcilePostMediaSnapshots(
    Map<String, dynamic> current, Map<String, dynamic> previous) {
  final incoming = _mediaFromSnapshot(current);
  final media = _reconcileMedia(incoming, _mediaFromSnapshot(previous),
      truncated: (integer(current['picNum']) ?? 0) > incoming.items.length);
  final currentTotal = integer(current['picNum']) ?? 0;
  final total = media.items.length >= 9
      ? math.max(currentTotal, integer(previous['picNum']) ?? 0)
      : currentTotal;
  return {
    ..._mediaToSnapshot(media),
    if (total > media.items.length) 'picNum': total,
  };
}

PostArticle? _articleFromSnapshot(Map<String, dynamic> row) {
  if (row['title'] case final String title) {
    return PostArticle(
      title: title,
      summary: row['summary'] as String?,
      author: row['author'] as String?,
      coverUrl: imageUrl(row['cover']),
      id: row['id'] as String?,
      webOnly: row['webOnly'] == true,
      url: webUrl(row['url']),
    );
  }
  return null;
}

PostPoll? _pollFromSnapshot(Map<String, dynamic> row) {
  if (row['title'] case final String title) {
    final options = List<PostPollOption>.unmodifiable([
      for (final option in ((row['options'] as List?) ?? []).map(asMap))
        if (option['text'] case final String text)
          PostPollOption(
            text: text,
            id: option['id'] as String?,
            selected: option['selected'] == true,
            votes: integer(option['votes']),
            fraction: (option['fraction'] as num?)?.toDouble(),
          ),
    ]);
    final minSelect = (integer(row['minSelect']) ?? 1).clamp(1, 99);
    final maxSelect =
        (integer(row['maxSelect']) ?? minSelect).clamp(minSelect, 99);
    return PostPoll(
      title: title,
      id: row['id'] as String?,
      parted: row['parted'] == true || options.any((o) => o.selected),
      minSelect: minSelect,
      maxSelect: maxSelect,
      voteType: integer(row['voteType']),
      participants: integer(row['participants']),
      multiple: row['multiple'] as bool?,
      ended: row['ended'] as bool?,
      expiresAt: DateTime.tryParse('${row['expiresAt']}'),
      remaining: row['remaining'] as String?,
      url: webUrl(row['url']),
      options: options,
    );
  }
  return null;
}

PostLive? _liveFromSnapshot(Map<String, dynamic> row) {
  final liveId = '${row['liveId'] ?? ''}'.trim();
  final title = row['title'];
  if (liveId.isEmpty || title is! String || title.isEmpty) return null;
  return PostLive(
    liveId: liveId,
    title: title,
    author: row['author'] as String?,
    coverUrl: imageUrl(row['cover']),
    pageUrl: webUrl(row['url']),
    status: integer(row['status']),
    isLive: row['isLive'] as bool?,
  );
}
