import '../identity/user_identity.dart';
import '../text/mention_links.dart';
import 'package:crypto/crypto.dart';
import '../detail/post_detail_api.dart'
    show
        hasOwnCommentPhotoTextSignal,
        parseCommentImages,
        stripInheritedCommentImages;
import '../feed/post_snapshot.dart';
import '../l10n/copy.dart';
import 'dart:async';
import 'dart:convert';
import '../session/request_scheduler.dart';
import 'message_sync.dart';
import 'unread_counts.dart';
import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';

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
    final matches = entries.values
        .where((entry) => entry.id.startsWith(prefix))
        .take(2)
        .toList();
    return matches.length == 1 ? matches.single : null;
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
    final media = {
      for (final image in [...images, if (includeImages) ...other.images])
        image.fullUrl: image
    };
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
                  ? Map.unmodifiable({
                      ...fallback.replyMentionLinks,
                      ...context.replyMentionLinks
                    })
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
      images: List.unmodifiable(media.values),
      imageDataKnown: imageDataKnown || other.imageDataKnown,
      emojiImages: Map.unmodifiable({...other.emojiImages, ...emojiImages}),
      mentionLinks: systemText && !other.systemText
          ? other.mentionLinks
          : text == other.text
              ? Map.unmodifiable({...other.mentionLinks, ...mentionLinks})
              : mentionLinks,
      webLinks: systemText && !other.systemText
          ? other.webLinks
          : text == other.text
              ? Map.unmodifiable({...other.webLinks, ...webLinks})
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

  factory MessageEntry.fromCache(Map<String, dynamic> row) => MessageEntry(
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
        images: [
          for (final raw in (row['images'] as List? ?? []))
            PostImage(
                thumbnailUrl: asMap(raw)['thumbnail'] as String,
                fullUrl: asMap(raw)['full'] as String,
                viewerUrl: asMap(raw)['viewer'] as String,
                width: asMap(raw)['width'] as int?,
                height: asMap(raw)['height'] as int?)
        ],
        targetEntryId: row['targetEntryId'] as String?,
        rootCommentId: row['rootCommentId'] as String?,
        emojiImages: Map<String, String>.from(asMap(row['emoji'])),
        mentionLinks: Map<String, String>.from(asMap(row['mentions'])),
        replyMentionLinks:
            Map<String, String>.from(asMap(row['replyMentions'])),
        webLinks: Map<String, String>.from(asMap(row['webLinks'])),
        urlObjects: _commentUrlObjects(row['urlObjects']),
        hasDesktopCommentContext: row['hasDesktopCommentContext'] == true,
        deleted: row['deleted'] == true,
        postDeleted: row['postDeleted'] == true,
        post: row['post'] == null ? null : postFromSnapshot(asMap(row['post'])),
      );
}

List<Map<String, dynamic>> _commentUrlObjects(Object? raw) => raw is List
    ? List.unmodifiable(raw
        .whereType<Map>()
        .map((object) => Map<String, dynamic>.unmodifiable(asMap(object))))
    : const [];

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
    emojiImages: Map.unmodifiable({...other.emojiImages, ...post.emojiImages}),
    mentionLinks: post.text.isEmpty
        ? other.mentionLinks
        : post.text == other.text
            ? Map.unmodifiable({...other.mentionLinks, ...post.mentionLinks})
            : post.mentionLinks,
    superTopicLinks:
        Map.unmodifiable({...other.superTopicLinks, ...post.superTopicLinks}),
    identity: post.identity.supplementFrom(other.identity),
    authorUid: post.authorUid ?? other.authorUid,
    avatarUrl: post.avatarUrl ?? other.avatarUrl,
    createdAt: post.createdAt ?? other.createdAt,
    rawTime: post.rawTime.isEmpty ? other.rawTime : post.rawTime,
    source: post.source.isEmpty ? other.source : post.source,
    region: post.region.isEmpty ? other.region : post.region,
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

class _UnavailableMobileNotifications extends FeedException {
  const _UnavailableMobileNotifications({super.endpoint})
      : super(
          Copy.noUsableNotificationDataWasReturned,
          kind: FeedErrorKind.invalidResponse,
          source: 'mobile',
          weiboCode: 1,
        );
}

class MessagesApi {
  MessagesApi(
      {required this.getJson,
      required this.getDesktopJson,
      this.expectedUid,
      this.sessionGeneration,
      this.diagnostics,
      this.commentSourceTimeout = const Duration(seconds: 15)});
  final DiagnosticLog? diagnostics;
  final Duration commentSourceTimeout;
  // Reuse the working source; neither website has a fixed priority.
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<Map<String, dynamic>> Function(Uri) getDesktopJson;
  final String? Function()? expectedUid;
  final Object? Function()? sessionGeneration;

  (String?, Object?) get _identity =>
      (expectedUid?.call(), sessionGeneration?.call());

  void _ensureCurrent((String?, Object?) identity) {
    if (_identity != identity) {
      throw const FeedException(Copy.yourAccountHasChangedRefreshNotifications,
          needsSession: true, kind: FeedErrorKind.accountChanged);
    }
  }

  final _workingSources = <(MessageKind, Enum), bool>{};

  DiagnosticTarget _target(MessageKind kind, Enum category) {
    if (kind == MessageKind.likes) return DiagnosticTarget.likes;
    return switch (category) {
      CommentCategory.following => DiagnosticTarget.followingComments,
      CommentCategory.sent => DiagnosticTarget.sentComments,
      MentionCategory.posts => DiagnosticTarget.mentionedPosts,
      MentionCategory.followingPosts => DiagnosticTarget.followingPosts,
      MentionCategory.originalPosts => DiagnosticTarget.originalPosts,
      MentionCategory.comments => DiagnosticTarget.mentionedComments,
      MentionCategory.followingComments => DiagnosticTarget.followingMentions,
      _ => DiagnosticTarget.receivedComments,
    };
  }

