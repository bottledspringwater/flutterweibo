import '../../detail/post_detail_api.dart'
    show
        hasOwnCommentPhotoTextSignal,
        parseCommentImages,
        stripInheritedCommentImages;
import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../feed/models/weibo_rich_text.dart' show labelRowLinks;
import '../../identity/user_identity.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../../text/mention_links.dart';
import '../message_sync.dart';
import 'message_models.dart';

String? _positiveIdOrNull(Object? value) {
  if (value == null) return null;
  final text = value is String ? value : '$value';
  return isPositiveNumericId(text) ? text : null;
}

String? _firstPositiveId(Object? a, Object? b, Object? c, Object? d) =>
    _positiveIdOrNull(a) ??
    _positiveIdOrNull(b) ??
    _positiveIdOrNull(c) ??
    _positiveIdOrNull(d);

MessagePage parseMessageSourcePage({
  required MessageKind kind,
  required int page,
  required bool desktop,
  required Enum category,
  String? cursor,
  DiagnosticSpan? span,
  required Map<String, dynamic> json,
  required String path,
  required String sourceName,
}) {
  final commentMention = category is MentionCategory && category.isComment;
  final data = json['data'];
  // A false payload is not a parsed message list; try the other source.
  if (!desktop && data == false) {
    span?.finish(DiagnosticOutcome.invalidResponse, path: path);
    throw UnavailableMobileNotifications(endpoint: path);
  }
  final envelope = readJsonMap(data);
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
      final row = readJsonMap(raw);
      final user = readJsonMap(row['user']);
      final deleted = explicitlyDeleted(row);
      final postDeleted = targetsComment &&
          (weiboFlag(row['postDeleted']) == true ||
              weiboFlag(row['post_deleted']) == true);
      final likedComment = kind == MessageKind.likes
          ? readJsonMap(row['comment'])
          : const <String, dynamic>{};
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
      final likedCommentStatus = likedComment.isNotEmpty
          ? readJsonMap(likedComment['status'])
          : const <String, dynamic>{};
      // Mentions include original posts, reposts and (in their own tabs) comments.
      final target = kind == MessageKind.reposts && !commentMention
          ? row
          : likedCommentStatus.isNotEmpty
              ? likedCommentStatus
              : readJsonMap(row['status']);
      final targetId =
          '${target['idstr'] ?? target['id'] ?? target['mid'] ?? ''}';
      final emojiImages = <String, String>{};
      final imageAnchors = <(int, int), String>{};
      final webAnchors = <(int, int), String>{};
      final rawBody = '${row['text'] ?? row['text_raw'] ?? ''}';
      final parsed = plainText(
        rawBody,
        emojiImages: emojiImages,
        imageAnchors: imageAnchors,
        webAnchors: webAnchors,
      );
      final (value: text, links: webLinks) =
          labelRowLinks(parsed, rawBody, row, imageAnchors, webAnchors);
      final replyTarget = likedComment.isNotEmpty
          ? likedComment
          : readJsonMap(row['reply_comment']);
      final rawReplyBody = '${replyTarget['text'] ?? ''}';
      final reply = rawReplyBody.isEmpty
          ? ''
          : plainText(rawReplyBody, emojiImages: emojiImages);
      final replyId =
          '${replyTarget['idstr'] ?? replyTarget['id'] ?? replyTarget['mid'] ?? ''}';
      final replyUser = replyTarget.isNotEmpty
          ? readJsonMap(replyTarget['user'])
          : const <String, dynamic>{};
      final replyUid = '${replyUser['idstr'] ?? replyUser['id'] ?? ''}';
      final root = targetsComment
          ? _firstPositiveId(
              row['rootidstr'],
              row['rootid'],
              replyTarget['rootidstr'],
              replyTarget['rootid'],
            )
          : null;
      var images = targetsComment
          ? parseCommentImages(row, subComment: replyTarget.isNotEmpty)
          : const <PostImage>[];
      if (images.isNotEmpty && !hasOwnCommentPhotoTextSignal(row)) {
        images = stripInheritedCommentImages(images, [
          if (replyTarget.isNotEmpty) parseCommentImages(replyTarget),
          if (replyTarget.isEmpty && target.isNotEmpty) parsePostImages(target),
        ]);
      }
      entries.add(MessageEntry(
        id: key,
        targetEntryId:
            kind != MessageKind.likes && isPositiveNumericId(id) ? id : null,
        rootCommentId: root,
        author: plainText('${user['screen_name'] ?? '微博用户'}'),
        identity: UserIdentity.fromJson(user),
        uid: isAsciiDigits(uid) ? uid : null,
        avatar: user.isEmpty ? null : imageUrl(user['profile_image_url']),
        systemText: text.isEmpty,
        text: text.isNotEmpty
            ? text
            : switch (kind) {
                MessageKind.likes =>
                  likedComment.isNotEmpty ? '赞了你的评论' : '赞了你的微博',
                MessageKind.reposts => commentMention ? '在评论中提及了你' : '在微博中提及了你',
                MessageKind.comments => '发来一条评论',
              },
        time: '${row['created_at'] ?? ''}',
        reply: reply,
        replyId: isPositiveNumericId(replyId) ? replyId : null,
        replyAuthor: replyUser['screen_name'] is String
            ? plainText(replyUser['screen_name'] as String)
            : null,
        replyAuthorUid: isPositiveNumericId(replyUid) ? replyUid : null,
        replyAuthorAvatar: replyUser.isEmpty
            ? null
            : imageUrl(replyUser['profile_image_url']) ??
                imageUrl(replyUser['avatar_hd']),
        imageDataKnown: row.containsKey('pic') || row.containsKey('pics'),
        images: images,
        emojiImages:
            emojiImages.isEmpty ? const {} : Map.unmodifiable(emojiImages),
        mentionLinks: parseMentionLinks(rawBody),
        replyMentionLinks:
            rawReplyBody.isEmpty ? const {} : parseMentionLinks(rawReplyBody),
        webLinks: webLinks,
        urlObjects:
            targetsComment ? commentUrlObjects(row['url_objects']) : const [],
        hasDesktopCommentContext: targetsComment && desktop,
        deleted: deleted,
        postDeleted: postDeleted ||
            explicitlyDeleted(target) ||
            explicitlyDeleted(readJsonMap(target['retweeted_status'])),
        post: targetId.isEmpty || explicitlyDeleted(target)
            ? null
            : WeiboPost.fromJson(
                target['idstr'] is String && target['idstr'] == targetId
                    ? target
                    : {...target, 'idstr': targetId}),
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
      : rows.isNotEmpty && (maxPage == null || maxPage <= 0 || page < maxPage);
  return MessagePage(entries,
      source: desktop ? 'desktop' : 'mobile',
      sourceIds: sourceIds,
      hasMore: hasMore,
      nextCursor: hasMore
          ? (desktop ? 'desktop:$nextCursor' : 'mobile:${page + 1}')
          : null);
}
