import '../../feed/feed_data.dart';
import '../../feed/post_snapshot.dart';
import '../../identity/user_identity.dart';
import '../../l10n/copy.dart';

enum MessageKind { reposts, comments, likes }

enum CommentCategory { received, following, sent }

enum MentionCategory {
  posts,
  followingPosts,
  originalPosts,
  comments,
  followingComments
}

extension MentionCategoryLabel on MentionCategory {
  Copy get label => switch (this) {
        MentionCategory.posts => Copy.postsMentioningMe,
        MentionCategory.followingPosts => Copy.postsFromPeopleIFollow,
        MentionCategory.originalPosts => Copy.originalPosts,
        MentionCategory.comments => Copy.commentsMentioningMe,
        MentionCategory.followingComments => Copy.commentsFromPeopleIFollow,
      };
  bool get isComment =>
      this == MentionCategory.comments ||
      this == MentionCategory.followingComments;
}

extension CommentCategoryLabel on CommentCategory {
  Copy get label => switch (this) {
        CommentCategory.received => Copy.received,
        CommentCategory.following => Copy.commentsFromPeopleIFollow,
        CommentCategory.sent => Copy.sent,
      };
}

extension MessageKindLabel on MessageKind {
  Copy get label => switch (this) {
        MessageKind.reposts => Copy.repost,
        MessageKind.comments => Copy.comment,
        MessageKind.likes => Copy.like,
      };
}

class MessageEntry {
  const MessageEntry(
      {required this.id,
      required this.author,
      this.identity = const UserIdentity(),
      required this.text,
      this.uid,
      this.avatar,
      this.time = '',
      this.post,
      this.targetEntryId,
      this.rootCommentId,
      this.reply = '',
      this.replyId,
      this.replyAuthor,
      this.replyAuthorUid,
      this.replyAuthorAvatar,
      this.images = const [],
      this.imageDataKnown = false,
      this.emojiImages = const {},
      this.mentionLinks = const {},
      this.replyMentionLinks = const {},
      this.webLinks = const {},
      this.urlObjects = const [],
      this.hasDesktopCommentContext = false,
      this.deleted = false,
      this.postDeleted = false,
      this.systemText = false});
  final String id, author, text, time, reply;
  final UserIdentity identity;
  final Map<String, String> emojiImages,
      mentionLinks,
      replyMentionLinks,
      webLinks;
  final List<Map<String, dynamic>> urlObjects;
  final bool hasDesktopCommentContext;
  final String? uid, avatar, targetEntryId, rootCommentId, replyId, replyAuthor;
  final String? replyAuthorUid, replyAuthorAvatar;
  final List<PostImage> images;
  final bool imageDataKnown;
  final WeiboPost? post;
  final bool deleted, postDeleted;
  final bool systemText;

  /// The thread root can differ from both the new comment and its direct
  /// parent. Older notifications may only include the quoted parent's ID.
  String? get threadRootCommentId {
    final parent = rootCommentId ?? replyId;
    return parent == targetEntryId ? null : parent;
  }

  MessageEntry? previousIn(Map<String, MessageEntry> entries,
      {bool matchIncompleteActor = false}) {
    final exact = entries[id];
    if (exact != null) return exact;
    final separator = id.indexOf(':');
    if (separator < 0) return null;
    final prefix = id.substring(0, separator + 1);
    if (id != prefix) {
      final incomplete = entries[prefix];
      return incomplete != null &&
              (matchIncompleteActor ||
                  incomplete.deleted ||
                  incomplete.postDeleted)
          ? incomplete
          : null;
    }
    if (!matchIncompleteActor && !deleted && !postDeleted) return null;
    MessageEntry? match;
    for (final entry in entries.values) {
      if (entry.id.startsWith(prefix)) {
        if (match != null) return null;
        match = entry;
      }
    }
    return match;
  }

