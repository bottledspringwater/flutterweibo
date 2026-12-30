import 'dart:math' as math;

import 'package:clock/clock.dart';

import 'chat_api.dart' show ChatUnreadSummary;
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
      this.chatPreviews = const [],
      this.inboxFetched = false,
      this.rawDirect,
      this.rawGroups,
      this.mutedSignature,
      this.completeMentions = true});

  final int? comments,
      likes,
      mentions,
      mentionPosts,
      mentionComments,
      followers,
      direct,
      groups;
  final List<ChatUnreadSummary> chatPreviews;
  final bool inboxFetched;
  final int? rawDirect, rawGroups;
  final String? mutedSignature;

  UnreadCounts withChatPreviews(List<ChatUnreadSummary> previews,
          {bool inboxFetched = true,
          (int?,)? rawDirect,
          (int?,)? rawGroups,
          (String?,)? mutedSignature}) =>
      _copy(
          chatPreviews: previews,
          inboxFetched: inboxFetched,
          rawDirect: rawDirect,
          rawGroups: rawGroups,
          mutedSignature: mutedSignature);

  UnreadCounts withInboxMetadata(
          {bool? inboxFetched,
          (int?,)? rawDirect,
          (int?,)? rawGroups,
          (String?,)? mutedSignature}) =>
      _copy(
          inboxFetched: inboxFetched,
          rawDirect: rawDirect,
          rawGroups: rawGroups,
          mutedSignature: mutedSignature);

  final bool completeMentions;
  Map<NotificationKind, int?> get notificationCounters => {
        NotificationKind.comments: comments,
        NotificationKind.likes: likes,
        NotificationKind.mentions: completeMentions ? mentions : null,
        NotificationKind.followers: followers,
        NotificationKind.direct: direct,
        NotificationKind.groups: groups
      };

  // A reused inbox result can have two missing raw counts and no new fetch.
  bool get _supplemented =>
      inboxFetched ||
      mutedSignature != null ||
      rawDirect != null ||
      rawGroups != null;

  // Reusing a foreground result must not subtract muted conversations twice.
  UnreadCounts beforeInboxSupplement() => !_supplemented
      ? this
      : _copy(
          direct: (rawDirect,),
          groups: (rawGroups,),
          chatPreviews: const [],
          inboxFetched: false,
          rawDirect: (null,),
          rawGroups: (null,),
          mutedSignature: (null,));

  NotificationInboxBaseline? nextInboxBaseline(
      NotificationInboxBaseline? previous) {
    if (!_supplemented) return previous;
    return NotificationInboxBaseline(
      directCounter: direct,
      groupsCounter: groups,
      lastRawDirect: rawDirect,
      lastRawGroups: rawGroups,
      mutedSignature:
          mutedSignature ?? (inboxFetched ? '' : previous?.mutedSignature),
      lastInboxReadAtMs: inboxFetched
          ? (previous?.clock?.call() ?? clock.now()).millisecondsSinceEpoch
          : previous?.lastInboxReadAtMs ?? 0,
      clock: previous?.clock,
    );
  }

  UnreadCounts filterForInApp(NotificationPreferences? prefs) {
    if (prefs == null) return this;
    final on = prefs.showsInAppBadge;
    final mentionsOn = on(NotificationKind.mentions);
    return _copy(
      comments: on(NotificationKind.comments) ? comments : 0,
      likes: on(NotificationKind.likes) ? likes : 0,
      mentions: mentionsOn ? mentions : 0,
      mentionPosts: mentionsOn ? mentionPosts : 0,
      mentionComments: mentionsOn ? mentionComments : 0,
      completeMentions: !mentionsOn || completeMentions,
      followers: (on(NotificationKind.followers) ? followers : 0,),
      direct: (on(NotificationKind.direct) ? direct : 0,),
      groups: (on(NotificationKind.groups) ? groups : 0,),
    );
  }

  UnreadCounts withFollowers(int? value) => _copy(followers: (value,));
  UnreadCounts withGroups(int? value) => _copy(groups: (value,));
  UnreadCounts withDirect(int? value) => _copy(direct: (value,));

  UnreadCounts supplementInboxTotals(({int direct, int groups})? totals,
      {bool includeGroups = false, bool includeDirect = false}) {
    if (totals == null) return this;
    var result = this;
    if (includeGroups && (groups == null || totals.groups > groups!)) {
      result = result.withGroups(math.max(groups ?? 0, totals.groups));
    }
    if (includeDirect && totals.direct > (direct ?? 0)) {
      result = result.withDirect(math.max(direct ?? 0, totals.direct));
    }
    return result;
  }

  UnreadCounts withCommentsRead() => _copy(comments: 0);
  UnreadCounts withLikesRead() => _copy(likes: 0);
  UnreadCounts withMentionPostsRead() => _copy(
      mentionPosts: 0,
      mentions: mentionComments ?? 0,
      completeMentions: mentionComments != null);
  UnreadCounts withMentionCommentsRead() => _copy(
      mentionComments: 0,
      mentions: mentionPosts ?? 0,
      completeMentions: mentionPosts != null);

  // A wrapped null explicitly resets a count to unknown.
  UnreadCounts _copy(
          {int? comments,
          int? likes,
          int? mentions,
          int? mentionPosts,
          int? mentionComments,
          bool? completeMentions,
          List<ChatUnreadSummary>? chatPreviews,
          bool? inboxFetched,
          (int?,)? rawDirect,
          (int?,)? rawGroups,
          (String?,)? mutedSignature,
          (int?,)? followers,
          (int?,)? direct,
          (int?,)? groups}) =>
      UnreadCounts(
        chatPreviews: chatPreviews ?? this.chatPreviews,
        inboxFetched: inboxFetched ?? this.inboxFetched,
        rawDirect: rawDirect == null ? this.rawDirect : rawDirect.$1,
        rawGroups: rawGroups == null ? this.rawGroups : rawGroups.$1,
        mutedSignature:
            mutedSignature == null ? this.mutedSignature : mutedSignature.$1,
        comments: comments ?? this.comments,
        likes: likes ?? this.likes,
        mentions: mentions ?? this.mentions,
        mentionPosts: mentionPosts ?? this.mentionPosts,
        mentionComments: mentionComments ?? this.mentionComments,
        followers: followers == null ? this.followers : followers.$1,
        direct: direct == null ? this.direct : direct.$1,
        groups: groups == null ? this.groups : groups.$1,
        completeMentions: completeMentions ?? this.completeMentions,
      );

  static UnreadCounts mergeReminderMask(UnreadCounts? a, UnreadCounts b) {
    if (a == null) return b;
    int bit(int? x, int? y) => (x ?? 0) != 0 || (y ?? 0) != 0 ? 1 : 0;
    return UnreadCounts(
        comments: bit(a.comments, b.comments),
        likes: bit(a.likes, b.likes),
        mentions: bit(a.mentions, b.mentions),
        mentionPosts: bit(a.mentionPosts, b.mentionPosts),
        mentionComments: bit(a.mentionComments, b.mentionComments));
  }

  UnreadCounts withNotificationsRead() => _copy(
      comments: 0,
      likes: 0,
      mentions: 0,
      mentionPosts: 0,
      mentionComments: 0,
      completeMentions: true);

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

    final primaryDirect = count('dm') ?? count('dm_single');
    final msgbox = count('msgbox');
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
        direct: primaryDirect == null ? msgbox : primaryDirect + (msgbox ?? 0),
        groups: count('group') ??
            count('dm_group') ??
            count('chat_group_total') ??
            count('chat_group_client') ??
            count('chat_group_notice'),
        completeMentions: posts != null && replies != null);
  }
}
