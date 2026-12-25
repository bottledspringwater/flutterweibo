import 'dart:io';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/message_cache.dart';

const _service = (
  id: '2016713117',
  group: false,
  request: false,
  title: '客服的新昵称',
  preview: '',
  unread: 1,
  avatar: null,
  ext: null,
);
const _cached = (
  id: '9',
  sender: '客服',
  senderUid: null,
  text: '已保存的客服消息',
  mine: false,
  senderAvatar: null,
  showMemberAvatar: false,
  isNotice: false,
  deleted: false,
  links: <Never>[],
  image: null,
  attachment: null,
  reply: null,
  reactions: <ChatMessageReaction>[],
  sentAt: null,
);
Map<String, dynamic> _response() => {
      'ok': 1,
      'data': {
        'msgs': [
          {'id': '10', 'text': '手动更新的消息'}
        ]
      },
    };
Widget _app(ChatApi api, {MessageCache? cache, Key? key}) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: ChatThread(key: key, api: api, chat: _service, cache: cache),
    );
Future<void> _drainCache(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

void main() {
  for (final action in ['send', 'refresh']) {
    testWidgets('stale $action cannot authorize a page after an API round trip',
        (tester) async {
      final pending = Completer<void>();
      var originalReads = 0, replacementReads = 0;
      final original = ChatApi(
          uid: '1',
          sendText: (_, __) => pending.future,
          getJson: (uri) async {
            originalReads++;
            return _response();
          });
      final replacement = ChatApi(
          uid: '2',
          sendText: (_, __) async {},
          getJson: (_) async {
            replacementReads++;
            return _response();
          });
      await tester.pumpWidget(_app(original));
      await tester.pumpAndSettle();
      if (action == 'send') {
        await tester.enterText(find.byType(TextField), '原先的发送');
        await tester.pump();
        await tester.tap(find.byKey(const Key('chat-send')));
        await tester.pump();
      } else {
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(_app(replacement));
      await tester.pumpWidget(_app(original));
      if (action == 'send') {
        pending.complete();
      } else {
        await tester.tap(find.widgetWithText(FilledButton, '刷新'));
      }
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2, seconds: 1));
      expect(originalReads, 0);
      expect(replacementReads, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('refresh confirmation cannot authorize a replacement API',
      (tester) async {
    var replacementReads = 0;
    final original = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => _response());
    final replacement = ChatApi(
        uid: '2',
        sendText: (_, __) async {},
        getJson: (_) async {
          replacementReads++;
          return _response();
        });
    await tester.pumpWidget(_app(original));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app(replacement));
    await tester.tap(find.widgetWithText(FilledButton, '刷新'));
    await tester.pumpAndSettle();
    expect(replacementReads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('pending or failed service send never unlocks automatic reads',
      (tester) async {
    final pending = Completer<void>();
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) => pending.future,
        getJson: (_) async {
          reads++;
          return _response();
        });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '待确认发送');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    expect(reads, 0);
    pending.completeError(const FeedException('发送失败'));
    await tester.pumpAndSettle();
    expect(find.text('发送失败'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    expect(reads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('late send completion cannot connect a reopened service page',
      (tester) async {
    final pending = Completer<void>();
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) => pending.future,
        getJson: (_) async {
          reads++;
          return _response();
        });
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '离开前发送');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_app(api, key: const ValueKey('fresh-page')));
    await tester.pumpAndSettle();
    pending.complete();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    expect(reads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'late send acknowledgement does not connect a replacement account',
      (tester) async {
    final pending = Completer<void>();
    var originalReads = 0, replacementReads = 0;
    final original = ChatApi(
        uid: '1',
        sendText: (_, __) => pending.future,
        getJson: (_) async {
          originalReads++;
          return _response();
        });
    final replacement = ChatApi(
        uid: '2',
        sendText: (_, __) async {},
        getJson: (_) async {
          replacementReads++;
          return _response();
        });
    await tester.pumpWidget(_app(original));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '原账号发送');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();
    await tester.pumpWidget(_app(replacement));
    pending.complete();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    expect(originalReads, 0);
    expect(replacementReads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'successful delivery keeps the page connected when its readback fails',
      (tester) async {
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (uri) async {
          if (uri.queryParameters.containsKey('max_id'))
            return {
              'ok': 1,
              'data': {'msgs': []}
            };
          reads++;
          if (reads == 1) throw const FeedException('回读失败');
          return _response();
        });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '发送成功');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pumpAndSettle();
    expect(reads, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('手动更新的消息'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('repeated successful sends keep a single polling timer',
      (tester) async {
    var latestReads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (uri) async {
          if (uri.queryParameters.containsKey('max_id'))
            return {
              'ok': 1,
              'data': {'msgs': []}
            };
          latestReads++;
          return _response();
        });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    for (var index = 0; index < 2; index++) {
      await tester.enterText(find.byType(TextField), '主动消息$index');
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.pumpAndSettle();
    }
    expect(latestReads, 2);
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    await tester.pumpAndSettle();
    expect(latestReads, 3);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('successful service send connects only this page until it closes',
      (tester) async {
    var latestReads = 0, sends = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {
          sends++;
        },
        getJson: (uri) async {
          if (uri.queryParameters.containsKey('max_id'))
            return {
              'ok': 1,
              'data': {'msgs': []}
            };
          latestReads++;
          return {
            'ok': 1,
            'data': {
              'msgs': [
                {'id': '${10 + latestReads}', 'text': '客服回复$latestReads'}
              ]
            }
          };
        });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    expect(latestReads, 0);
    await tester.enterText(find.byType(TextField), '主动咨询');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pumpAndSettle();
    expect(sends, 1);
    expect(latestReads, 1);
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    await tester.pumpAndSettle();
    expect(latestReads, 2);
    expect(find.text('客服回复2'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(latestReads, 3);
    expect(find.text('客服回复3'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(find.text('联网更新可能触发客服自动回复。'), findsNothing);
    expect(latestReads, 4);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_app(api, key: const ValueKey('new-session')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    expect(latestReads, 4);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(find.text('联网更新可能触发客服自动回复。'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(latestReads, 4);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('confirmed refresh waits for slow cached history before merging',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('service-delayed-')))!;
    final gate = Completer<Directory>();
    addTearDown(() {
      if (!gate.isCompleted) gate.complete(dir);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final stable = MessageCache(directory: () async => dir);
    await tester.runAsync(() => stable.thread('1', _service).write([_cached]));
    final delayed = MessageCache(directory: () => gate.future);
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          return _response();
        });
    await tester.pumpWidget(_app(api, cache: delayed));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '刷新'));
    await tester.pump();
    expect(reads, 0);
    gate.complete(dir);
    await _drainCache(tester);
    expect(reads, 1);
    expect(find.text('已保存的客服消息'), findsOneWidget);
    expect(find.text('手动更新的消息'), findsOneWidget);
    final saved =
        await tester.runAsync(() => stable.thread('1', _service).read());
    expect(saved!.map((m) => m.id), containsAll(['9', '10']));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('cached service search confirms its manual older-page request',
      (tester) async {
    var reads = 0;
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('service-search-')))!;
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cache = MessageCache(directory: () async => dir);
    await tester.runAsync(() => cache.thread('1', _service).write([_cached]));
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (uri) async {
          reads++;
          expect(uri.queryParameters['max_id'], '9');
          return {
            'ok': 1,
            'data': {
              'msgs': [
                {'id': '8', 'text': '更早的客服消息'}
              ]
            }
          };
        });
    await tester.pumpWidget(_app(api, cache: cache));
    await _drainCache(tester);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '更早');
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.tap(find.widgetWithText(TextButton, '加载更多'));
    await tester.pumpAndSettle();
    expect(find.text('联网更新可能触发客服自动回复。'), findsOneWidget);
    expect(reads, 0);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.tap(find.widgetWithText(TextButton, '加载更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '刷新'));
    await _drainCache(tester);
    expect(reads, 1);
    expect(find.text('更早的客服消息'), findsOneWidget);
    final saved = await tester.runAsync(
        () => MessageCache(directory: () async => dir).thread('1', _service).read());
    expect(saved!.map((m) => m.id), containsAll(['8', '9']));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('empty service search does not offer an invalid older-page load',
      (tester) async {
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          return _response();
        });
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '客服');
    await tester.pumpAndSettle();
    expect(reads, 0);
    expect(find.widgetWithText(TextButton, '加载更多'), findsNothing);
    expect(find.text('暂无本地记录'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  // Removing the API guard must fail before the real transport boundary runs.
  test('implicit customer-service history is refused before transport',
      () async {
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          return _response();
        });
    await expectLater(api.history(_service), throwsA(isA<FeedException>()));
    expect(reads, 0);
  });

  // Reintroducing open/resume/timer/automatic-page reads must fail this test.
  testWidgets(
      'cached service chat survives reopen resume timer and scrolling without network',
      (tester) async {
    var reads = 0;
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('service-cache-')))!;
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cache = MessageCache(directory: () async => dir);
    await tester.runAsync(() => cache.thread('1', _service).write([_cached]));
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          return _response();
        });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(_app(api, cache: cache));
    await _drainCache(tester);
    expect(find.text('已保存的客服消息'), findsOneWidget);
    expect(reads, 0);
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.drag(find.byKey(const PageStorageKey('chat-thread-messages')),
        const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester
        .pumpWidget(_app(api, cache: cache, key: const ValueKey('reopened')));
    await _drainCache(tester);
    expect(find.text('已保存的客服消息'), findsOneWidget);
    expect(reads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  // An empty cache must not silently authorize a history read or refresh retry.
  testWidgets('empty service chat reads only after confirmed refresh',
      (tester) async {
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          return _response();
        });
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(find.text('联网更新可能触发客服自动回复。'), findsOneWidget);
    expect(reads, 0);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '刷新'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('手动更新的消息'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    expect(reads, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
      'explicit permission grants one service read, not future automatic reads',
      () async {
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          return _response();
        });
    expect((await api.history(_service, userInitiated: true)).single.text,
        '手动更新的消息');
    await expectLater(api.history(_service), throwsA(isA<FeedException>()));
    expect(reads, 1);
  });

  test(
      'ordinary nickname matches and same numeric group ID keep automatic reads',
      () async {
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          return _response();
        });
    for (final chat in <ChatConversation>[
      (
        id: '2',
        group: false,
        request: false,
        title: '微博客服',
        preview: '',
        unread: 0,
        avatar: null,
        ext: null
      ),
      (
        id: '2016713117',
        group: true,
        request: false,
        title: '群聊',
        preview: '',
        unread: 0,
        avatar: null,
        ext: null
      ),
    ]) {
      expect((await api.history(chat)).single.text, '手动更新的消息');
    }
    expect(reads, 2);
  });

  testWidgets(
      'account change while refresh confirmation is open prevents the read',
      (tester) async {
    var current = true, reads = 0;
    final api = ChatApi(
        uid: '1',
        isCurrent: () => current,
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          return _response();
        });
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    current = false;
    await tester.tap(find.widgetWithText(FilledButton, '刷新'));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an intentional service send reads back without a confirmation',
      (tester) async {
    var reads = 0, sends = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, text) async {
          expect(text, '主动咨询');
          sends++;
        },
        getJson: (uri) async {
          if (uri.queryParameters.containsKey('max_id')) {
            return {
              'ok': 1,
              'data': {'msgs': []}
            };
          }
          reads++;
          return _response();
        });
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    expect(reads, 0);
    expect(sends, 0);
    await tester.enterText(find.byType(TextField), '主动咨询');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pumpAndSettle();
    expect(sends, 1);
    expect(reads, 1);
    expect(find.text('手动更新的消息'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'manual older service pages confirm before using the cached boundary',
      (tester) async {
    var reads = 0;
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('service-older-')))!;
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final cache = MessageCache(directory: () async => dir);
    await tester.runAsync(() => cache.thread('1', _service).write([_cached]));
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (uri) async {
          reads++;
          expect(uri.queryParameters['max_id'], '9');
          return {
            'ok': 1,
            'data': {
              'msgs': [
                {'id': '8', 'text': '更早的客服消息'}
              ]
            }
          };
        });
    await tester.pumpWidget(_app(api, cache: cache));
    await _drainCache(tester);
    expect(reads, 0);
    await tester.tap(find.widgetWithText(TextButton, '加载更多'));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.tap(find.widgetWithText(FilledButton, '刷新'));
    await _drainCache(tester);
    expect(reads, 1);
    expect(find.text('更早的客服消息'), findsOneWidget);
    final saved = await tester.runAsync(
        () => MessageCache(directory: () async => dir).thread('1', _service).read());
    expect(saved!.map((m) => m.id), containsAll(['8', '9']));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('failed explicit reads require another confirmation before retry',
      (tester) async {
    var reads = 0;
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async {
          reads++;
          if (reads == 1) throw const FeedException('读取失败');
          return _response();
        });
    await tester.pumpWidget(_app(api));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '刷新'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('读取失败'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2, seconds: 1));
    expect(reads, 1);
    await tester.tap(find.widgetWithText(TextButton, '重试'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    await tester.tap(find.widgetWithText(TextButton, '重试'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '刷新'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('手动更新的消息'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
