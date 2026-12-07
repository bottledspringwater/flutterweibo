import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

Map<String, dynamic> row(String id, {bool comment = false}) => {
      'idstr': id,
      'text': '提及正文$id',
      'user': {'idstr': '2', 'screen_name': '读者'},
      if (comment)
        'status': {
          'idstr': 'original',
          'text': '评论的原帖',
          'user': {'idstr': '3', 'screen_name': '作者'}
        }
    };

void main() {
  test('post mentions retain originals without a retweeted_status', () async {
    final api = MessagesApi(
        getJson: (_) async => {
              'ok': 1,
              'data': [row('1')]
            },
        getDesktopJson: (_) async => throw StateError('unused'));
    final page = await api.fetch(MessageKind.reposts, 1);
    expect(page.items.single.text, '提及正文1');
    expect(page.items.single.post!.id, '1');
  });

  test('comment mentions use comments/mentions and open the related post',
      () async {
    final paths = <String>[];
    final api = MessagesApi(getJson: (uri) async {
      expect(uri.path, '/message/mentionsCmt');
      return {'ok': 1, 'data': false};
    }, getDesktopJson: (uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '123'};
      paths.add(uri.path);
      return {
        'ok': 1,
        'data': {
          'comments': [row('4', comment: true)],
          'next_cursor': 0
        }
      };
    });
    final page = await api.fetch(MessageKind.reposts, 1,
        mentionCategory: MentionCategory.comments);
    expect(paths, ['/ajax/comments/mentions']);
    expect(page.items.single.id, '4:2');
    expect(page.items.single.post!.id, 'original');
  });

  test('mobile comment mentions paginate independently of post mentions',
      () async {
    final paths = <String>[];
    final api = MessagesApi(
        getJson: (uri) async {
          paths.add(uri.path);
          final page = uri.queryParameters['page']!;
          return {
            'ok': 1,
            'data': {
              'data': [row(page, comment: true)],
              'maxPage': 2
            }
          };
        },
        getDesktopJson: (_) async => throw StateError('unused'));
    final first = await api.fetch(MessageKind.reposts, 1,
        mentionCategory: MentionCategory.comments);
    await api.fetch(MessageKind.reposts, 2,
        mentionCategory: MentionCategory.comments, cursor: first.nextCursor);
    await api.fetch(MessageKind.reposts, 1);
    expect(paths, [
      '/message/mentionsCmt',
      '/message/mentionsCmt',
      '/message/mentionsAt'
    ]);
  });

  test('comment mention paths cannot receive the other site cookies', () {
    expect(
        isWeiboApiUri(Uri.https('m.weibo.cn', '/message/mentionsCmt')), isTrue);
    expect(
        isWeiboApiUri(Uri.https('weibo.com', '/ajax/comments/mentions'),
            site: WeiboSite.desktop),
        isTrue);
    expect(isWeiboApiUri(Uri.https('weibo.com', '/ajax/comments/mentions')),
        isFalse);
    expect(isWeiboApiUri(Uri.https('m.weibo.cn', '/ajax/comments/mentions')),
        isFalse);
  });

  test('verified mention filters stay attached to every cursor page', () async {
    for (final (category, path, filter) in [
      (
        MentionCategory.followingPosts,
        '/ajax/statuses/mentions',
        {'filter_by_author': '1'}
      ),
      (
        MentionCategory.originalPosts,
        '/ajax/statuses/mentions',
        {'filter_by_type': '1'}
      ),
      (
        MentionCategory.followingComments,
        '/ajax/comments/mentions',
        {'filter_by_author': '1'}
      ),
    ]) {
      final requests = <Uri>[];
      final api = MessagesApi(
          getJson: (_) async => throw StateError('unverified mobile filter'),
          getDesktopJson: (uri) async {
            if (uri.path == '/ajax/statuses/config')
              return {'ok': 1, 'data': '123'};
            requests.add(uri);
            final key = category.isComment ? 'comments' : 'statuses';
            return {
              'ok': 1,
              'data': {
                key: [row('1', comment: category.isComment)],
                'next_cursor': '9007199254740993'
              }
            };
          });
      final first =
          await api.fetch(MessageKind.reposts, 1, mentionCategory: category);
      await api.fetch(MessageKind.reposts, 2,
          mentionCategory: category, cursor: first.nextCursor);
      expect(requests.map((u) => u.path), [path, path]);
      expect(requests.first.queryParameters, filter);
      expect(requests.last.queryParameters,
          {...filter, 'max_id': '9007199254740993'});
    }
  });

  testWidgets(
      'embedded @ mentions show five filters and preserve separate lists',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final calls = <String>[];
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '123'};
          final category =
              '${uri.path}:${uri.queryParameters['filter_by_author'] ?? '-'}:${uri.queryParameters['filter_by_type'] ?? '-'}';
          calls.add(category);
          final key =
              uri.path == '/ajax/comments/mentions' ? 'comments' : 'statuses';
          return {
            'ok': 1,
            'data': {
              key: [row(category, comment: key == 'comments')],
              'next_cursor': 0
            }
          };
        });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: MessagesPage(
            kind: MessageKind.reposts,
            mentionsOnly: true,
            embedded: true,
            api: api,
            onLogin: () async {},
            sessionGeneration: () => 0,
          ),
        )));
    await tester.pumpAndSettle();
    final labels = ['@我的微博', '关注人的微博', '原创微博', '@我的评论', '关注人的评论'];
    expect(calls.length, 1);
    var current = labels.first;
    for (final label in [...labels.skip(1), labels.first]) {
      await tester.tap(find.byTooltip(current));
      await tester.pumpAndSettle();
      for (final option in labels) expect(find.text(option), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.byTooltip(label), findsOneWidget);
      if (label != labels.first) {
        expect(find.text('提及正文${calls.last}'), findsOneWidget);
      }
      current = label;
    }
    expect(calls.toSet().length, 5);
    expect(calls.length, 5);
    expect(find.text('提及正文/ajax/statuses/mentions:-:-'), findsOneWidget);
  });
}