  MessageEntry retainingDeletedContent(MessageEntry? previous,
      {bool confirmedDeletion = false, bool confirmedPostDeletion = false}) {
    final removed = confirmedDeletion || deleted || previous?.deleted == true;
    final content = removed
        ? previous ?? this
        : text == previous?.text || (systemText && previous != null)
            ? supplementFrom(previous,
                includeImages: !(imageDataKnown || images.isNotEmpty),
                includePostMetadata: true,
                preferDesktopContext: replyId == null ||
                    previous?.replyId == null ||
                    replyId == previous?.replyId)
            : this;
    final removedPost =
        confirmedPostDeletion || postDeleted || previous?.postDeleted == true;
    return MessageEntry(
      id: id.endsWith(':') ? previous?.id ?? id : id,
      author: content.author,
      identity: uid != null && previous?.uid != null && uid != previous!.uid
          ? identity
          : identity.supplementFrom(previous?.identity),
      text: content.text,
      systemText: content.systemText,
      uid: uid ?? previous?.uid,
      avatar: avatar ?? previous?.avatar,
      time: time.isEmpty ? previous?.time ?? '' : time,
      targetEntryId:
          content.targetEntryId ?? targetEntryId ?? previous?.targetEntryId,
      rootCommentId:
          content.rootCommentId ?? rootCommentId ?? previous?.rootCommentId,
      reply: content.reply,
      replyId: content.replyId,
      replyAuthor: content.replyAuthor,
      replyAuthorUid: content.replyAuthorUid,
      replyAuthorAvatar: content.replyAuthorAvatar,
      images: content.images,
      imageDataKnown: content.imageDataKnown,
      emojiImages: content.emojiImages,
      mentionLinks: content.mentionLinks,
      replyMentionLinks: content.replyMentionLinks,
      webLinks: content.webLinks,
      urlObjects: content.urlObjects,
      hasDesktopCommentContext: content.hasDesktopCommentContext,
      post: removedPost || removed
          ? previous?.post ?? post
          : content.post == null
              ? previous?.post
              : _supplementNotificationPost(content.post, previous?.post),
      deleted: removed,
      postDeleted: removedPost,
    );
  }

  MessageEntry supplementFrom(MessageEntry? other,
      {bool includeImages = true,
      bool includePostMetadata = false,
      bool preferDesktopContext = true}) {
    if (other == null ||
        (other.id != id &&
            !(id.endsWith(':') && other.id.startsWith(id)) &&
            !(other.id.endsWith(':') && id.startsWith(other.id)))) return this;
    final (context, fallback) = preferDesktopContext &&
            !hasDesktopCommentContext &&
            other.hasDesktopCommentContext
        ? (other, this)
        : (this, other);
    final replyChanged = context.replyId != null &&
        fallback.replyId != null &&
        context.replyId != fallback.replyId;
    final sameReply = !replyChanged &&
        ((context.replyId != null && context.replyId == fallback.replyId) ||
            context.reply.isEmpty ||
            fallback.reply.isEmpty ||
            context.reply == fallback.reply);
    final sameReplyAuthor = context.replyId != null &&
        context.replyId == fallback.replyId &&
        (context.replyAuthorUid == null ||
            fallback.replyAuthorUid == null ||
            context.replyAuthorUid == fallback.replyAuthorUid);
    final replyText = context.reply.isNotEmpty || replyChanged
        ? context.reply
        : fallback.reply;
    // Never substitute a different original post or mix its metadata.
    final primaryPost = context.post;
    final fallbackPost = fallback.post;
    final samePost = primaryPost == null ||
        fallbackPost == null ||
        primaryPost.id == fallbackPost.id;
    return MessageEntry(
      id: id.endsWith(':') ? other.id : id,
      author: author,
      identity: (uid != null && other.uid != null && uid != other.uid)
          ? identity
          : identity.supplementFrom(other.identity),
      text: systemText && !other.systemText ? other.text : text,
      systemText: systemText && other.systemText,
      uid: uid ?? other.uid,
      avatar: avatar ?? other.avatar,
      time: time.isEmpty ? other.time : time,
      post: includePostMetadata
          ? samePost
              ? _supplementNotificationPost(primaryPost, fallbackPost)
              : post
          : post ?? other.post,
      targetEntryId: context.targetEntryId ?? fallback.targetEntryId,
      rootCommentId: context.rootCommentId ?? fallback.rootCommentId,
      reply: replyText,
      replyMentionLinks: !sameReply
          ? context.replyMentionLinks
          : context.reply.isEmpty
              ? fallback.replyMentionLinks
              : context.reply == fallback.reply
                  ? _mergeStringMaps(
                      fallback.replyMentionLinks, context.replyMentionLinks)
                  : context.replyMentionLinks,
      replyId: context.replyId ?? (sameReply ? fallback.replyId : null),
      replyAuthor:
          context.replyAuthor ?? (sameReply ? fallback.replyAuthor : null),
      replyAuthorUid: context.replyAuthorUid ??
          (sameReplyAuthor ? fallback.replyAuthorUid : null),
      replyAuthorAvatar: context.replyAuthorAvatar ??
          (sameReplyAuthor ? fallback.replyAuthorAvatar : null),
      urlObjects:
          context.urlObjects.isEmpty ? fallback.urlObjects : context.urlObjects,
      hasDesktopCommentContext: context.hasDesktopCommentContext,
      images: _mergePostImages(images, other.images, includeImages),
      imageDataKnown: imageDataKnown || other.imageDataKnown,
      emojiImages: _mergeStringMaps(other.emojiImages, emojiImages),
      mentionLinks: systemText && !other.systemText
          ? other.mentionLinks
          : text == other.text
              ? _mergeStringMaps(other.mentionLinks, mentionLinks)
              : mentionLinks,
      webLinks: systemText && !other.systemText
          ? other.webLinks
          : text == other.text
              ? _mergeStringMaps(other.webLinks, webLinks)
              : webLinks,
      deleted: deleted || other.deleted,
      postDeleted: postDeleted || other.postDeleted,
    );
  }

