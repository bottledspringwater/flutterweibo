import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/unread_counts.dart';

void main() {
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
}
