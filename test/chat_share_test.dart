import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/sharing/chat_share_page.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  const ChatConversation chat = (
    id: '2',
    group: false,
    request: false,
    title: 'Friend',
    preview: 'Preview',
    unread: 0,
    avatar: null,
    ext: null
  );
  Widget app(Widget child) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(body: child));

  testWidgets('selecting a share target does not open a thread or send',
      (tester) async {
    var sent = 0, selected = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {
          sent++;
        },
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'scheme': '/message/chat?uid=2',
                    'user': {'id': '2', 'screen_name': 'Friend'}
                  }
                ]
              }
            });
    await tester.pumpWidget(app(ChatInbox(
        api: api,
        onSelected: (target, _) async {
          selected++;
        })));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Friend'));
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(sent, 0);
    expect(find.byType(ChatThread), findsNothing);
  });
  testWidgets('preview never sends automatically and rejects a changed account',
      (tester) async {
    var sent = 0;
    var current = true;
    final api = ChatApi(
        uid: '1',
        isCurrent: () => current,
        getJson: (_) async => {},
        sendText: (_, __) async {
          sent++;
        });
    await tester.pumpWidget(app(ChatSharePage(
        api: api,
        chat: chat,
        text: '@Author\nBody\nhttps://m.weibo.cn/detail/123')));
    await tester.pumpAndSettle();
    expect(sent, 0);
    current = false;
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(sent, 0);
    expect(find.text('Account changed. Choose the conversation again.'),
        findsOneWidget);
  });

  testWidgets('explicit confirmation sends the displayed text once and returns',
      (tester) async {
    final pending = Completer<void>();
    var count = 0;
    String? sentText;
    bool? result;
    final api = ChatApi(
        uid: '1',
        getJson: (_) async => {},
        isCurrent: () => true,
        sendText: (target, text) {
          expect(target.id, '2');
          count++;
          sentText = text;
          return pending.future;
        });
    await tester.pumpWidget(app(Builder(
        builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<bool>(MaterialPageRoute(
                  builder: (_) => ChatSharePage(
                      api: api,
                      chat: chat,
                      text: '@Author\nBody\nhttps://m.weibo.cn/detail/123')));
            },
            child: const Text('Preview')))));
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(count, 0);
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(count, 1);
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(count, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(sentText, '@Author\nBody\nhttps://m.weibo.cn/detail/123');
    expect(result, isTrue);
    expect(find.text('Preview'), findsOneWidget);
  });

  testWidgets('an unconfirmed send stays visible and cannot be submitted twice',
      (tester) async {
    var count = 0;
    final api = ChatApi(
        uid: '1',
        getJson: (_) async => {},
        sendText: (_, __) async {
          count++;
          throw StateError('unconfirmed');
        });
    await tester.pumpWidget(
        app(ChatSharePage(api: api, chat: chat, text: 'Shared text')));
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(count, 1);
    expect(find.text('Shared text'), findsOneWidget);
    expect(
        find.text('Send unconfirmed. Check the conversation.'), findsOneWidget);
    expect(
        tester.widget<TextButton>(find.byType(TextButton)).onPressed, isNull);
  });
}
