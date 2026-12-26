import '../../feed/feed_data.dart';
import '../../identity/user_identity.dart';
import '../../l10n/copy.dart';

enum DetailOrder { time, hot }

enum DetailTab { reposts, comments, likes }

extension DetailTabLabel on DetailTab {
  Copy get label => switch (this) {
        DetailTab.reposts => Copy.repost,
        DetailTab.comments => Copy.comment,
        DetailTab.likes => Copy.likes,
      };
}

class PostDetail {
  const PostDetail(this.post,
      {this.visibility,
      this.canRepost,
      this.liked,
      this.favorited,
      this.warning});
  final WeiboPost post;
  final String? visibility;
  // null means unknown, not permission granted or denied.
  final bool? canRepost;
  final bool? liked, favorited;
  final Object? warning;
}

class ReplyTargetSummary {
  const ReplyTargetSummary({
    required this.id,
    this.author = '',
    this.uid,
    this.avatar,
    this.text = '',
    this.time = '',
    this.images = const [],
    this.emojiImages = const {},
    this.mentionLinks = const {},
    this.superTopicLinks = const {},
    this.webLinks = const {},
    this.parentReplyId,
  });

  final String id;
  final String author;
  final String? uid, avatar;
  final String text, time;
  final List<PostImage> images;
  final Map<String, String> emojiImages,
      mentionLinks,
      superTopicLinks,
      webLinks;
  final String? parentReplyId;
}

class DetailEntry {
  const DetailEntry(
      {required this.id,
      required this.author,
      this.identity = const UserIdentity(),
      required this.text,
      this.avatar,
      this.uid,
      this.time = '',
      this.region = '',
      this.replyCount,
      this.liked,
      this.likeCount,
      this.emojiImages = const {},
      this.mentionLinks = const {},
      this.superTopicLinks = const {},
      this.webLinks = const {},
      this.images = const [],
      this.hasOwnPhotoText = false,
      this.replies = const [],
      this.replyToId,
      this.replyTarget,
      this.folded = false,
      this.post});
  final Map<String, String> emojiImages,
      mentionLinks,
      superTopicLinks,
      webLinks;
  final List<PostImage> images;
  final bool hasOwnPhotoText;

  /// Preview sub-comments (楼中楼) embedded in the comment row, if any.
  final List<DetailEntry> replies;
  final String? replyToId;
  final ReplyTargetSummary? replyTarget;
  final String id, author, text, time, region;
  final UserIdentity identity;
  final String? avatar, uid;
  final WeiboPost? post;
  final int? replyCount, likeCount;
  final bool? liked;
  final bool folded;

  DetailEntry copyWith({
    int? replyCount,
    List<DetailEntry>? replies,
    List<PostImage>? images,
    bool? liked,
    int? likeCount,
    String? replyToId,
    ReplyTargetSummary? replyTarget,
  }) =>
      DetailEntry(
        id: id,
        author: author,
        identity: identity,
        text: text,
        avatar: avatar,
        uid: uid,
        time: time,
        region: region,
        post: post,
        folded: folded,
        emojiImages: emojiImages,
        mentionLinks: mentionLinks,
        superTopicLinks: superTopicLinks,
        webLinks: webLinks,
        images: images ?? this.images,
        hasOwnPhotoText: hasOwnPhotoText,
        replies: replies ?? this.replies,
        replyToId: replyToId ?? this.replyToId,
        replyTarget: replyTarget ?? this.replyTarget,
        replyCount: replyCount ?? this.replyCount,
        liked: liked ?? this.liked,
        likeCount: likeCount ?? this.likeCount,
      );

  DetailEntry withFolded(bool value) => folded == value
      ? this
      : DetailEntry(
          id: id,
          author: author,
          identity: identity,
          text: text,
          avatar: avatar,
          uid: uid,
          time: time,
          region: region,
          replyCount: replyCount,
          liked: liked,
          likeCount: likeCount,
          emojiImages: emojiImages,
          mentionLinks: mentionLinks,
          superTopicLinks: superTopicLinks,
          webLinks: webLinks,
          images: images,
          hasOwnPhotoText: hasOwnPhotoText,
          replies: replies,
          replyToId: replyToId,
          replyTarget: replyTarget,
          folded: value,
          post: post,
        );
}

class DetailEntries {
  const DetailEntries(
    this.entries, {
    required this.hasMore,
    this.cursor,
    this.trendsText,
    this.totalNumber,
    this.source,
    this.maxIdType,
    this.rootComment,
  });
  final DetailEntry? rootComment;
  final List<DetailEntry> entries;
  final bool hasMore;
  final FeedCursor? cursor;
  final String? trendsText;
  final int? totalNumber;
  final String? source;
  final String? maxIdType;
}
