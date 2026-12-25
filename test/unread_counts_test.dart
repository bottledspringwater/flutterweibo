import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/unread_counts.dart';

void main() {
  test('direct messages include the independent request box', () async {
    for (final (dm, box, expected) in [
      (0, 2, 2),
      (1, 2, 3),
      (null, 2, 2),
      (null, null, null)
    ]) {
      final counts = await UnreadCounts.fetch(
          (_) async => {
                'ok': 1,
                'data': {'uid': '1', 'dm': dm, 'msgbox': box}
              },
          '1');
      expect(counts.direct, expected);
    }
  });

  test('inbox totals separate valid chats and only raise enabled counts', () {
    final totals = ChatApi.parseInboxUnreadTotals({
      'ok': 1,
      'data': [
        for (final (scheme, unread) in [
          ('/message/chat?uid=1', 2),
          ('https://m.weibo.cn/message/chat?uid=2', 3),
          ('/message/chat?gid=4&uid=2', 7),
          ('/message/chat?gid=0&uid=2', 9),
          ('/message/chat?uid=02', 9),
          ('/message/chat?uid=1', -1),
          ('https://example.org/message/chat?uid=2', 9),
          ('/other?gid=2', 9),
        ])
          {'scheme': scheme, 'unread': unread}
      ]
    });
    expect(totals, (direct: 5, groups: 7));
    const counts = UnreadCounts(direct: 6);
    expect(counts.supplementInboxTotals(totals, includeDirect: true),
        same(counts));
    final merged = counts.supplementInboxTotals(totals,
        includeDirect: true, includeGroups: true);
    expect((merged.direct, merged.groups), (6, 7));
    expect(ChatApi.parseInboxUnreadTotals({'ok': 1}), isNull);
  });

  test('read updates preserve unrelated counters and split mentions', () {
    const counts = UnreadCounts(
        comments: 2,
        likes: 3,
        mentions: 9,
        mentionPosts: 4,
        mentionComments: 5,
        followers: 6,
        direct: 7,
        groups: 8);
    for (final (result, expected) in [
      (counts.withCommentsRead(), [0, 3, 9, 4, 5, 7]),
      (counts.withLikesRead(), [2, 0, 9, 4, 5, 7]),
      (counts.withMentionPostsRead(), [2, 3, 5, 0, 5, 7]),
      (counts.withMentionCommentsRead(), [2, 3, 4, 4, 0, 7]),
      (counts.withDirect(null), [2, 3, 9, 4, 5, null]),
    ]) {
      expect([
        result.comments,
        result.likes,
        result.mentions,
        result.mentionPosts,
        result.mentionComments,
        result.direct
      ], expected);
      expect((result.followers, result.groups, result.completeMentions),
          (6, 8, true));
    }
  });

  test('unknown mention counterpart stays incomplete until read', () {
    const counts = UnreadCounts(mentions: 9, completeMentions: false);
    for (final result in [
      counts.withMentionPostsRead(),
      counts.withMentionCommentsRead(),
      counts.withCommentsRead(),
      counts.withLikesRead(),
      counts.withDirect(2)
    ]) {
      expect(result.completeMentions, isFalse);
    }
    expect(counts.withMentionPostsRead().mentions, 0);
    expect(counts.withMentionCommentsRead().mentions, 0);
    expect(
        counts
            .withMentionPostsRead()
            .withMentionCommentsRead()
            .completeMentions,
        isTrue);
  });

  test('clearing interaction badges preserves other categories', () {
    const before = UnreadCounts(
        comments: 2,
        likes: 1,
        mentions: 4,
        mentionPosts: 1,
        mentionComments: 3,
        followers: 3,
        direct: 5,
        groups: 6,
        completeMentions: false);
    final cleared = before.withNotificationsRead();
    expect(cleared.notificationsRead, isTrue);
    expect((cleared.mentionPosts, cleared.mentionComments), (0, 0));
    expect((cleared.followers, cleared.direct, cleared.groups), (3, 5, 6));
    expect(before.notificationsRead, isFalse);
    expect(
        const UnreadCounts(
                comments: 0, likes: 0, mentions: 0, completeMentions: false)
            .notificationsRead,
        isFalse);
    expect(
        const UnreadCounts(comments: 0, likes: 0).notificationsRead, isFalse);
  });

  test('unread counts preserve zero and reject another account', () async {
    Future<Map<String, dynamic>> read(Uri uri) async => {
          'ok': 1,
          'data': {
            'uid': '123',
            'cmt': 0,
            'mention_cmt': 2,
            'mention_status': 3,
          },
        };

    final counts = await UnreadCounts.fetch(read, '123');
    expect(counts.comments, 0);
    expect(counts.likes, isNull);
    expect(counts.mentions, 5);
    expect(counts.mentionPosts, 3);
    expect(counts.mentionComments, 2);
    expect(counts.hasUnread, isTrue);
    await expectLater(
        UnreadCounts.fetch(read, '456'), throwsA(isA<FeedException>()));
  });

  test('unread counts parse fallback dm/group keys and preserve withGroups',
      () async {
    final counts = await UnreadCounts.fetch(
        (_) async => {
              'ok': 1,
              'data': {
                'uid': '123',
                'cmt': 1,
                'dm_single': 2,
                'chat_group_notice': 4,
              },
            },
        '123');
    expect(counts.direct, 2);
    expect(counts.groups, 4);
    expect(counts.withGroups(9).groups, 9);
    expect(counts.withGroups(9).direct, 2);
  });

  test(
      'withAllMessagesRead zeroes interactions, direct messages, and groups while preserving followers',
      () {
    const before = UnreadCounts(
      comments: 2,
      likes: 1,
      mentions: 4,
      mentionPosts: 1,
      mentionComments: 3,
      followers: 5,
      direct: 7,
      groups: 3,
      completeMentions: false,
    );
    expect(before.hasChatsUnread, isTrue);
    expect(before.chatsRead, isFalse);

    final cleared = before.withAllMessagesRead();
    expect(cleared.notificationsRead, isTrue);
    expect(cleared.chatsRead, isTrue);
    expect(cleared.hasChatsUnread, isFalse);
    expect(cleared.direct, 0);
    expect(cleared.groups, 0);
    expect(cleared.followers, 5);

    const nullChats = UnreadCounts(comments: 0, likes: 0, mentions: 0);
    expect(nullChats.chatsRead, isTrue);
    expect(nullChats.hasChatsUnread, isFalse);
  });
}
