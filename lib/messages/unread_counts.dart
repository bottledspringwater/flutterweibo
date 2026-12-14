import 'notifications/notification_types.dart';
import '../l10n/copy.dart';
import '../feed/feed_data.dart';

class UnreadCounts {
  const UnreadCounts(
      {this.comments,
      this.likes,
      this.mentions,
      this.mentionPosts,
      this.mentionComments,
      this.followers,
      this.direct,
      this.groups,
      this.completeMentions = true});

  final int? comments,
      likes,
      mentions,
      mentionPosts,
      mentionComments,
      followers,
      direct,
      groups;
  final bool completeMentions;
  Map<NotificationKind, int?> get notificationCounters => {
        NotificationKind.comments: comments,
        NotificationKind.likes: likes,
        NotificationKind.mentions: completeMentions ? mentions : null,
        NotificationKind.followers: followers,
        NotificationKind.direct: direct,
        NotificationKind.groups: groups
      };

  UnreadCounts withFollowers(int? visibleFollowers) => UnreadCounts(
        comments: comments,
        likes: likes,
        mentions: mentions,
        mentionPosts: mentionPosts,
        mentionComments: mentionComments,
        followers: visibleFollowers,
        direct: direct,
        groups: groups,
        completeMentions: completeMentions,
      );

  UnreadCounts withGroups(int? value) => UnreadCounts(
        comments: comments,
        likes: likes,
        mentions: mentions,
        mentionPosts: mentionPosts,
        mentionComments: mentionComments,
        followers: followers,
        direct: direct,
        groups: value,
        completeMentions: completeMentions,
      );

  UnreadCounts withNotificationsRead() => UnreadCounts(
        comments: 0,
        likes: 0,
        mentions: 0,
        mentionPosts: 0,
        mentionComments: 0,
        followers: followers,
        direct: direct,
        groups: groups,
      );

  UnreadCounts withAllMessagesRead() => UnreadCounts(
        comments: 0,
        likes: 0,
        mentions: 0,
        mentionPosts: 0,
        mentionComments: 0,
        followers: followers,
        direct: 0,
        groups: 0,
      );

  bool get notificationsRead =>
      completeMentions && comments == 0 && likes == 0 && mentions == 0;

  bool get hasChatsUnread => (direct ?? 0) > 0 || (groups ?? 0) > 0;

  bool get chatsRead => (direct ?? 0) == 0 && (groups ?? 0) == 0;

  bool get hasInteractions =>
      [comments, likes, mentions].any((count) => (count ?? 0) > 0);

  bool get hasUnread =>
      [comments, likes, mentions, followers].any((count) => (count ?? 0) > 0);

  static Future<UnreadCounts> fetch(
      Future<Map<String, dynamic>> Function(Uri) getJson, String uid) async {
    final json = await getJson(Uri.https('m.weibo.cn', '/api/remind/unread', {
      't': '${DateTime.now().millisecondsSinceEpoch}',
    }));
    requireSuccess(json);
    final data = asMap(json['data']);
    if ('${data['uid'] ?? ''}' != uid) {
      throw const FeedException(
          Copy.unableToVerifyWhichAccountTheseNotifications);
    }
    int? count(String key) {
      final value = integer(data[key]);
      return value != null && value >= 0 ? value : null;
    }

    final posts = count('mention_status');
    final replies = count('mention_cmt');
    final mentions =
        posts == null && replies == null ? null : (posts ?? 0) + (replies ?? 0);
    return UnreadCounts(
        comments: count('cmt'),
        likes: count('attitude'),
        mentions: mentions,
        mentionPosts: posts,
        mentionComments: replies,
        followers: count('follower'),
        direct: count('dm') ?? count('dm_single') ?? count('msgbox'),
        groups: count('group') ??
            count('dm_group') ??
            count('chat_group_total') ??
            count('chat_group_client') ??
            count('chat_group_notice'),
        completeMentions: posts != null && replies != null);
  }
}
