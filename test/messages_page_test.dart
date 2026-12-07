import 'package:flutterweibo/feed/feed_data.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/messages/messages_controller.dart';

void main() {
  for (final (needsSession, allowed) in [
    (false, true),
    (true, false),
    (true, true)
  ]) {
    testWidgets(
        'notification login action requires a session error and permission ($needsSession, $allowed)',
        (tester) async {
      var logins = 0;
      var attempts = 0;
      await tester.pumpWidget(MaterialApp(
          home: MessagesPage(
        kind: MessageKind.comments,
        api: MessagesApi(
          getJson: (_) async => throw StateError('unused'),
          getDesktopJson: (_) async => throw StateError('unused'),
        ),
        onLogin: () async {
          logins++;
        },
        sessionGeneration: () => 0,
        allowRelogin: allowed,
        verifyIdentity: () async {
          attempts++;
          throw FeedException('Read failed', needsSession: needsSession);
        },
      )));
      await tester.pumpAndSettle();
      final login = find.text('Log in to Weibo');
      expect(login, needsSession && allowed ? findsOneWidget : findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(logins, 0);
    });
  }

  for (final kind in MessageKind.values) {
    testWidgets('${kind.name} loads the next page on scroll', (tester) async {
      final pages = <String>[];
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MessagesPage(
          kind: kind,
          onLogin: () async {},
          sessionGeneration: () => 0,
          api: MessagesApi(
            getDesktopJson: (_) async => throw StateError('unused'),
            getJson: (uri) async {
              final page = uri.queryParameters['page']!;
              pages.add(page);
              return {
                'ok': 1,
                'data': {
                  'maxPage': 2,
                  'data': [
                    for (var i = 0; i < (page == '1' ? 14 : 1); i++)
                      {
                        'id': '$page$i',
                        'text': '消息 $page-$i',
                        'created_at': 'Sat Jan 20 12:00:00 +0000 2024',
                        'user': {'id': '5', 'screen_name': '读者'},
                      },
                  ],
                },
              };
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(pages, ['1']);
      final firstAvatar = tester.getRect(find.byType(CircleAvatar).first);
      final firstAuthor = tester.getRect(find.text('读者').first);
      expect(firstAvatar.top, lessThanOrEqualTo(firstAuthor.top));
      expect(firstAvatar.bottom, greaterThan(firstAuthor.center.dy));
      expect(find.text('Sat Jan 20 12:00:00 +0000 2024'), findsNothing);
      expect(find.textContaining(RegExp(r'^2024-01-\d{2} \d{2}:\d{2}$')),
          findsWidgets);
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(pages, ['1', '2']);
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('消息 2-0'), findsOneWidget);
      expect(pages, ['1', '2']);
    });
  }

  testWidgets('embedded notifications use the host banner and render the feed',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        appBar: AppBar(title: const Text('消息')),
        body: MessagesPage(
          kind: MessageKind.comments,
          embedded: true,
          onLogin: () async {},
          sessionGeneration: () => 0,
          api: MessagesApi(
            getDesktopJson: (_) async => throw StateError('unused'),
            getJson: (_) async => {
              'ok': 1,
              'data': [
                {
                  'id': '1',
                  'text': '测试评论',
                  'user': {'id': '5', 'screen_name': '读者'},
                },
              ],
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byTooltip('收到的评论'), findsOneWidget);
    expect(find.text('测试评论'), findsOneWidget);
  });

  testWidgets('received interaction renders and retry uses the failed page',
      (tester) async {
    final pages = <String>[];
    var fail = true;
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: MessagesPage(
            kind: MessageKind.comments,
            onLogin: () async {},
            sessionGeneration: () => 0,
            api: MessagesApi(
                getJson: (_) async => throw StateError('unused'),
                getDesktopJson: (uri) async {
                  if (uri.path == '/ajax/statuses/config')
                    return {'ok': 1, 'data': '123'};
                  final page =
                      uri.queryParameters['max_id'] == null ? '1' : '2';
                  pages.add(page);
                  if (page == '2' && fail) throw Exception('offline');
                  return {
                    'ok': 1,
                    'data': {
                      'next_cursor': page == '1' ? 'next' : 0,
                      'comments': [
                        {
                          'id': page,
                          'text': '收到的评论${page}',
                          'user': {'id': '5', 'screen_name': '读者'},
                        }
                      ]
                    }
                  };
                }))));
    await tester.pumpAndSettle();
    expect(find.text('收到的评论1'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(find.text('收到的评论1'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2']);
    fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('收到的评论2'), findsOneWidget);
    expect(pages, ['1', '2', '2']);
  });
  test('reset rejects late response from previous session', () async {
    final pending = Completer<MessagePage>();
    final controller = MessagesController(load: (_, __) => pending.future);
    final request = controller.refresh();
    controller.reset();
    pending.complete(const MessagePage(
        [MessageEntry(id: '1', author: 'old', text: 'private')],
        sourceIds: ['1'], hasMore: false));
    await request;
    expect(controller.items, isEmpty);
    expect(controller.loading, false);
    controller.dispose();
  });
  test('old request cannot clear the new session response', () async {
    final old = Completer<MessagePage>();
    var calls = 0;
    final controller = MessagesController(load: (_, __) {
      if (calls++ == 0) return old.future;
      return Future.value(const MessagePage(
          [MessageEntry(id: 'new', author: 'new', text: 'new')],
          sourceIds: ['new'], hasMore: false));
    });
    final first = controller.refresh();
    controller.reset();
    await controller.refresh();
    old.completeError(StateError('session changed'));
    await first;
    expect(controller.items.single.id, 'new');
    expect(controller.error, isNull);
    controller.dispose();
  });

  test('likes without a disk snapshot survive an empty refresh', () async {
    var calls = 0;
    final controller = MessagesController(
      retainOnRefresh: true,
      load: (_, __) async => calls++ == 0
          ? const MessagePage(
              [MessageEntry(id: '1', author: '读者', text: '赞了你的微博')],
              sourceIds: ['1'], hasMore: false)
          : const MessagePage([], sourceIds: [], hasMore: false),
    );
    await controller.open();
    await controller.refresh();
    expect(controller.items.single.id, '1');
    controller.reset();
    expect(controller.items, isEmpty);
    controller.dispose();
  });

  test('repeated source pages stop without confusing filtered empty pages',
      () async {
    final controller = MessagesController(
        load: (_, __) async =>
            const MessagePage([], sourceIds: ['mention'], hasMore: true));
    await controller.refresh();
    expect(controller.hasMore, true);
    await controller.more();
    expect(controller.hasMore, false);
    controller.dispose();
  });
}
