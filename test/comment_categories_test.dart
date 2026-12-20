import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

Map<String, dynamic> comments(String text, {String? cursor}) => {
      'ok': 1,
      'data': {
        'comments': [
          {
            'idstr': text,
            'text': text,
            'user': {'idstr': '2', 'screen_name': '读者'},
            'status': {'idstr': '3', 'text': '原帖'}
          }
        ],
        'next_cursor': cursor ?? 0
      }
    };

Future<void> _selectFilter(WidgetTester tester, String from, String to) async {
  await tester.tap(find.byTooltip(from));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(find.text(to));
  await tester.pump();
}

void main() {
  test('following filter survives desktop pagination without guessing mobile',
      () async {
    final requests = <Uri>[];
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unverified mobile filter'),
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') {
            return {'ok': 1, 'data': '123'};
          }
          requests.add(uri);
          return comments('关注评论', cursor: '9007199254740993');
        });
    final first = await api.fetch(MessageKind.comments, 1,
        commentCategory: CommentCategory.following);
    await api.fetch(MessageKind.comments, 2,
        cursor: first.nextCursor, commentCategory: CommentCategory.following);
    expect(requests.map((u) => u.path),
        ['/ajax/message/cmt', '/ajax/message/cmt']);
    expect(requests.first.queryParameters, {'filter_by_author': '1'});
    expect(requests.last.queryParameters,
        {'filter_by_author': '1', 'max_id': '9007199254740993'});
  });

  test('sent comments use myCmt and prefer the exact string cursor', () async {
    final requests = <Uri>[];
    final api = MessagesApi(
        getJson: (_) async => {'ok': 1, 'data': false},
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') {
            return {'ok': 1, 'data': '123'};
          }
          requests.add(uri);
          final json = comments('发出的正文', cursor: 'rounded');
          (json['data'] as Map)['next_cursor_str'] = '9007199254740993';
          return json;
        });
    final first = await api.fetch(MessageKind.comments, 1,
        commentCategory: CommentCategory.sent);
    expect(first.items.single.text, '发出的正文');
    expect(first.nextCursor, contains('\"desktop\":\"9007199254740993\"'));
    await api.fetch(MessageKind.comments, 2,
        cursor: first.nextCursor, commentCategory: CommentCategory.sent);
    expect(requests.every((u) => u.path == '/ajax/message/myCmt'), isTrue);
    expect(requests.last.queryParameters['max_id'], '9007199254740993');
  });

  test('comment categories independently read both supported sources',
      () async {
    var mobileReceived = 0, mobileSent = 0, desktopReceived = 0;
    final api = MessagesApi(getJson: (uri) async {
      if (uri.path == '/message/cmt') {
        mobileReceived++;
        final json = comments('收到');
        return {
          'ok': 1,
          'data': {'data': (json['data'] as Map)['comments'], 'maxPage': 1}
        };
      }
      expect(uri.path, '/message/myCmt');
      mobileSent++;
      return {'ok': 1, 'data': false};
    }, getDesktopJson: (uri) async {
      if (uri.path == '/ajax/statuses/config') {
        return {'ok': 1, 'data': '123'};
      }
      if (uri.path == '/ajax/message/cmt') {
        desktopReceived++;
        throw StateError('mobile works for received');
      }
      return comments('发出');
    });
    expect((await api.fetch(MessageKind.comments, 1)).source, 'mobile');
    expect(
        (await api.fetch(MessageKind.comments, 1,
                commentCategory: CommentCategory.sent))
            .source,
        'desktop');
    final receivedCalls = desktopReceived;
    await api.fetch(MessageKind.comments, 1);
    expect(mobileReceived, 2);
    expect(mobileSent, 0, reason: 'desktop answered; mobile is not read');
    expect(desktopReceived, receivedCalls + 1);
  });

  test('sent paths are allowed only on their own credential destinations', () {
    expect(isWeiboApiUri(Uri.https('m.weibo.cn', '/message/myCmt')), isTrue);
    expect(
        isWeiboApiUri(Uri.https('weibo.com', '/ajax/message/myCmt'),
            site: WeiboSite.desktop),
        isTrue);
    expect(
        isWeiboApiUri(Uri.https('weibo.com', '/ajax/message/myCmt')), isFalse);
    expect(
        isWeiboApiUri(Uri.https('m.weibo.cn', '/ajax/message/myCmt')), isFalse);
  });

  test(
      'an empty desktop last page ends paging without consulting the other site',
      () async {
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unavailable'),
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') {
            return {'ok': 1, 'data': '123'};
          }
          if (uri.queryParameters['max_id'] != null) {
            return {
              'ok': 1,
              'data': {'comments': [], 'next_cursor': 0}
            };
          }
          return comments('发出', cursor: 'next');
        });
    final first = await api.fetch(MessageKind.comments, 1,
        commentCategory: CommentCategory.sent);
    final last = await api.fetch(MessageKind.comments, 2,
        cursor: first.nextCursor, commentCategory: CommentCategory.sent);
    expect(last.items, isEmpty);
    expect(last.nextCursor, isNull);
    expect(last.source, 'desktop');
  });

  testWidgets('comment tabs load lazily and preserve their own cursor and rows',
      (tester) async {
    final calls = <String>[];
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') {
            return {'ok': 1, 'data': '123'};
          }
          final category = uri.path.endsWith('/myCmt')
              ? '发出'
              : uri.queryParameters['filter_by_author'] == '1'
                  ? '关注'
                  : '收到';
          final page = uri.queryParameters['max_id'] == null ? '1' : '2';
          calls.add('$category$page');
          return comments('$category正文$page',
              cursor: page == '1' ? '$category-next' : null);
        });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MessagesPage(
            kind: MessageKind.comments,
            api: api,
            onLogin: () async {},
            sessionGeneration: () => 0)));
    await tester.pumpAndSettle();
    expect(calls, ['收到1', '收到2']);
    await _selectFilter(tester, '收到的评论', '关注人的评论');
    await tester.pumpAndSettle();
    expect(find.text('关注正文1'), findsOneWidget);
    expect(find.text('收到正文1'), findsNothing);
    await _selectFilter(tester, '关注人的评论', '发出的评论');
    await tester.pumpAndSettle();
    expect(find.text('发出正文1'), findsOneWidget);
    await _selectFilter(tester, '发出的评论', '收到的评论');
    await tester.pumpAndSettle();
    expect(find.text('收到正文2'), findsOneWidget);
    expect(calls, ['收到1', '收到2', '关注1', '关注2', '发出1', '发出2']);
  });

  testWidgets('late received response cannot populate the selected sent tab',
      (tester) async {
    final pending = Completer<Map<String, dynamic>>();
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') {
            return {'ok': 1, 'data': '123'};
          }
          return uri.path.endsWith('/myCmt')
              ? comments('发出正文')
              : pending.future;
        });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MessagesPage(
            kind: MessageKind.comments,
            api: api,
            onLogin: () async {},
            sessionGeneration: () => 0)));
    await tester.pump();
    await _selectFilter(tester, '收到的评论', '发出的评论');
    await tester.pumpAndSettle();
    pending.complete(comments('收到正文'));
    await tester.pumpAndSettle();
    expect(find.text('发出正文'), findsOneWidget);
    expect(find.text('收到正文'), findsNothing);
    await _selectFilter(tester, '发出的评论', '收到的评论');
    await tester.pumpAndSettle();
    expect(find.text('收到正文'), findsOneWidget);
  });

  testWidgets('session change discards every category cache', (tester) async {
    var generation = 0;
    final api = MessagesApi(
        getJson: (_) async => throw StateError('unused'),
        getDesktopJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') {
            return {'ok': 1, 'data': '123'};
          }
          final category = uri.path.endsWith('/myCmt') ? '发出' : '收到';
          return comments('$category-session-$generation');
        });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MessagesPage(
            kind: MessageKind.comments,
            api: api,
            onLogin: () async {},
            sessionGeneration: () => generation)));
    await tester.pumpAndSettle();
    await _selectFilter(tester, '收到的评论', '发出的评论');
    await tester.pumpAndSettle();
    generation++;
    await _selectFilter(tester, '发出的评论', '收到的评论');
    await tester.pumpAndSettle();
    expect(find.text('收到-session-0'), findsNothing);
    expect(find.text('收到-session-1'), findsOneWidget);
    await _selectFilter(tester, '收到的评论', '发出的评论');
    await tester.pumpAndSettle();
    expect(find.text('发出-session-0'), findsNothing);
    expect(find.text('发出-session-1'), findsOneWidget);
  });
}