  Map<String, dynamic> toCache() => {
        'id': id,
        'author': author,
        'identity': identity.toSnapshot(),
        'text': text,
        'systemText': systemText,
        'uid': uid,
        'avatar': avatar,
        'time': time,
        'reply': reply,
        if (replyId != null) 'replyId': replyId,
        if (replyAuthor != null) 'replyAuthor': replyAuthor,
        if (replyAuthorUid != null) 'replyAuthorUid': replyAuthorUid,
        if (replyAuthorAvatar != null) 'replyAuthorAvatar': replyAuthorAvatar,
        'imageDataKnown': imageDataKnown || images.isNotEmpty,
        'images': [
          for (final image in images)
            {
              'thumbnail': image.thumbnailUrl,
              'full': image.fullUrl,
              'viewer': image.viewerUrl,
              'width': image.width,
              'height': image.height,
            }
        ],
        if (targetEntryId != null) 'targetEntryId': targetEntryId,
        if (rootCommentId != null) 'rootCommentId': rootCommentId,
        'emoji': emojiImages,
        'mentions': mentionLinks,
        'replyMentions': replyMentionLinks,
        if (webLinks.isNotEmpty) 'webLinks': webLinks,
        if (urlObjects.isNotEmpty) 'urlObjects': urlObjects,
        if (hasDesktopCommentContext) 'hasDesktopCommentContext': true,
        'deleted': deleted,
        'postDeleted': postDeleted,
        if (post case final value?) 'post': postToSnapshot(value),
      };