  void _finishResult(DiagnosticSpan? span, MessagePage result) {
    span?.finish(
        result.items.isEmpty
            ? DiagnosticOutcome.empty
            : DiagnosticOutcome.succeeded,
        source: switch (result.source) {
          'mobile' => DiagnosticSource.mobile,
          'desktop' => DiagnosticSource.desktop,
          _ => null,
        },
        count: result.items.length);
  }

  void _finishFailure(DiagnosticSpan? span, Object error) {
    if (span == null) return;
    if (error is TimeoutException) {
      span.finish(
        DiagnosticOutcome.timedOut,
        reason: DiagnosticReason.timeout,
        errorType: DiagnosticLog.sanitizeErrorType('${error.runtimeType}'),
      );
      return;
    }
    if (error is FeedException) {
      final kind = error.effectiveKind;
      final outcome = error.rateLimited ||
              kind == FeedErrorKind.rateLimited ||
              kind == FeedErrorKind.wafChallenge
          ? DiagnosticOutcome.rateLimited
          : error.needsSession || kind == FeedErrorKind.sessionExpired
              ? DiagnosticOutcome.needsSession
              : kind == FeedErrorKind.serverError
                  ? DiagnosticOutcome.serverError
                  : kind == FeedErrorKind.parseError
                      ? DiagnosticOutcome.parseError
                      : kind == FeedErrorKind.invalidResponse
                          ? DiagnosticOutcome.invalidResponse
                          : kind == FeedErrorKind.timeout
                              ? DiagnosticOutcome.timedOut
                              : DiagnosticOutcome.failed;
      final reason = switch (kind) {
        FeedErrorKind.network => DiagnosticReason.network,
        FeedErrorKind.timeout => DiagnosticReason.timeout,
        FeedErrorKind.rateLimited => DiagnosticReason.rateLimited,
        FeedErrorKind.wafChallenge => DiagnosticReason.wafChallenge,
        FeedErrorKind.sessionExpired => DiagnosticReason.sessionExpired,
        FeedErrorKind.serverError => DiagnosticReason.serverError,
        FeedErrorKind.invalidResponse => DiagnosticReason.invalidResponse,
        FeedErrorKind.parseError => DiagnosticReason.parseError,
        FeedErrorKind.accountChanged => DiagnosticReason.accountChanged,
        FeedErrorKind.unknown => DiagnosticReason.unknown,
      };
      span.finish(
        outcome,
        source: switch (error.source) {
          'mobile' => DiagnosticSource.mobile,
          'desktop' => DiagnosticSource.desktop,
          _ => null,
        },
        path: error.endpoint,
        reason: reason,
        http: error.httpStatus,
        code: error.weiboCode,
        errorType: error.errorType,
      );
      return;
    }
    span.finish(
      DiagnosticOutcome.failed,
      reason: DiagnosticReason.unknown,
      errorType: DiagnosticLog.sanitizeErrorType('${error.runtimeType}'),
    );
  }

  Future<MessagePage> fetch(MessageKind kind, int page,
      {String? cursor,
      CommentCategory commentCategory = CommentCategory.received,
      MentionCategory mentionCategory = MentionCategory.posts}) async {
    final Enum category = switch (kind) {
      MessageKind.comments => commentCategory,
      MessageKind.reposts => mentionCategory,
      MessageKind.likes => CommentCategory.received,
    };
    final span = diagnostics?.begin(DiagnosticEvent.messages,
        target: _target(kind, category));
    try {
      final result = await _fetch(kind, page, cursor, category);
      _finishResult(span, result);
      return result;
    } catch (error) {
      _finishFailure(span, error);
      rethrow;
    }
  }

  /// Use the desktop reminder reset. The mobile unread endpoint is the
  /// authority for whether the interaction badges actually cleared.
  Future<void> clearNotificationReminders(
    Future<Map<String, dynamic>> Function(Uri, Map<String, dynamic>) post, {
    UnreadCounts? current,
  }) async {
    final identity = _identity;
    final uri = Uri.https('weibo.com', '/ajax/message/remind');
    final needMentionPosts = current == null ||
        !current.completeMentions ||
        (current.mentionPosts ?? current.mentions ?? 1) > 0;
    final needMentionComments = current == null ||
        !current.completeMentions ||
        (current.mentionComments ?? current.mentions ?? 1) > 0;
    final needComments = current == null || (current.comments ?? 1) > 0;
    final needLikes = current == null || (current.likes ?? 1) > 0;
    final reminders = <String, DiagnosticTarget>{
      if (needMentionPosts) ...{
        'mention_status': DiagnosticTarget.mentionedPosts,
        'attention_mention_status': DiagnosticTarget.mentionedPosts,
      },
      if (needMentionComments) ...{
        'all_mention_cmt': DiagnosticTarget.mentionedComments,
        'mention_cmt': DiagnosticTarget.mentionedComments,
        'attention_mention_cmt': DiagnosticTarget.mentionedComments,
      },
      if (needComments) ...{
        'cmt': DiagnosticTarget.receivedComments,
        'attention_cmt': DiagnosticTarget.receivedComments,
      },
      if (needLikes) 'attitude': DiagnosticTarget.likes,
    };
    if (reminders.isEmpty) {
      _ensureCurrent(identity);
      return;
    }
    final entries = reminders.entries.toList();
    FeedException? stopped;
    for (var i = 0; i < entries.length; i += 2) {
      final batch = entries.skip(i).take(2).toList();
      await Future.wait([
        for (final reminder in batch)
          () async {
            final span = diagnostics?.begin(DiagnosticEvent.messages,
                target: reminder.value);
            try {
              final json = await post(uri, {'type': reminder.key, 'value': 0});
              requireSuccess(json);
              if (weiboFlag(asMap(json['data'])['result']) != true) {
                throw const FeedException(
                    Copy.unableToReadNotificationsPleaseTryAgain);
              }
              span?.finish(DiagnosticOutcome.succeeded,
                  source: DiagnosticSource.desktop);
            } on FeedException catch (error) {
              _finishFailure(span, error);
              if (stopsFetch(error)) stopped = error;
            } catch (error) {
              // Try every category and let the caller reconcile even if a response
              // was lost or only some of the resets succeeded.
              _finishFailure(span, error);
            }
          }(),
      ]);
      if (stopped != null) throw stopped!;
    }
    _ensureCurrent(identity);
  }

