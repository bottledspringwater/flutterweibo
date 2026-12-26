import 'package:material_ui/material_ui.dart';
import '../../detail/post_detail_api.dart';
import '../../detail/post_detail_page.dart';
import '../messages_api.dart';

Widget? notificationDetailPage(
  MessageEntry entry, {
  required MessageKind kind,
  required Enum category,
  required MessagesApi api,
}) {
  final post = entry.post;
  if (post == null) return null;
  final isComment = kind == MessageKind.comments ||
      (category is MentionCategory && category.isComment);
  final original =
      kind == MessageKind.reposts && !isComment ? post.retweet : null;
  final id = entry.targetEntryId;
  final detailApi = PostDetailApi(getJson: api.getJson);
  final rootId = isComment ? entry.threadRootCommentId : null;
  if (rootId != null && id != null) {
    return PostDetailPage(
      initial: post,
      api: detailApi,
      focusParentCommentId: rootId,
      focusCommentId: id,
      focusComment: DetailEntry(
        id: id,
        author: entry.author,
        identity: entry.identity,
        uid: entry.uid,
        text: entry.systemText ? '' : entry.text,
        avatar: entry.avatar,
        time: entry.time,
        emojiImages: entry.emojiImages,
        mentionLinks: entry.mentionLinks,
        images: entry.images,
      ),
      focusParent: entry.replyId == rootId &&
              (entry.reply.isNotEmpty ||
                  entry.replyAuthor != null ||
                  entry.replyAuthorUid != null)
          ? DetailEntry(
              id: rootId,
              author: entry.replyAuthor ?? '',
              uid: entry.replyAuthorUid,
              avatar: entry.replyAuthorAvatar,
              text: entry.reply,
              mentionLinks: entry.replyMentionLinks,
              emojiImages: entry.emojiImages,
            )
          : null,
    );
  }
  final target = id != null && (isComment || original != null)
      ? DetailNotificationTarget(
          tab: isComment ? DetailTab.comments : DetailTab.reposts,
          entry: DetailEntry(
            id: id,
            author: entry.author,
            identity: entry.identity,
            uid: entry.uid,
            text: entry.systemText ? '' : entry.text,
            avatar: entry.avatar,
            time: entry.time,
            emojiImages: entry.emojiImages,
            mentionLinks: entry.mentionLinks,
            images: entry.images,
            post: original == null ? null : post,
          ),
        )
      : null;
  return PostDetailPage(
    initial: target != null && original != null ? original : post,
    api: detailApi,
    notificationTarget: target,
  );
}
