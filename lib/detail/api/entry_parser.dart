import '../../feed/feed_data.dart';
import '../../identity/user_identity.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../../supertopics/supertopic_link.dart';
import '../../text/mention_links.dart';
import 'comment_images.dart';
import 'detail_models.dart';

final _replyTargetPrefix = RegExp(r'^回复\s*@([^\s:：]+)\s*[:：]');

String _extractReplyTargetAuthor(String text) =>
    _replyTargetPrefix.firstMatch(text.trimLeft())?.group(1)?.trim() ?? '';

DetailEntries parseCursorEntries(
    Map<String, dynamic> data, Object? rows, FeedCursor? previous,
    {Map<String, String> extra = const {},
    bool sortByTimeDesc = false,
    bool subComment = false,
    String? source}) {
  DetailEntry? rootComment;
  String? parentId;
  String? parentAuthor;
  var parentImages = const <PostImage>[];
  if (subComment) {
    final rawRoot = data['rootComment'];
    final rootMap = rawRoot is List && rawRoot.isNotEmpty
        ? asMap(rawRoot.first)
        : asMap(rawRoot);
    if (rootMap.isNotEmpty) {
      parentId = '${rootMap['idstr'] ?? rootMap['id'] ?? ''}'.trim();
      parentAuthor =
          plainText('${asMap(rootMap['user'])['screen_name'] ?? ''}').trim();
      parentImages = parseCommentImages(rootMap);
      try {
        rootComment =
            parseDetailEntries([rootMap], DetailTab.comments).firstOrNull;
      } catch (_) {
        // A malformed optional root must not discard valid replies.
      }
    }
  }
  final parsed = parseDetailEntries(
    rows,
    DetailTab.comments,
    subComment: subComment,
    parentId: parentId,
    parentAuthor: parentAuthor,
    parentImages: parentImages,
  );
  final entries = sortByTimeDesc ? sortRepliesByTime(parsed) : parsed;
  final max = '${data['max_id_str'] ?? data['max_id'] ?? '0'}';
  final next = FeedCursor({
    ...extra,
    'max_id': max,
    if (data['max_id_type'] != null) 'max_id_type': '${data['max_id_type']}',
  });
  final more = max.isNotEmpty && max != '0' && !next.sameAs(previous);
  final rawTrends = plainText('${data['trendsText'] ?? ''}').trim();
  return DetailEntries(
    entries,
    hasMore: more,
    rootComment: rootComment,
    cursor: more ? next : null,
    trendsText: rawTrends.isEmpty ? null : rawTrends,
    totalNumber: integer(data['total_number']),
    source: source,
    maxIdType: data['max_id_type']?.toString(),
  );
}

List<DetailEntry> _previewReplies(
  Map<String, dynamic> row, {
  required String parentId,
  required String parentAuthor,
  required List<PostImage> parentImages,
}) {
  final rows = row['comments'];
  if (rows is! List || rows.isEmpty) return const [];
  try {
    return List.unmodifiable(parseDetailEntries(
      rows,
      DetailTab.comments,
      subComment: true,
      parentId: parentId,
      parentAuthor: parentAuthor,
      parentImages: parentImages,
    ));
  } catch (_) {
    // A malformed preview never hides the parent comment.
    return const [];
  }
}