  factory MessageEntry.fromCache(Map<String, dynamic> row) {
    final rawImages = row['images'] as List?;
    final rawPost = row['post'];
    return MessageEntry(
      id: row['id'] as String,
      author: row['author'] as String,
      identity: UserIdentity.fromSnapshot(row['identity']),
      text: row['text'] as String,
      systemText: row['systemText'] == true,
      uid: row['uid'] as String?,
      avatar: row['avatar'] as String?,
      time: row['time'] as String,
      reply: row['reply'] as String,
      imageDataKnown: row['imageDataKnown'] == true,
      replyId: row['replyId'] as String?,
      replyAuthor: row['replyAuthor'] as String?,
      replyAuthorUid: row['replyAuthorUid'] as String?,
      replyAuthorAvatar: row['replyAuthorAvatar'] as String?,
      images: rawImages == null || rawImages.isEmpty
          ? const []
          : [
              for (final raw in rawImages)
                if (readJsonMap(raw) case final imageMap)
                  PostImage(
                    thumbnailUrl: imageMap['thumbnail'] as String,
                    fullUrl: imageMap['full'] as String,
                    viewerUrl: imageMap['viewer'] as String,
                    width: imageMap['width'] as int?,
                    height: imageMap['height'] as int?,
                  ),
            ],
      targetEntryId: row['targetEntryId'] as String?,
      rootCommentId: row['rootCommentId'] as String?,
      emojiImages: _stringMapFromCache(row['emoji']),
      mentionLinks: _stringMapFromCache(row['mentions']),
      replyMentionLinks: _stringMapFromCache(row['replyMentions']),
      webLinks: _stringMapFromCache(row['webLinks']),
      urlObjects: commentUrlObjects(row['urlObjects']),
      hasDesktopCommentContext: row['hasDesktopCommentContext'] == true,
      deleted: row['deleted'] == true,
      postDeleted: row['postDeleted'] == true,
      post: rawPost == null ? null : postFromSnapshot(readJsonMap(rawPost)),
    );
  }
}

/// Returns [value] without copying when it is already a `Map<String, dynamic>`,
/// falling back to `const {}` for non-Map inputs. Callers must not mutate it.
Map<String, dynamic> readJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return const <String, dynamic>{};
}

Map<String, String> _stringMapFromCache(Object? raw) {
  if (raw is! Map || raw.isEmpty) return const {};
  return Map<String, String>.from(raw);
}

Map<String, String> _mergeStringMaps(
    Map<String, String> base, Map<String, String> overlay) {
  if (base.isEmpty && overlay.isEmpty) return const {};
  if (overlay.isEmpty) return Map.unmodifiable(base);
  if (base.isEmpty) return Map.unmodifiable(overlay);
  return Map.unmodifiable({...base, ...overlay});
}

List<PostImage> _mergePostImages(
    List<PostImage> primary, List<PostImage> fallback, bool includeFallback) {
  if (primary.isEmpty && (!includeFallback || fallback.isEmpty)) {
    return const [];
  }
  if (primary.length == 1 && (!includeFallback || fallback.isEmpty)) {
    return List.unmodifiable(primary);
  }
  final media = <String, PostImage>{};
  for (final image in primary) {
    media[image.fullUrl] = image;
  }
  if (includeFallback) {
    for (final image in fallback) {
      media[image.fullUrl] = image;
    }
  }
  return media.isEmpty ? const [] : List.unmodifiable(media.values);
}

/// Orders merged entries newest-first, parsing each timestamp at most once.
List<MessageEntry> sortMessageEntriesByTime(Iterable<MessageEntry> entries) {
  final list = entries is List<MessageEntry> ? entries : entries.toList();
  final count = list.length;
  if (count <= 1) return count == 0 ? const [] : [list.first];
  final times = List<int>.generate(
    count,
    (i) => parseWeiboTime(list[i].time)?.millisecondsSinceEpoch ?? 0,
    growable: false,
  );
  final order = List<int>.generate(count, (i) => i, growable: false)
    ..sort((a, b) {
      final byTime = times[b].compareTo(times[a]);
      return byTime != 0 ? byTime : a.compareTo(b);
    });
  return [for (final i in order) list[i]];
}

/// Deduplicates `sourceIds` across completed site pages without allocating a
/// `Set` for empty or single-item results.
List<String> mergeMessageSourceIds(List<MessagePage> completed) {
  if (completed.isEmpty) return const [];
  if (completed.length == 1) {
    final ids = completed.first.sourceIds;
    if (ids.isEmpty) return const [];
    if (ids.length == 1) return List.of(ids);
  }
  return {for (final page in completed) ...page.sourceIds}.toList();
}

