import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/text/mention_links.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/messages/messages_api.dart';

void main() {
  test('trusted UID anchors survive raw text and disk snapshots', () {
    final post = WeiboPost.fromJson({
      'id': 1,
      'text_raw': 'Hello @Alice',
      'text': 'Hello <a href="https://weibo.com/u/123">@Alice</a>'
    });
    final restored = postFromSnapshot(postToSnapshot(post));
    expect(
        segmentMentions(restored.text, links: restored.mentionLinks)
            .last
            .target
            ?.uid,
        '123');
  });
  test('names, repost chains and emails are distinguished', () {
    expect(
        segmentMentions('hi //@张三: 回复@Alice: x a@b.com @@no @ok')
            .where((s) => s.target != null)
            .map((s) => s.target!.name),
        ['张三', 'Alice', 'ok']);
    expect(parseMentionLinks('<a href="https://evil.test/u/1">@Alice</a>'),
        isEmpty);
    expect(
        segmentMentions('@Alice@Alice',
                links: parseMentionLinks(
                    '<a href="/u/1">@Alice</a><a href="/u/2">@Alice</a>'))
            .map((s) => s.target?.uid),
        ['1', '2']);
  });
  testWidgets('mention tap takes precedence over surrounding row tap',
      (tester) async {
    var rows = 0;
    MentionTarget? target;
    await tester.pumpWidget(MaterialApp(
        home: MentionLinkScope(
            onOpen: (t) => target = t,
            child: Scaffold(
                body: GestureDetector(
                    onTap: () => rows++,
                    child: const EmojiText('@Alice',
                        mentions: {'0:6': '@Alice\n123'}))))));
    await tester.tap(find.text('@Alice', findRichText: true));
    await tester.pump();
    expect(target?.uid, '123');
    expect(rows, 0);
  });
  test('mention URL validation and cached notifications preserve safe targets',
      () {
    for (final href in [
      'javascript:alert(1)',
      'https://weibo.com/u/%FF',
      'sinaweibo://userinfo?uid=%FF',
      'https://weibo.com.evil.test/u/9',
      'https://weibo.com:444/u/9',
      'https://user@weibo.com/u/9'
    ]) {
      expect(parseMentionLinks('<a href="$href">@Alice</a>'), isEmpty);
    }
    expect(parseMentionLinks('<a href="sinaweibo://userinfo?uid=9">@Alice</a>'),
        {'0:6': '@Alice\n9'});
    final row = MessageEntry(
        id: '1',
        author: 'Bob',
        text: '@Alice',
        mentionLinks: const {'0:6': '@Alice\n9'});
    expect(MessageEntry.fromCache(row.toCache()).mentionLinks,
        {'0:6': '@Alice\n9'});
    expect(segmentMentions('@Alice_extra').single.target?.uid, isNull);
  });
  testWidgets(
      'nickname fallback searches users and does not choose a result automatically',
      (tester) async {
    final requests = <Uri>[];
    final api = SearchApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {
          'cards': [
            {
              'user': {'id': 9, 'screen_name': 'Alice'}
            }
          ]
        }
      };
    });
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
        home: SearchPage(
            api: api,
            detailApi: PostDetailApi(getJson: api.getJson),
            initialQuery: 'Alice',
            initialKind: SearchKind.users,
            onOpenUser: (_) async {
              opened++;
            })));
    await tester.pumpAndSettle();
    expect(
        requests.first.queryParameters['containerid'], '100103type=3&q=Alice');
    expect(opened, 0);
    await tester.tap(find.widgetWithText(UserName, 'Alice'));
    await tester.pumpAndSettle();
    expect(opened, 1);
  });
  test(
      'anchor boundaries take precedence over adjacent prose and duplicate names',
      () {
    const text = '请看@Alice的微博，以及hello@Bob今天';
    final links = parseMentionLinks(
        '请看<a href="/u/123">@Alice</a>的微博，以及hello<a href="/u/456">@Bob</a>今天',
        text: text);
    expect(
        segmentMentions(text, links: links)
            .where((s) => s.target != null)
            .map((s) => s.target!.uid),
        ['123', '456']);
    expect(
        parseMentionLinks('<a href="/u/1">@Alice</a>', text: 'Changed @Alice'),
        isEmpty);
  });
  test('notification and reply retain different UID targets through cache',
      () async {
    final api = MessagesApi(
        getDesktopJson: (_) async => throw StateError('unused'),
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'maxPage': 1,
                'data': [
                  {
                    'id': 1,
                    'user': {'id': 7, 'screen_name': 'Bob'},
                    'text': '<a href="/u/1">@Alice</a>',
                    'reply_comment': {
                      'id': 2,
                      'text': '<a href="/u/2">@Alice</a>'
                    }
                  }
                ]
              }
            });
    final page = await api.fetch(MessageKind.comments, 1);
    final entry = MessageEntry.fromCache(page.items.single.toCache());
    expect(
        segmentMentions(entry.text, links: entry.mentionLinks)
            .single
            .target
            ?.uid,
        '1');
    expect(
        segmentMentions('回复：${entry.reply}',
                links: entry.replyMentionLinks, offset: 3)
            .last
            .target
            ?.uid,
        '2');
  });
}