  /// Visits page 1 of any remaining unread inbox category so Weibo's server
  /// clears categories not reset by `/ajax/message/remind` (or when desktop
  /// write sessions are unavailable).
  Future<void> clearUnreadCategories(
    UnreadCounts current, {
    Future<Map<String, dynamic>> Function(Uri)? getDesktop,
    Future<Map<String, dynamic>> Function(Uri)? getMobile,
  }) async {
    final identity = _identity;
    final needMentionPosts = !current.completeMentions ||
        (current.mentionPosts ?? current.mentions ?? 1) > 0;
    final needMentionComments = !current.completeMentions ||
        (current.mentionComments ?? current.mentions ?? 1) > 0;
    final needComments = (current.comments ?? 1) > 0;
    final needLikes = (current.likes ?? 1) > 0;

    final mobileTasks = <Future<void> Function()>[];
    final desktopTasks = <Future<void> Function()>[];
    void enqueue(
      Future<Map<String, dynamic>> Function(Uri)? read,
      Uri uri,
      DiagnosticTarget target,
      DiagnosticSource source,
    ) {
      if (read == null) return;
      final list =
          source == DiagnosticSource.desktop ? desktopTasks : mobileTasks;
      list.add(() async {
        final span = diagnostics?.begin(DiagnosticEvent.messages,
            target: target, source: source);
        try {
          final json = await read(uri);
          requireSuccess(json);
          span?.finish(DiagnosticOutcome.succeeded, source: source);
        } on FeedException catch (error) {
          _finishFailure(span, error);
          if (stopsFetch(error)) rethrow;
        } catch (error) {
          _finishFailure(span, error);
        }
      });
    }

    if (needMentionPosts) {
      enqueue(
        getMobile,
        Uri.https('m.weibo.cn', '/message/mentionsAt', {'page': '1'}),
        DiagnosticTarget.mentionedPosts,
        DiagnosticSource.mobile,
      );
      enqueue(
        getDesktop,
        Uri.https('weibo.com', '/ajax/statuses/mentions'),
        DiagnosticTarget.mentionedPosts,
        DiagnosticSource.desktop,
      );
    }
    if (needMentionComments) {
      enqueue(
        getMobile,
        Uri.https('m.weibo.cn', '/message/mentionsCmt', {'page': '1'}),
        DiagnosticTarget.mentionedComments,
        DiagnosticSource.mobile,
      );
      enqueue(
        getDesktop,
        Uri.https('weibo.com', '/ajax/comments/mentions'),
        DiagnosticTarget.mentionedComments,
        DiagnosticSource.desktop,
      );
    }
    if (needComments) {
      enqueue(
        getMobile,
        Uri.https('m.weibo.cn', '/message/cmt', {'page': '1'}),
        DiagnosticTarget.receivedComments,
        DiagnosticSource.mobile,
      );
      enqueue(
        getDesktop,
        Uri.https('weibo.com', '/ajax/message/cmt'),
        DiagnosticTarget.receivedComments,
        DiagnosticSource.desktop,
      );
    }
    if (needLikes) {
      enqueue(
        getMobile,
        Uri.https('m.weibo.cn', '/message/attitude', {'page': '1'}),
        DiagnosticTarget.likes,
        DiagnosticSource.mobile,
      );
      enqueue(
        getDesktop,
        Uri.https('weibo.com', '/ajax/message/attitudes'),
        DiagnosticTarget.likes,
        DiagnosticSource.desktop,
      );
    }

    Future<void> runHost(List<Future<void> Function()> hostTasks) async {
      for (var i = 0; i < hostTasks.length; i += 2) {
        final batch = hostTasks.skip(i).take(2).map((task) => task());
        _ensureCurrent(identity);
        await Future.wait(batch);
      }
    }

    await runHost(mobileTasks);
    await runHost(desktopTasks);
    _ensureCurrent(identity);
  }

  // Bounded in-memory set of posts confirmed deleted (e.g. by a detail open).
  static final Set<String> _knownDeletedPosts = <String>{};
  static void recordDeletedPost(String id) {
    if (_knownDeletedPosts.length >= 500) {
      _knownDeletedPosts.remove(_knownDeletedPosts.first);
    }
    _knownDeletedPosts.add(id);
  }

  static Future<bool?> knownDeletedPost(String id) async =>
      _knownDeletedPosts.contains(id) ? true : null;

  // Rate limits, challenges and account switches must not trigger a second
  // site request; session/other failures may fall back to the other site.
  static bool _stopsFallback(Object? error) =>
      error is FeedException &&
      (error.rateLimited ||
          const {
            FeedErrorKind.rateLimited,
            FeedErrorKind.wafChallenge,
            FeedErrorKind.accountChanged
          }.contains(error.effectiveKind));