List<DetailEntry> parseDetailEntries(
  Object? rows,
  DetailTab tab, {
  bool subComment = false,
  String? parentId,
  String? parentAuthor,
  List<PostImage> parentImages = const [],
}) {
  if (rows is! List)
    throw const FeedException(Copy.unableToReadTheListPleaseTry);
  if (tab == DetailTab.comments && subComment) {
    return _parseSubCommentEntries(
      rows,
      parentId: parentId,
      parentAuthor: parentAuthor,
      parentImages: parentImages,
    );
  }
  final entries = <DetailEntry>[];
  var inFoldedSection = false;
  var sawNoticeRow = false;
  for (final raw in rows) {
    final row = asMap(raw);
    var user = asMap(row['user']);
    if (user.isEmpty && tab == DetailTab.likes) user = row;
    final entryId = '${row['idstr'] ?? row['id'] ?? user['id'] ?? ''}'.trim();
    if (entryId.isEmpty || user.isEmpty) {
      final looksLikeNotice = tab == DetailTab.comments &&
          !subComment &&
          (row['text'] != null ||
              row['title'] != null ||
              row['tips'] != null ||
              row['type'] != null ||
              row['card_type'] != null);
      if (looksLikeNotice) {
        sawNoticeRow = true;
        final marker =
            plainText('${row['text'] ?? row['title'] ?? row['tips'] ?? ''}');
        if (marker.contains('折叠')) {
          inFoldedSection = true;
        }
        continue;
      }
      throw const FeedException(
          Copy.theResponseIsMissingRequiredInformationTry);
    }
    final isFolded = tab == DetailTab.comments &&
        !subComment &&
        (inFoldedSection ||
            weiboFlag(row['is_folded']) == true ||
            weiboFlag(row['folded']) == true ||
            integer(row['fold']) == 1);
    final emojiImages = <String, String>{};
    final hasOwnPhotoText =
        tab == DetailTab.comments && hasOwnCommentPhotoTextSignal(row);
    final rawImages = tab == DetailTab.comments
        ? parseCommentImages(row)
        : const <PostImage>[];
    final images =
        rawImages.isNotEmpty && !hasOwnPhotoText && row['status'] is Map
            ? stripInheritedCommentImages(
                rawImages, [parsePostImages(asMap(row['status']))])
            : rawImages;
    // The photo is rendered below the text, so drop its link placeholder.
    final markup = images.isEmpty
        ? '${row['text'] ?? ''}'
        : stripCommentImageLabel('${row['text'] ?? ''}');
    final imageAnchors = <(int, int), String>{};
    final webAnchors = <(int, int), String>{};
    var text = plainText(
      markup,
      emojiImages: emojiImages,
      imageAnchors: imageAnchors,
      webAnchors: webAnchors,
    );
    if (images.isNotEmpty) text = stripBareCommentLabel(text);
    final webLinks = combineTextLinks(
      text,
      imageAnchors: imageAnchors,
      webAnchors: webAnchors,
    );
    final author = '${user['screen_name'] ?? '微博用户'}';
    final post = tab == DetailTab.reposts ? WeiboPost.fromJson(row) : null;
    final parsedSuperTopicLinks = parseSuperTopicLinks(markup);
    final superTopicLinks = post != null && post.superTopicLinks.isNotEmpty
        ? Map<String, String>.unmodifiable({
            ...parsedSuperTopicLinks,
            ...post.superTopicLinks,
          })
        : parsedSuperTopicLinks;
    entries.add(DetailEntry(
        id: entryId,
        uid: isPositiveNumericId('${user['idstr'] ?? user['id'] ?? ''}')
            ? '${user['idstr'] ?? user['id']}'
            : null,
        author: author,
        identity: UserIdentity.fromJson(user),
        avatar:
            imageUrl(user['profile_image_url']) ?? imageUrl(user['avatar_hd']),
        text: text,
        emojiImages: Map.unmodifiable(emojiImages),
        mentionLinks: parseMentionLinks(markup),
        superTopicLinks: superTopicLinks,
        webLinks: webLinks,
        images: images,
        hasOwnPhotoText: hasOwnPhotoText,
        liked: weiboFlag(row['liked']),
        likeCount: integer(row['like_count']) ?? integer(row['like_counts']),
        time: '${row['created_at'] ?? ''}',
        region: normalizeRegion(
            row['region_name'] ?? row['ip_location'] ?? row['source']),
        replyCount: integer(row['total_number']) ??
            integer(row['reply_count']) ??
            (row['comments'] is List ? (row['comments'] as List).length : null),
        replies: tab == DetailTab.comments
            ? _previewReplies(
                row,
                parentId: entryId,
                parentAuthor: author,
                parentImages: images,
              )
            : const [],
        folded: isFolded,
        post: post));
  }
  if (rows.isNotEmpty && entries.isEmpty && !sawNoticeRow) {
    throw const FeedException(Copy.theResponseIsMissingRequiredInformationTry);
  }
  return entries;
}

