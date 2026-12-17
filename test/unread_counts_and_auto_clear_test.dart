import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final hide in [false, true]) {
    testWidgets('first page checks visibility at completion (hide: $hide)',
        (tester) async {
      final pending = Completer<void>();
      final pages = <String>[];
      final synced = <Enum>[];
      final api = MessagesApi(
          getDesktopJson: (_) async => throw StateError('unused'),
          getJson: (uri) async {
            final page = uri.queryParameters['page']!;
            pages.add(page);
            await pending.future;
            return {
              'ok': 1,
              'data': {
                'maxPage': 2,
                'data': [
                  for (var i = 0; i < 14; i++)
                    {
                      'id': '$page$i',
                      'text': 'Message $page-$i',
                      'user': {'id': '5', 'screen_name': 'Reader'}
                    }
                ]
              }
            };
          });
      Widget app(bool visible) => MaterialApp(
          home: TickerMode(
              enabled: visible,
              child: MessagesPage(
                  kind: MessageKind.comments,
                  api: api,
                  onLogin: () async {},
                  sessionGeneration: () => 0,
                  onSynced: synced.add)));
      await tester.pumpWidget(app(true));
      await tester.pump();
      expect(pages, ['1']);
      expect(synced, isEmpty);
      if (hide) await tester.pumpWidget(app(false));
      pending.complete();
      await tester.pumpAndSettle();
      if (hide) {
        expect(synced, isEmpty);
        return;
      }
      expect(synced, [CommentCategory.received]);
      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(pages, ['1', '1']);
      expect(synced, [CommentCategory.received, CommentCategory.received]);
      await tester.drag(find.byType(ListView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(pages, ['1', '1', '2']);
      expect(synced, hasLength(2));
    });
  }

  testWidgets('returning from a chat reports only its unread messages',
      (tester) async {
    final groups = <int>[];
    final reads = <(String, int)>[];
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (uri) async => {
              'ok': 1,
              'data': {
                'maxPage': 1,
                'data': [
                  if (uri.path == '/message/msglist') ...[
                    {
                      'scheme': '/message/chat?gid=9',
                      'title': 'Team',
                      'unread': 3
                    },
                    {
                      'scheme': '/message/chat?gid=8',
                      'title': 'Other',
                      'unread': 2
                    },
                    {
                      'scheme': '/message/chat?uid=7',
                      'title': 'Alice',
                      'unread': 4
                    },
                  ]
                ]
              }
            });
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ChatInbox(
                api: api,
                onGroupUnreadObserved: groups.add,
                onConversationRead: (chat, count) =>
                    reads.add((chat.id, count))))));
    await tester.pumpAndSettle();
    expect(groups, [5]);
    for (final title in ['Team', 'Team', 'Alice']) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(groups, [5, 2]);
      expect(reads, [('9', 3), if (title == 'Alice') ('7', 4)]);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