  // Reads one site first (desktop preferred); falls back to the other only
  // after a non-stopping failure. Result order stays (mobile, desktop).
  Future<List<(String, MessagePage?, String?)>> _readPrimary(
      Map<String, dynamic> positions,
      String? cursor,
      Future<(String, MessagePage?, String?)> Function(String) read,
      Object? Function() failure) async {
    final hasMobile = positions['mobile'] is String &&
        !(cursor != null && cursor.startsWith('desktop:'));
    final hasDesktop = positions['desktop'] is String &&
        !(cursor != null && cursor.startsWith('mobile:'));
    const skippedMobile = ('mobile', null, null);
    const skippedDesktop = ('desktop', null, null);
    if (hasDesktop) {
      final desktop = await read('desktop');
      if (desktop.$2 != null || !hasMobile || _stopsFallback(failure())) {
        return [skippedMobile, desktop];
      }
      return [await read('mobile'), desktop];
    }
    return [hasMobile ? await read('mobile') : skippedMobile, skippedDesktop];
  }

  Future<bool?> checkPostDeleted(String id) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(id)) return null;
    final identity = _identity;
    try {
      final json =
          await getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': id}));
      if (identity != _identity) return null;
      final data = asMap(json['data']);
      if (json['ok'] == true || json['ok'] == 1) {
        if ('${data['idstr'] ?? data['id']}' != id) return null;
        return explicitlyDeleted(data);
      }
      final message =
          plainText('${json['msg'] ?? json['message'] ?? ''}').trim();
      return RegExp(r'^(?:该|此)?微博(?:已|已经)(?:被)?删除[。！!]?$').hasMatch(message)
          ? true
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<MessagePage> _fetchLikes(String? cursor) async {
    final identity = _identity;
    Map<String, dynamic> positions = {'mobile': '1', 'desktop': ''};
    if (cursor != null) {
      try {
        if (!cursor.startsWith('likes:')) throw const FormatException();
        positions = asMap(jsonDecode(cursor.substring(6)));
      } on FormatException {
        throw const FeedException(Copy.unableToLoadTheNextPageOf);
      }
    }

    Object? failure;
    Future<(String, MessagePage?, String?)> read(String source) async {
      final position = positions[source];
      if (position is! String) return (source, null, null);
      final desktop = source == 'desktop';
      try {
        final result = await _fetchSource(
            MessageKind.likes, desktop ? 1 : int.parse(position),
            desktop: desktop,
            category: CommentCategory.received,
            cursor: desktop && position.isNotEmpty ? position : null);
        final next = result.nextCursor?.substring(source.length + 1);
        return (source, result, next);
      } catch (error) {
        failure ??= error;
        // A timed-out first page can fill in missing results. Other errors on
        // an optional first-page source retain the mobile-only fallback.
        final timedOut = error is TimeoutException ||
            (error is FeedException &&
                error.displayMessage ==
                    Copy.requestTimedOutCheckYourConnectionAnd);
        return (source, null, cursor != null || timedOut ? position : null);
      }
    }

    final pages = await _readPrimary(positions, cursor, read, () => failure);
    _ensureCurrent(identity);
    final completed = pages.map((page) => page.$2).nonNulls.toList();
    if (completed.isEmpty) {
      throw failure ?? const FeedException(Copy.unableToLoadLikesRefreshToTry);
    }

    final merged = <String, MessageEntry>{};
    for (final page in completed) {
      for (final entry in page.items) {
        final previous = merged[entry.id];
        // Prefer the notification with a post or a comment over a bare record.
        if (previous == null ||
            (previous.post == null && entry.post != null) ||
            (previous.reply.isEmpty && entry.reply.isNotEmpty)) {
          merged[entry.id] = entry.retainingDeletedContent(previous);
        } else {
          merged[entry.id] =
              previous.supplementFrom(entry, includePostMetadata: true);
        }
      }
    }
    final desktop = pages.last.$2;
    if (merged.isEmpty && failure != null) {
      if (cursor == null &&
          desktop != null &&
          desktop.items.isEmpty &&
          !desktop.hasMore &&
          failure is _UnavailableMobileNotifications) {
        return const MessagePage([],
            source: 'desktop', sourceIds: [], hasMore: false);
      }
      throw failure!;
    }
    final ordered = merged.values.indexed.map((item) {
      final (index, entry) = item;
      final time = parseWeiboTime(entry.time)?.millisecondsSinceEpoch;
      return (index, entry, time);
    }).toList()
      ..sort((a, b) {
        final byTime = (b.$3 ?? 0).compareTo(a.$3 ?? 0);
        return byTime == 0 ? a.$1.compareTo(b.$1) : byTime;
      });
    final next = {
      for (final (source, _, position) in pages)
        if (position != null) source: position,
    };
    return MessagePage(
      [for (final item in ordered) item.$2],
      sourceIds: {for (final page in completed) ...page.sourceIds}.toList(),
      source: completed.length == 1 ? completed.single.source : null,
      hasMore: next.isNotEmpty,
      nextCursor: next.isEmpty ? null : 'likes:${jsonEncode(next)}',
    );
  }

  // Keep each site's pagination and failures independent while joining only
  // matching notification identities within this category and signed-in account.
  Future<MessagePage> _fetchComplement(
      MessageKind kind, Enum category, String? cursor) async {
    final mentions = kind == MessageKind.reposts;
    final comments =
        kind == MessageKind.comments || category == MentionCategory.comments;
    final prefix = mentions ? 'mentions:' : 'comments:';
    final identity = _identity;
    final expected = identity.$1;
    var positions = <String, dynamic>{
      'category': category.name,
      if (mentions) 'account': expected,
      'mobile': '1',
      'desktop': ''
    };
    if (cursor != null) {
      try {
        if (cursor.startsWith(prefix)) {
          positions = asMap(jsonDecode(cursor.substring(prefix.length)));
        } else if (!mentions && cursor.startsWith('mobile:')) {
          positions['mobile'] = cursor.substring(7);
        } else if (!mentions && cursor.startsWith('desktop:')) {
          positions['desktop'] = cursor.substring(8);
        } else {
          throw const FormatException();
        }
        if (positions['category'] != category.name ||
            (mentions && positions['account'] != expected) ||
            positions.keys.any((key) => !{
                  'category',
                  'mobile',
                  'desktop',
                  'mobileSignature',
                  if (mentions) ...{'account', 'desktopCoveredMobile'}
                }.contains(key)) ||
            (positions.containsKey('desktopCoveredMobile') &&
                (positions['desktopCoveredMobile'] != true ||
                    positions.containsKey('desktop') ||
                    !positions.containsKey('mobileSignature') ||
                    (int.tryParse('${positions['mobile']}') ?? 0) < 2)) ||
            (!positions.containsKey('mobile') &&
                !positions.containsKey('desktop')) ||
            (positions.containsKey('mobileSignature') &&
                positions['mobileSignature'] is! String) ||
            (positions.containsKey('mobile') &&
                (positions['mobile'] is! String ||
                    (int.tryParse(positions['mobile']) ?? 0) < 1)) ||
            (positions.containsKey('desktop') &&
                positions['desktop'] is! String)) {
          throw const FormatException();
        }
      } catch (_) {
        throw const FeedException(Copy.unableToLoadTheNextPageRefresh);
      }
    }
    Object? failure;
    String? mobileSignature = positions['mobileSignature'] as String?;
    Future<(String, MessagePage?, String?)> read(String source) async {
      final position = positions[source];
      if (position is! String) return (source, null, null);
      final desktop = source == 'desktop';
      try {
        final result = await _fetchSource(
            kind, desktop ? 1 : int.parse(position),
            desktop: desktop,
            category: category,
            cursor: desktop && position.isNotEmpty ? position : null);
        final signature = sha256
            .convert(utf8.encode(jsonEncode(result.sourceIds)))
            .toString();
        final repeated = !desktop &&
            result.sourceIds.isNotEmpty &&
            signature == mobileSignature;
        if (!desktop) mobileSignature = signature;
        return (
          source,
          result,
          repeated ? null : result.nextCursor?.substring(source.length + 1)
        );
      } catch (error) {
        // The preceding desktop terminal page already included every mobile
        // row from that batch. If the speculative mobile continuation has no
        // payload, stop this optional source until the next full refresh.
        if (!desktop &&
            positions['desktopCoveredMobile'] == true &&
            error is _UnavailableMobileNotifications) {
          return (
            source,
            const MessagePage([],
                source: 'mobile', sourceIds: [], hasMore: false),
            null
          );
        }
        if (failure is! FeedException ||
            (error is FeedException && error.needsSession)) failure = error;
        // An unavailable page stays pending. A source with no valid login can
        // be rediscovered on refresh after the user restores that site session.
        // A mobile feed that does not exist for this account will not appear
        // on a retried first page either (matching likes), and a trailing
        // `mobile: 1` request would only fail again. Later pages stay pending.
        final unavailable = !desktop &&
            cursor == null &&
            error is _UnavailableMobileNotifications;
        final retry = !unavailable &&
            (cursor != null || !(error is FeedException && error.needsSession));
        return (source, null, retry ? position : null);
      }
    }

    final results = await _readPrimary(positions, cursor, read, () => failure);
    _ensureCurrent(identity);
    final completed = results.map((result) => result.$2).nonNulls.toList();
    if (completed.isEmpty)
      throw failure is FeedException
          ? failure!
          : const FeedException(Copy.unableToLoadNotificationsTryAgain);
    final merged = <String, MessageEntry>{};
    for (final page in completed) {
      for (final entry in page.items) {
        final previous = merged[entry.id];
        merged[entry.id] = previous == null
            ? entry
            : previous.supplementFrom(entry,
                includePostMetadata: mentions || comments);
      }
    }
    // Sparse comment rows and tombstones can omit the actor. Match them only
    // when a single full identity exists for the comment ID.
    for (final incomplete in merged.values
        .where((entry) =>
            (comments || entry.deleted || entry.postDeleted) &&
            entry.id.endsWith(':'))
        .toList()) {
      final matches = merged.keys
          .where((key) => key != incomplete.id && key.startsWith(incomplete.id))
          .toList();
      if (matches.length == 1) {
        final previous = merged[matches.single]!;
        merged.remove(incomplete.id);
        merged[previous.id] = previous.supplementFrom(incomplete,
            includePostMetadata: comments || mentions);
      }
    }
    final mobile = results.first.$2;
    final desktop = results.last.$2;
    if (merged.isEmpty && failure != null) {
      if (cursor == null &&
          desktop != null &&
          desktop.items.isEmpty &&
          !desktop.hasMore &&
          failure is _UnavailableMobileNotifications) {
        return const MessagePage([],
            source: 'desktop', sourceIds: [], hasMore: false);
      }
      throw failure is FeedException
          ? failure!
          : const FeedException(Copy.unableToLoadNotificationsTryAgain);
    }
    final ordered = merged.values.indexed.toList()
      ..sort((a, b) {
        final timeOrder = (parseWeiboTime(b.$2.time)?.millisecondsSinceEpoch ??
                0)
            .compareTo(parseWeiboTime(a.$2.time)?.millisecondsSinceEpoch ?? 0);
        return timeOrder == 0 ? a.$1.compareTo(b.$1) : timeOrder;
      });
    final next = <String, dynamic>{
      for (final (source, _, position) in results)
        if (position != null) source: position
    };
    final desktopCoveredMobile = mentions &&
        (cursor == null || positions['desktop'] != '') &&
        next.containsKey('mobile') &&
        mobile != null &&
        mobile.sourceIds.isNotEmpty &&
        desktop != null &&
        !desktop.hasMore &&
        desktop.sourceIds.toSet().containsAll(mobile.sourceIds);
    final sources = completed.map((page) => page.source).toSet();
    return MessagePage(
      [for (final entry in ordered) entry.$2],
      source: sources.length == 1 ? sources.single : null,
      sourceIds: {for (final page in completed) ...page.sourceIds}.toList(),
      hasMore: next.isNotEmpty,
      nextCursor: next.isEmpty
          ? null
          : '$prefix${jsonEncode({
                  'category': category.name,
                  if (mentions) 'account': expected,
                  ...next,
                  if (desktopCoveredMobile) 'desktopCoveredMobile': true,
                  if (next.containsKey('mobile') && mobileSignature != null)
                    'mobileSignature': mobileSignature
                })}',
    );
  }

  Future<MessagePage> _fetch(
      MessageKind kind, int page, String? cursor, Enum category) async {
    if (kind == MessageKind.likes) return _fetchLikes(cursor);
    if (kind == MessageKind.comments && category != CommentCategory.following) {
      return _fetchComplement(kind, category, cursor);
    }
    if (kind == MessageKind.reposts &&
        (category == MentionCategory.posts ||
            category == MentionCategory.comments)) {
      return _fetchComplement(kind, category, cursor);
    }
    // These filters have only been verified on the desktop official page.
    if (category == CommentCategory.following ||
        category == MentionCategory.followingPosts ||
        category == MentionCategory.originalPosts ||
        category == MentionCategory.followingComments) {
      final prefix = 'filtered:${category.name}:';
      if (cursor != null && !cursor.startsWith(prefix)) {
        throw const FeedException(Copy.unableToLoadTheNextPageRefresh);
      }
      final result = await _fetchSource(kind, 1,
          desktop: true,
          category: category,
          cursor: cursor?.substring(prefix.length));
      return MessagePage(result.items,
          source: result.source,
          sourceIds: result.sourceIds,
          hasMore: result.hasMore,
          nextCursor: result.nextCursor == null
              ? null
              : '$prefix${result.nextCursor!.substring('desktop:'.length)}');
    }
    final key = (kind, category);
    if (cursor != null &&
        !cursor.startsWith('mobile:') &&
        !cursor.startsWith('desktop:')) {
      throw const FeedException(Copy.unableToLoadTheNextPageRefresh);
    }
    final desktop =
        cursor == null ? _workingSources[key] : cursor.startsWith('desktop:');
    final mobilePage = cursor?.startsWith('mobile:') == true
        ? int.tryParse(cursor!.substring(7))
        : page;
    if (mobilePage == null || mobilePage < 1) {
      throw const FeedException(Copy.unableToLoadTheNextPageRefresh);
    }
    if (desktop == null) return _discover(kind, category);
    MessagePage? first;
    try {
      first = await _fetchSource(kind, desktop ? 1 : mobilePage,
          desktop: desktop,
          category: category,
          cursor: desktop && cursor != null ? cursor.substring(8) : null);
      if (first.items.isNotEmpty || first.hasMore) {
        _workingSources[key] = desktop;
        return first;
      }
    } catch (_) {
      // A failing source never prevents trying the other protocol.
    }
    try {
      final other =
          await _fetchSource(kind, 1, desktop: !desktop, category: category);
      if (other.items.isNotEmpty || other.hasMore)
        _workingSources[key] = !desktop;
      return other;
    } catch (_) {
      // A genuine empty final page remains valid when the other site is down.
      if (first != null) return first;
      rethrow;
    }
  }

  // With no successful source yet, ask both independently. The first useful
  // result wins; an early empty response must not hide the other site's rows.
  Future<MessagePage> _discover(MessageKind kind, Enum category) {
    final done = Completer<MessagePage>();
    final results = <bool, MessagePage>{};
    Object? failure;
    var finished = 0;
    Future<void> attempt(bool desktop) async {
      try {
        final result =
            await _fetchSource(kind, 1, desktop: desktop, category: category);
        results[desktop] = result;
        if (!done.isCompleted && result.items.isNotEmpty) {
          _workingSources[(kind, category)] = desktop;
          done.complete(result);
        }
      } catch (error) {
        failure = error;
      } finally {
        finished++;
        if (finished == 2 && !done.isCompleted) {
          for (final entry in results.entries) {
            if (entry.value.hasMore) {
              _workingSources[(kind, category)] = entry.key;
              done.complete(entry.value);
              return;
            }
          }
          if (results.isNotEmpty) {
            done.complete(results.values.first);
          } else {
            done.completeError(failure!);
          }
        }
      }
    }

    unawaited(attempt(false));
    unawaited(attempt(true));
    return done.future;
  }

  Future<MessagePage> _fetchSource(MessageKind kind, int page,
      {required bool desktop, required Enum category, String? cursor}) async {
    final span = diagnostics?.begin(DiagnosticEvent.messageSource,
        target: _target(kind, category),
        source: desktop ? DiagnosticSource.desktop : DiagnosticSource.mobile);
    try {
      var demandActive = true;
      final reading = ReadDemand.whileCurrent(
          () => demandActive,
          () => _readSource(kind, page,
              desktop: desktop,
              category: category,
              cursor: cursor,
              span: span));
      final result = kind == MessageKind.comments || kind == MessageKind.reposts
          ? await reading.timeout(commentSourceTimeout, onTimeout: () {
              demandActive = false;
              throw TimeoutException(
                  'Message source timed out', commentSourceTimeout);
            })
          : await reading;
      _finishResult(span, result);
      return result;
    } catch (error) {
      _finishFailure(span, error);
      rethrow;
    }
  }

  Future<MessagePage> _readSource(MessageKind kind, int page,
      {required bool desktop,
      required Enum category,
      String? cursor,
      DiagnosticSpan? span}) async {
    final identity = _identity;
    final expected = identity.$1;
    if (desktop) {
      final account = await getDesktopJson(Uri.https(
          'weibo.com',
          '/ajax/statuses/config',
          {'type': 'uid', 'loginUid': expected ?? ''}));
      _ensureCurrent(identity);
      requireSuccess(account,
          endpoint: '/ajax/statuses/config', source: 'desktop');
      final uid = '${account['data'] ?? ''}';
      if (!RegExp(r'^[1-9]\d*$').hasMatch(uid)) {
        throw const FeedException(
          Copy.yourWebSessionHasExpiredPleaseLog,
          needsSession: true,
          kind: FeedErrorKind.sessionExpired,
          endpoint: '/ajax/statuses/config',
          source: 'desktop',
        );
      }
      if (expected != null && uid != expected) {
        throw const FeedException(
          Copy.theWebSessionsBelongToDifferentAccounts,
          needsSession: true,
          kind: FeedErrorKind.sessionExpired,
          endpoint: '/ajax/statuses/config',
          source: 'desktop',
        );
      }
    }
    final commentMention = category is MentionCategory && category.isComment;
    final path = desktop
        ? switch (kind) {
            MessageKind.comments => category == CommentCategory.sent
                ? '/ajax/message/myCmt'
                : '/ajax/message/cmt',
            MessageKind.reposts => commentMention
                ? '/ajax/comments/mentions'
                : '/ajax/statuses/mentions',
            MessageKind.likes => '/ajax/message/attitudes',
          }
        : switch (kind) {
            MessageKind.comments => category == CommentCategory.sent
                ? '/message/myCmt'
                : '/message/cmt',
            MessageKind.reposts =>
              commentMention ? '/message/mentionsCmt' : '/message/mentionsAt',
            MessageKind.likes => '/message/attitude',
          };
    final query = desktop
        ? <String, String>{
            if (category == CommentCategory.following ||
                category == MentionCategory.followingPosts ||
                category == MentionCategory.followingComments)
              'filter_by_author': '1',
            if (category == MentionCategory.originalPosts)
              'filter_by_type': '1',
            if (cursor != null) 'max_id': cursor,
          }
        : {'page': '$page'};
    final sourceName = desktop ? 'desktop' : 'mobile';
    final uri = Uri.https(desktop ? 'weibo.com' : 'm.weibo.cn', path,
        query.isEmpty ? null : query);
    final json = await (desktop ? getDesktopJson(uri) : getJson(uri));
    _ensureCurrent(identity);
    requireSuccess(json, endpoint: path, source: sourceName);
    final data = json['data'];
    // A false payload is not a parsed message list; try the other source.
    if (!desktop && data == false) {
      span?.finish(DiagnosticOutcome.invalidResponse, path: path);
      throw _UnavailableMobileNotifications(endpoint: path);
    }
    final envelope = asMap(data);
    final rows = desktop
        ? envelope[switch (kind) {
            MessageKind.comments => 'comments',
            MessageKind.reposts => commentMention ? 'comments' : 'statuses',
            MessageKind.likes => 'attitudes',
          }]
        : data is List
            ? data
            : envelope['data'];
    if (rows is! List) {
      span?.finish(DiagnosticOutcome.invalidResponse, path: path);
      throw FeedException(
        Copy.unableToReadNotificationsPleaseTryAgain,
        kind: FeedErrorKind.invalidResponse,
        endpoint: path,
        source: sourceName,
      );
    }
    final entries = <MessageEntry>[];
    final sourceIds = <String>[];
    final targetsComment = kind == MessageKind.comments || commentMention;
    Object? firstRowError;
    for (final raw in rows) {
      try {
        if (raw is! Map) {
          throw FeedException(
            Copy.unableToReadThisNotification,
            kind: FeedErrorKind.invalidResponse,
            endpoint: path,
            source: sourceName,
          );
        }
        final row = asMap(raw);
        final user = asMap(row['user']);
        final deleted = explicitlyDeleted(row);
        final postDeleted = targetsComment &&
            (weiboFlag(row['postDeleted']) == true ||
                weiboFlag(row['post_deleted']) == true);
        final likedComment = kind == MessageKind.likes
            ? asMap(row['comment'])
            : const <String, dynamic>{};
        final status = asMap(row['status']);
        final likedCommentStatus = asMap(likedComment['status']);
        final id = '${row['idstr'] ?? row['id'] ?? row['mid'] ?? ''}';
        if (id.isEmpty ||
            (!deleted && !postDeleted && user['screen_name'] is! String)) {
          throw FeedException(
            Copy.thisNotificationIsMissingRequiredInformation,
            kind: FeedErrorKind.invalidResponse,
            endpoint: path,
            source: sourceName,
          );
        }
        // Include actor in identity: likes can refer to the same target post.
        final uid = '${user['idstr'] ?? user['id'] ?? ''}';
        final key = '$id:$uid';
        // Mentions include original posts, reposts and (in their own tabs) comments.
        final target = kind == MessageKind.reposts && !commentMention
            ? row
            : likedCommentStatus.isNotEmpty
                ? likedCommentStatus
                : status;
        final targetId =
            '${target['idstr'] ?? target['id'] ?? target['mid'] ?? ''}';
        final emojiImages = <String, String>{};
        final imageAnchors = <(int, int), String>{};
        final webAnchors = <(int, int), String>{};
        final rawBody = '${row['text'] ?? ''}';
        final text = plainText(
          rawBody,
          emojiImages: emojiImages,
          imageAnchors: imageAnchors,
          webAnchors: webAnchors,
        );
        final webLinks = combineTextLinks(
          text,
          imageAnchors: imageAnchors,
          webAnchors: webAnchors,
        );
        final replyTarget = likedComment.isNotEmpty
            ? likedComment
            : asMap(row['reply_comment']);
        final reply =
            plainText('${replyTarget['text'] ?? ''}', emojiImages: emojiImages);
        final numericId = RegExp(r'^[1-9]\d*$');
        final replyId =
            '${replyTarget['idstr'] ?? replyTarget['id'] ?? replyTarget['mid'] ?? ''}';
        final replyUser = asMap(replyTarget['user']);
        final replyUid = '${replyUser['idstr'] ?? replyUser['id'] ?? ''}';
        final root = [
          row['rootidstr'],
          row['rootid'],
          replyTarget['rootidstr'],
          replyTarget['rootid'],
        ].map((value) => '${value ?? ''}').firstWhere(
              numericId.hasMatch,
              orElse: () => '',
            );
        var images = targetsComment
            ? parseCommentImages(row, subComment: replyTarget.isNotEmpty)
            : const <PostImage>[];
        if (images.isNotEmpty && !hasOwnCommentPhotoTextSignal(row)) {
          images = stripInheritedCommentImages(images, [
            if (replyTarget.isNotEmpty) parseCommentImages(replyTarget),
            if (replyTarget.isEmpty && target.isNotEmpty)
              parsePostImages(target),
          ]);
        }
        entries.add(MessageEntry(
          id: key,
          targetEntryId:
              kind != MessageKind.likes && numericId.hasMatch(id) ? id : null,
          rootCommentId: targetsComment && root.isNotEmpty ? root : null,
          author: plainText('${user['screen_name'] ?? '微博用户'}'),
          identity: UserIdentity.fromJson(user),
          uid: RegExp(r'^\d+$').hasMatch(uid) ? uid : null,
          avatar: imageUrl(user['profile_image_url']),
          systemText: text.isEmpty,
          text: text.isNotEmpty
              ? text
              : switch (kind) {
                  MessageKind.likes =>
                    likedComment.isNotEmpty ? '赞了你的评论' : '赞了你的微博',
                  MessageKind.reposts =>
                    commentMention ? '在评论中提及了你' : '在微博中提及了你',
                  MessageKind.comments => '发来一条评论',
                },
          time: '${row['created_at'] ?? ''}',
          reply: reply,
          replyId: numericId.hasMatch(replyId) ? replyId : null,
          replyAuthor: replyUser['screen_name'] is String
              ? plainText(replyUser['screen_name'] as String)
              : null,
          replyAuthorUid: numericId.hasMatch(replyUid) ? replyUid : null,
          replyAuthorAvatar: imageUrl(replyUser['profile_image_url']) ??
              imageUrl(replyUser['avatar_hd']),
          imageDataKnown: row.containsKey('pic') || row.containsKey('pics'),
          images: images,
          emojiImages: Map.unmodifiable(emojiImages),
          mentionLinks: parseMentionLinks('${row['text'] ?? ''}'),
          replyMentionLinks: parseMentionLinks('${replyTarget['text'] ?? ''}'),
          webLinks: webLinks,
          urlObjects: targetsComment
              ? _commentUrlObjects(row['url_objects'])
              : const [],
          hasDesktopCommentContext: targetsComment && desktop,
          deleted: deleted,
          postDeleted: postDeleted ||
              explicitlyDeleted(target) ||
              explicitlyDeleted(asMap(target['retweeted_status'])),
          post: targetId.isEmpty || explicitlyDeleted(target)
              ? null
              : WeiboPost.fromJson({...target, 'idstr': targetId}),
        ));
        sourceIds.add(key);
      } catch (rowError) {
        firstRowError ??= rowError;
      }
    }
    if (entries.isEmpty && rows.isNotEmpty && firstRowError != null) {
      throw firstRowError;
    }
    final maxPage = integer(envelope['maxPage']);
    final nextValue = envelope['next_cursor_str'] ?? envelope['next_cursor'];
    if (desktop &&
        nextValue != null &&
        nextValue is! String &&
        nextValue is! int) {
      throw FeedException(
        Copy.unableToLoadTheNextPageTry,
        kind: FeedErrorKind.invalidResponse,
        endpoint: path,
        source: sourceName,
      );
    }
    final next = '${nextValue ?? ''}';
    final nextCursor = desktop && next.isNotEmpty && next != '0' ? next : null;
    final hasMore = desktop
        ? nextCursor != null && nextCursor != cursor
        : rows.isNotEmpty &&
            (maxPage == null || maxPage <= 0 || page < maxPage);
    return MessagePage(entries,
        source: desktop ? 'desktop' : 'mobile',
        sourceIds: sourceIds,
        hasMore: hasMore,
        nextCursor: hasMore
            ? (desktop ? 'desktop:$nextCursor' : 'mobile:${page + 1}')
            : null);
  }
}

// Fixed schema keys only; never emit message bodies, account IDs or cookies.
String messageResponseShape(Map<String, dynamic> json) {
  Object describe(Object? value, int depth) {
    if (value == null) return 'null';
    if (value is List) return 'list(${value.length})';
    if (value is Map && depth < 3) {
      return {
        for (final key in [
          'data',
          'comments',
          'attitudes',
          'statuses',
          'list',
          'items',
          'cards',
          'maxPage',
          'max_id',
          'next_cursor',
          'total_number'
        ])
          if (value.containsKey(key)) key: describe(value[key], depth + 1)
      };
    }
    if (value is Map) return 'map';
    if (value is String) return value.isEmpty ? 'empty-string' : 'string';
    if (value is num) return 'number';
    if (value is bool) return 'bool';
    return 'other';
  }

  return 'data=${describe(json['data'], 0)}';
}
