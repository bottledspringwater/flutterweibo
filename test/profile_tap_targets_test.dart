import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/grouped_repost_card.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/message_list_row.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:material_ui/material_ui.dart';

const _original =
    WeiboPost(id: '100', author: '原帖作者', authorUid: '101', text: '原帖正文');
const _repost = WeiboPost(
    id: '200',
    author: '转发人甲',
    authorUid: '201',
    text: '甲转发正文',
    retweet: _original);
const _secondRepost = WeiboPost(
    id: '300',
    author: '转发人乙',
    authorUid: '301',
    text: '乙转发正文',
    retweet: _original);

Future<void> _pump(WidgetTester tester, Widget page) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      ...GlobalMaterialLocalizations.delegates,
      AppLocalizations.delegate,
    ],
    home: page,
  ));
  await tester.pumpAndSettle();
}

Future<Map<String, dynamic>> _unavailable(Uri uri) async => {'ok': 0};

Future<void> _expectProfile(
    WidgetTester tester, Finder target, String uid, String name) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
  final profile = tester.widget<ProfilePage>(find.byType(ProfilePage));
  expect(profile.uid, uid);
  expect(profile.initialName, name);
  Navigator.of(tester.element(find.byType(ProfilePage))).pop();
  await tester.pumpAndSettle();
}

Map<String, dynamic> _row(String id, String uid, String name, String text) => {
      'idstr': id,
      'text': text,
      'user': {'idstr': uid, 'screen_name': name},
    };

Map<String, dynamic> _list(Map<String, dynamic> row) => {
      'ok': 1,
      'data': {
        'data': [row],
        'max': 1,
        'maxPage': 1
      },
    };