List<DetailEntry> _parseSubCommentEntries(
  List<dynamic> rows, {
  String? parentId,
  String? parentAuthor,
  List<PostImage> parentImages = const [],
}) {
  final normalizedParentId = parentId?.trim() ?? '';
  final normalizedParentAuthor = parentAuthor?.trim() ?? '';
  final staged = <({
    Map<String, dynamic> row,
    Map<String, dynamic> user,
    String id,
    String author,
    List<PostImage> rawImages,
    bool hasOwnPhotoText,
    String replyTargetId,
    String replyTargetAuthor,
    Map<String, dynamic> replyComment,
    Map<String, dynamic> replyCommentUser,
    String replyTargetUserName,
    List<PostImage> replyCommentImages,
  })>[];

  for (final raw in rows) {
    final row = asMap(raw);
    final user = asMap(row['user']);
    final entryId = '${row['idstr'] ?? row['id'] ?? user['id'] ?? ''}'.trim();
    if (entryId.isEmpty || user.isEmpty)
      throw const FeedException(
          Copy.theResponseIsMissingRequiredInformationTry);
    final author = '${user['screen_name'] ?? '微博用户'}';
    final rawImages = parseCommentImages(row, subComment: true);
    final replyComment = asMap(row['reply_comment']);
    final replyTargetId =
        '${replyComment['idstr'] ?? replyComment['id'] ?? ''}'.trim();
    final replyCommentUser = asMap(replyComment['user']);
    final replyTargetUserName =
        plainText('${replyCommentUser['screen_name'] ?? ''}').trim();
    final replyTargetAuthor = replyTargetUserName.isNotEmpty
        ? replyTargetUserName
        : _extractReplyTargetAuthor(plainText('${row['text'] ?? ''}'));
    final replyCommentImages = replyComment.isNotEmpty
        ? parseCommentImages(replyComment)
        : const <PostImage>[];
    staged.add((
      row: row,
      user: user,
      id: entryId,
      author: author,
      rawImages: rawImages,
      hasOwnPhotoText: hasOwnCommentPhotoTextSignal(row),
      replyTargetId: replyTargetId,
      replyTargetAuthor: replyTargetAuthor,
      replyComment: replyComment,
      replyCommentUser: replyCommentUser,
      replyTargetUserName: replyTargetUserName,
      replyCommentImages: replyCommentImages,
    ));
  }

  final entries = <DetailEntry>[];
  for (final item in staged) {
    var images = item.rawImages;
    if (images.isNotEmpty && !item.hasOwnPhotoText) {
      final targets = <List<PostImage>>[];
      if (item.replyCommentImages.isNotEmpty) {
        targets.add(item.replyCommentImages);
      }
      if (item.replyTargetId.isNotEmpty) {
        if (item.replyTargetId == normalizedParentId &&
            parentImages.isNotEmpty) {
          targets.add(parentImages);
        }
        for (final other in staged) {
          if (other.id != item.id &&
              other.id == item.replyTargetId &&
              other.rawImages.isNotEmpty) {
            targets.add(other.rawImages);
          }
        }
      }
      if (item.replyTargetAuthor.isNotEmpty) {
        if (item.replyTargetAuthor == normalizedParentAuthor &&
            parentImages.isNotEmpty) {
          targets.add(parentImages);
        }
        for (final other in staged) {
          if (other.id != item.id &&
              other.author.trim() == item.replyTargetAuthor &&
              other.rawImages.isNotEmpty) {
            targets.add(other.rawImages);
          }
        }
      }
      if (item.replyTargetId.isEmpty &&
          item.replyTargetAuthor.isEmpty &&
          parentImages.isNotEmpty) {
        targets.add(parentImages);
      }
      images = stripInheritedCommentImages(images, targets);
    }

    final row = item.row;
    final user = item.user;
    final emojiImages = <String, String>{};
    final rawText = '${row['text'] ?? ''}';
    final markup = images.isEmpty ? rawText : stripCommentImageLabel(rawText);
    final imageAnchors = <(int, int), String>{};
    final webAnchors = <(int, int), String>{};
    var text = plainText(
      markup,
      emojiImages: emojiImages,
      imageAnchors: imageAnchors,
      webAnchors: webAnchors,
    );
    if (images.isNotEmpty) text = stripBareCommentLabel(text);
    final webLinks = combineTextLinks(
      text,
      imageAnchors: imageAnchors,
      webAnchors: webAnchors,
    );
    final strongReplyToId = (item.replyTargetId.isNotEmpty &&
            item.replyTargetId != '0' &&
            item.replyTargetId != item.id)
        ? item.replyTargetId
        : null;
    ReplyTargetSummary? replyTarget;
    if (strongReplyToId != null) {
      final rawSummaryUid =
          '${item.replyCommentUser['idstr'] ?? item.replyCommentUser['id'] ?? ''}'
              .trim();
      final rawReplyMarkup =
          '${item.replyComment['text'] ?? row['reply_original_text'] ?? ''}';
      final summaryImages =
          List<PostImage>.unmodifiable(item.replyCommentImages);
      final summaryMarkup = summaryImages.isEmpty
          ? rawReplyMarkup
          : stripCommentImageLabel(rawReplyMarkup);
      final summaryEmojiImages = <String, String>{};
      final summaryImageAnchors = <(int, int), String>{};
      final summaryWebAnchors = <(int, int), String>{};
      var summaryText = plainText(
        summaryMarkup,
        emojiImages: summaryEmojiImages,
        imageAnchors: summaryImageAnchors,
        webAnchors: summaryWebAnchors,
      );
      if (summaryImages.isNotEmpty) {
        summaryText = stripBareCommentLabel(summaryText);
      }
      final summaryWebLinks = combineTextLinks(
        summaryText,
        imageAnchors: summaryImageAnchors,
        webAnchors: summaryWebAnchors,
      );
      final nestedReply = asMap(item.replyComment['reply_comment']);
      final nestedId =
          '${nestedReply['idstr'] ?? nestedReply['id'] ?? ''}'.trim();
      final parentReplyId = (nestedId.isNotEmpty &&
              nestedId != '0' &&
              nestedId != strongReplyToId &&
              nestedId != item.id)
          ? nestedId
          : null;
      replyTarget = ReplyTargetSummary(
        id: strongReplyToId,
        author: item.replyTargetUserName,
        uid: isPositiveNumericId(rawSummaryUid) ? rawSummaryUid : null,
        avatar: imageUrl(item.replyCommentUser['profile_image_url']) ??
            imageUrl(item.replyCommentUser['avatar_hd']),
        text: summaryText,
        time: '${item.replyComment['created_at'] ?? ''}',
        images: summaryImages,
        emojiImages: Map.unmodifiable(summaryEmojiImages),
        mentionLinks: parseMentionLinks(summaryMarkup),
        superTopicLinks: parseSuperTopicLinks(summaryMarkup),
        webLinks: summaryWebLinks,
        parentReplyId: parentReplyId,
      );
    }
    entries.add(DetailEntry(
        id: item.id,
        uid: isPositiveNumericId('${user['idstr'] ?? user['id'] ?? ''}')
            ? '${user['idstr'] ?? user['id']}'
            : null,
        author: item.author,
        identity: UserIdentity.fromJson(user),
        avatar:
            imageUrl(user['profile_image_url']) ?? imageUrl(user['avatar_hd']),
        text: text,
        emojiImages: Map.unmodifiable(emojiImages),
        mentionLinks: parseMentionLinks(markup),
        superTopicLinks: parseSuperTopicLinks(markup),
        webLinks: webLinks,
        images: images,
        hasOwnPhotoText: item.hasOwnPhotoText,
        replyToId: strongReplyToId,
        replyTarget: replyTarget,
        liked: weiboFlag(row['liked']),
        likeCount: integer(row['like_count']) ?? integer(row['like_counts']),
        time: '${row['created_at'] ?? ''}',
        region: normalizeRegion(
            row['region_name'] ?? row['ip_location'] ?? row['source']),
        replyCount: integer(row['total_number']) ??
            integer(row['reply_count']) ??
            (row['comments'] is List
                ? (row['comments'] as List).length
                : null)));
  }
  return entries;
}

/// Orders replies newest first, with undated replies after dated ones.
List<DetailEntry> sortRepliesByTime(Iterable<DetailEntry> replies) {
  final list = replies.toList(growable: false);
  if (list.length < 2) return list;
  final keyed = [
    for (final (index, entry) in list.indexed)
      (
        entry: entry,
        index: index,
        time: parseWeiboTime(entry.time.trim()),
        id: BigInt.tryParse(entry.id),
      ),
  ];
  keyed.sort((a, b) {
    final time = _compareNewestFirst(a.time, b.time);
    if (time != 0) return time;
    final id = _compareNewestFirst(a.id, b.id);
    if (id != 0) return id;
    return a.index.compareTo(b.index);
  });
  return [for (final item in keyed) item.entry];
}

int _compareNewestFirst<T extends Comparable<T>>(T? a, T? b) {
  if (a == null) return b == null ? 0 : 1;
  if (b == null) return -1;
  return b.compareTo(a);
}