List<Map<String, dynamic>> commentUrlObjects(Object? raw) {
  if (raw is! List || raw.isEmpty) return const [];
  final objects = <Map<String, dynamic>>[];
  for (final item in raw) {
    if (item is Map) {
      objects.add(Map<String, dynamic>.unmodifiable(item));
    }
  }
  return objects.isEmpty ? const [] : List.unmodifiable(objects);
}

// Supplement post content only when both sites identify the same target.
// Counters and nonempty primary text stay authoritative.
WeiboPost? _supplementNotificationPost(WeiboPost? post, WeiboPost? other) {
  if (post == null) return other;
  if (other == null ||
      post.id != other.id ||
      (post.authorUid != null &&
          other.authorUid != null &&
          post.authorUid != other.authorUid)) return post;
  final preferOtherMedia = !post.hasStructuredMedia &&
      !other.hasStructuredMedia &&
      post.videos.isEmpty &&
      other.videos.isEmpty &&
      other.images.length > post.images.length;
  final media = preferOtherMedia
      ? reconcilePostMedia(other, post)
      : reconcilePostMedia(post, other);
  return WeiboPost(
    id: post.id,
    author: post.authorUid == null && post.author == '微博用户'
        ? other.author
        : post.author,
    text: post.text.isEmpty ? other.text : post.text,
    shortLinks: post.shortLinks.isNotEmpty
        ? post.shortLinks
        : (post.text.isEmpty || post.text == other.text
            ? other.shortLinks
            : const {}),
    emojiImages: _mergeStringMaps(other.emojiImages, post.emojiImages),
    mentionLinks: post.text.isEmpty
        ? other.mentionLinks
        : post.text == other.text
            ? _mergeStringMaps(other.mentionLinks, post.mentionLinks)
            : post.mentionLinks,
    superTopicLinks:
        _mergeStringMaps(other.superTopicLinks, post.superTopicLinks),
    identity: post.identity.supplementFrom(other.identity),
    authorUid: post.authorUid ?? other.authorUid,
    avatarUrl: post.avatarUrl ?? other.avatarUrl,
    createdAt: post.createdAt ?? other.createdAt,
    rawTime: post.rawTime.isEmpty ? other.rawTime : post.rawTime,
    source: post.source.isEmpty ? other.source : post.source,
    region: post.region.isEmpty ? other.region : post.region,
    picNum: media.picNum,
    mediaItems: media.mediaItems,
    hasStructuredMedia: media.hasStructuredMedia,
    article: post.article ?? other.article,
    poll: post.poll ?? other.poll,
    live: post.live ?? other.live,
    retweet: _supplementNotificationPost(post.retweet, other.retweet),
    comments: post.comments,
    reposts: post.reposts,
    likes: post.likes,
    liked: post.liked ?? other.liked,
    favorited: post.favorited ?? other.favorited,
    favoriteTags: post.favoriteTags ?? other.favoriteTags,
    canRepost: post.canRepost ?? other.canRepost,
    isLongText: post.isLongText || other.isLongText,
    editCount:
        post.editCount > other.editCount ? post.editCount : other.editCount,
    feedContext: post.feedContext ?? other.feedContext,
    negativeFeedback: post.negativeFeedback ?? other.negativeFeedback,
    pinned: post.pinned,
    pinnedObservedAt: post.pinnedObservedAt,
    visibilityType: post.visibilityType,
    visibilityLabel: post.visibilityLabel,
    visibilityObservedAt: post.visibilityObservedAt,
  );
}

class MessagePage {
  const MessagePage(this.items,
      {required this.sourceIds,
      required this.hasMore,
      this.nextCursor,
      this.source});
  final List<MessageEntry> items;
  final List<String> sourceIds;
  final bool hasMore;
  final String? nextCursor;
  final String? source;
}

/// Mobile notification endpoint answered without a usable payload.
class UnavailableMobileNotifications extends FeedException {
  const UnavailableMobileNotifications({super.endpoint})
      : super(
          Copy.noUsableNotificationDataWasReturned,
          kind: FeedErrorKind.invalidResponse,
          source: 'mobile',
          weiboCode: 1,
        );
}
