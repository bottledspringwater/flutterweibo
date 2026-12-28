import 'dart:math' as math;

import '../../feed/feed_data.dart';
import '../detail_order_settings.dart';
import '../post_detail_api.dart';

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
          order: DetailOrderSettings.replyOrder.value,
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