void main() {
  test('notification reply author metadata is cached and follows the reply ID',
      () {
    const entry = MessageEntry(
      id: '601:602',
      author: '通知发送者',
      text: '通知正文',
      replyId: '501',
      replyAuthor: '通知主评论作者',
      replyAuthorUid: '502',
      replyAuthorAvatar: 'https://example.com/avatar.jpg',
    );
    final restored = MessageEntry.fromCache(entry.toCache());
    expect(restored.replyAuthorUid, '502');
    expect(restored.replyAuthorAvatar, entry.replyAuthorAvatar);

    MessageEntry partialReply(String replyId) => MessageEntry(
          id: entry.id,
          author: entry.author,
          text: entry.text,
          replyId: replyId,
        );

    expect(partialReply('501').supplementFrom(restored).replyAuthorUid, '502');
    expect(partialReply('503').supplementFrom(restored).replyAuthorUid, isNull);
  });

  testWidgets('quoted author opens their profile and the quote opens the post',
      (tester) async {
    final opened = <WeiboPost>[];
    await _pump(
        tester,
        Scaffold(
            body: PostCard(
                post: _repost,
                getJson: _unavailable,
                onOpenRetweet: opened.add)));

    await _expectProfile(tester, find.text('@原帖作者'), '101', '原帖作者');
    expect(opened, isEmpty);
    await tester.tap(find.text('原帖正文'));
    expect(opened, [_original]);
  });

  testWidgets('quoted author falls through when profile data is unavailable',
      (tester) async {
    final opened = <WeiboPost>[];
    await _pump(tester,
        Scaffold(body: PostCard(post: _repost, onOpenRetweet: opened.add)));

    await tester.tap(find.text('@原帖作者'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsNothing);
    expect(opened, [_original]);
  });

  testWidgets('grouped reposters and the original author open their profiles',
      (tester) async {
    final opened = <WeiboPost>[];
    await _pump(
        tester,
        Scaffold(
          body: ListView(children: [
            GroupedRepostCard(
              posts: const [_repost, _secondRepost],
              buildPost: (post) => PostCard(post: post, getJson: _unavailable),
              readingKey: ValueKey.new,
              getJson: _unavailable,
              onOpen: opened.add,
            ),
          ]),
        ));

    final avatars = find.byType(CachedAvatar);
    for (final (index, post) in [(0, _repost), (1, _secondRepost)]) {
      await _expectProfile(
          tester, avatars.at(index), post.authorUid!, post.author);
      await _expectProfile(
          tester, find.text(post.author), post.authorUid!, post.author);
    }
    await _expectProfile(tester, find.text('原帖作者'), '101', '原帖作者');
    expect(opened, isEmpty);
    await tester.tap(find.text('甲转发正文'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('原帖正文'));
    expect(opened, [_repost, _original]);
  });

  for (final (tab, path, tabLabel) in [
    (DetailTab.comments, '/comments/hotflow', '评论'),
    (DetailTab.reposts, '/api/statuses/repostTimeline', '转发'),
    (DetailTab.likes, '/api/attitudes/show', '赞'),
  ]) {
    testWidgets('detail ${tab.name} avatar and username open the actor profile',
        (tester) async {
      final api = PostDetailApi(getJson: (uri) async {
        if (uri.path == '/statuses/show') {
          return {'ok': 1, 'data': _row('100', '101', '原帖作者', '原帖正文')};
        }
        if (uri.path == path) {
          return _list(_row('710', '711', '互动作者', '互动正文'));
        }
        if (uri.path == '/comments/hotflow') {
          return {
            'ok': 1,
            'data': {'data': []},
          };
        }
        return _unavailable(uri);
      });
      await _pump(tester, PostDetailPage(initial: _original, api: api));
      if (tab != DetailTab.comments) {
        await tester.tap(find.text('$tabLabel 0'));
        await tester.pumpAndSettle();
      }

      await _expectProfile(tester, find.byType(CachedAvatar), '711', '互动作者');
      await _expectProfile(tester, find.text('互动作者'), '711', '互动作者');
      if (tab == DetailTab.reposts) {
        await tester.tap(find.text('互动正文'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        await tester.tap(find.descendant(
            of: find.byType(BottomSheet), matching: find.text('查看微博详情')));
        await tester.pumpAndSettle();
        expect(
            tester
                .widget<PostDetailPage>(find.byType(PostDetailPage))
                .initial
                .id,
            '710');
      }
    });
  }

  testWidgets('thread parent and child avatars and usernames open profiles',
      (tester) async {
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/comments/hotFlowChild') {
        return {
          'ok': 1,
          'data': [_row('811', '812', '楼中楼作者', '楼中楼正文')],
        };
      }
      return _unavailable(uri);
    });
    await _pump(
        tester,
        PostDetailPage(
            initial: const WeiboPost(id: '100', author: '原帖作者', text: '原帖正文'),
            api: api,
            focusParentCommentId: '801',
            focusCommentId: '811',
            focusParent: const DetailEntry(
                id: '801', uid: '802', author: '主评论作者', text: '主评论正文')));

    for (final (uid, name) in [
      ('802', '主评论作者'),
      ('812', '楼中楼作者')
    ]) {
      await _expectProfile(tester, _avatarFor(name), uid, name);
      await _expectProfile(tester, find.text(name), uid, name);
    }
  });

  for (final kind in MessageKind.values) {
    testWidgets('${kind.name} notification opens actor profile and target',
        (tester) async {
      final parent = _row('501', '502', '通知主评论作者', '通知主评论正文');
      final notification = {
        ..._row('601', '602', '通知发送者', '通知正文'),
        'status': _row('100', '101', '原帖作者', '原帖正文'),
        if (kind == MessageKind.comments) 'reply_comment': parent,
      };
      final api = MessagesApi(
          getDesktopJson: _unavailable,
          getJson: (uri) async => switch (uri.path) {
                '/comments/hotFlowChild' => {
                    'ok': 1,
                    'data': [notification],
                  },
                '/statuses/show' => {
                    'ok': 1,
                    'data':
                        _row(uri.queryParameters['id']!, '101', '原帖作者', '正文'),
                  },
                '/comments/hotflow' => {
                    'ok': 1,
                    'data': {'data': []},
                  },
                _ => uri.queryParameters.containsKey('page')
                    ? _list(notification)
                    : await _unavailable(uri),
              });
      await _pump(
          tester,
          MessagesPage(
              kind: kind,
              api: api,
              onLogin: () async {},
              sessionGeneration: () => 0));

      final avatar = find.descendant(
          of: find.byType(MessageListRow), matching: find.byType(CachedAvatar));
      await _expectProfile(tester, avatar, '602', '通知发送者');
      await _expectProfile(tester, find.text('通知发送者'), '602', '通知发送者');
      await tester.tap(find.text('通知正文'));
      await tester.pumpAndSettle();
      if (kind == MessageKind.comments) {
        expect(find.byType(PostDetailPage), findsOneWidget);
        expect(find.text('正文'), findsWidgets);
        await _expectProfile(tester, _avatarFor('通知主评论作者'), '502', '通知主评论作者');
        await _expectProfile(tester, find.text('通知主评论作者'), '502', '通知主评论作者');
      } else {
        expect(find.byType(PostDetailPage), findsOneWidget);
      }
    });
  }
}

Finder _avatarFor(String name) => find
    .descendant(
        of: find
            .ancestor(of: find.text(name), matching: find.byType(InkWell))
            .first,
        matching: find.byType(CachedAvatar))
    .first;
