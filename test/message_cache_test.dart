import 'dart:io';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/message_cache.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_controller.dart';
import 'package:flutterweibo/reading/reading_store.dart';

void main() {
  test('snapshot continuity survives file migration and shared writes',
      () async {
    final dir = await Directory.systemTemp.createTemp('message-state-');
    final reading = ReadingStore(directory: () async => dir)
      ..owner.value = '12';
    addTearDown(() async {
      reading.dispose();
      await dir.delete(recursive: true);
    });
    MessageSnapshot<MessageEntry> notices(MessageCache cache) =>
        cache.notifications('12', MessageKind.likes, CommentCategory.received);
    final file = notices(MessageCache(directory: () async => dir));
    final shared =
        notices(MessageCache(directory: () async => dir, reading: reading));
    const items = [MessageEntry(id: '1', author: 'A', text: 'Saved')];
    await file.write(items);
    expect((await file.readState()).contiguous, isFalse);
    expect((await file.read()).single.text, 'Saved');
    await file.write(items, contiguous: true);
    expect((await file.readState()).contiguous, isTrue);
    expect((await shared.readState()).contiguous, isTrue);
    expect((await file.read()), isEmpty);
    expect((await shared.readState()).contiguous, isTrue);
    await shared.write(items);
    final legacy = await shared.readState();
    expect(legacy.items.single.text, 'Saved');
    expect(legacy.contiguous, isFalse);
    await shared.write(items, contiguous: true);
    expect((await shared.readState()).contiguous, isTrue);
    expect((await shared.read()).single.text, 'Saved');
  });

  test('an old message file is not exposed after changing the login owner',
      () async {
    final dir = await Directory.systemTemp.createTemp('message-owner-');
    final reading = ReadingStore(directory: () async => dir)
      ..owner.value = '34';
    addTearDown(() async {
      reading.dispose();
      await dir.delete(recursive: true);
    });
    final old = MessageCache(directory: () async => dir);
    await old
        .notifications('12', MessageKind.likes, CommentCategory.received)
        .write([const MessageEntry(id: '1', author: 'A', text: 'private')]);
    final shared = MessageCache(directory: () async => dir, reading: reading);
    expect(
        await shared
            .notifications('12', MessageKind.likes, CommentCategory.received)
            .read(),
        isEmpty);
  });
  test('unmigrated message files are included in unified cache clearing',
      () async {
    final dir = await Directory.systemTemp.createTemp('message-clear-');
    final reading = ReadingStore(directory: () async => dir)
      ..owner.value = '12';
    addTearDown(() async {
      reading.dispose();
      await dir.delete(recursive: true);
    });
    final old = MessageCache(directory: () async => dir);
    final snapshot =
        old.notifications('12', MessageKind.likes, CommentCategory.received);
    await snapshot
        .write([const MessageEntry(id: '1', author: 'A', text: 'private')]);
    await reading.clearAll();
    expect(await snapshot.read(), isEmpty);
  });
  test(
      'shared message snapshots import old files and appear in the storage budget',
      () async {
    final dir = await Directory.systemTemp.createTemp('message-migrate-');
    final reading = ReadingStore(directory: () async => dir)
      ..owner.value = '12';
    addTearDown(() async {
      reading.dispose();
      await dir.delete(recursive: true);
    });
    final old = MessageCache(directory: () async => dir);
    await old
        .notifications('12', MessageKind.likes, CommentCategory.received)
        .write(
            [const MessageEntry(id: '1', author: 'A', text: 'Saved message')]);
    final current = MessageCache(directory: () async => dir, reading: reading);
    final snapshot = current.notifications(
        '12', MessageKind.likes, CommentCategory.received);
    expect((await snapshot.read()).single.text, 'Saved message');
    expect(reading.categories.value['messages'], greaterThan(0));
    await current.clear();
    expect(await snapshot.read(), isEmpty);
  });
  test('only explicit post deletion adds the label state and saves it',
      () async {
    final dir = await Directory.systemTemp.createTemp('deleted-notice-');
    addTearDown(() => dir.delete(recursive: true));
    final snapshot = MessageCache(directory: () async => dir)
        .notifications('12', MessageKind.likes, CommentCategory.received);
    const entry = MessageEntry(
      id: '1:3',
      author: '用户',
      text: '点赞',
      post: WeiboPost(id: '2', author: '原作者', text: '保留原帖'),
    );
    var response = <String, dynamic>{'ok': 0, 'msg': '当前不可见'};
    final api = MessagesApi(
      getJson: (_) async => response,
      getDesktopJson: (_) async => throw StateError('unused'),
    );
    final controller = MessagesController(
      cache: snapshot,
      checkPostDeleted: api.checkPostDeleted,
      load: (_, __) async =>
          const MessagePage([entry], sourceIds: ['1:3'], hasMore: false),
    );
    addTearDown(controller.dispose);
    await controller.open();
    expect(controller.items.single.postDeleted, isFalse);
    response = {'ok': 0, 'msg': '该微博已被删除'};
    await controller.sync();
    final saved = (await snapshot.read()).single;
    expect(saved.postDeleted, isTrue);
    expect(saved.post?.text, '保留原帖');
  });

  testWidgets(
      'chat displays cached text before network and preserves deletions',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('chat-offline-')))!;
    addTearDown(() => dir.delete(recursive: true));
    final store = (await tester
        .runAsync(() async => MessageCache(directory: () async => dir)))!;
    const ChatConversation chat = (
      id: '8',
      group: false,
      request: false,
      title: '私信',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    );
    final snapshot = store.thread('12', chat);
    await tester.runAsync(() => snapshot.write([
          (
            id: '1',
            sender: '联系人',
            senderUid: null,
            text: '已缓存的私信',
            mine: false,
            senderAvatar: null,
            showMemberAvatar: false,
            isNotice: false,
            deleted: false,
            links: [],
            image: null,
            attachment: null,
            reply: null,
            reactions: const [],
            sentAt: null,
          ),
        ]));
    final (network, started) = (await tester.runAsync(
        () async => (Completer<Map<String, dynamic>>(), Completer<void>())))!;
    final api = ChatApi(
      uid: '12',
      sendText: (_, __) async {},
      getJson: (_) {
        started.complete();
        return network.future;
      },
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: ChatThread(api: api, chat: chat, cache: store)));
      await started.future;
    });
    await tester.pump();
    expect(find.text('已缓存的私信'), findsOneWidget);
    expect(find.text('已被删除'), findsNothing);
    await tester.runAsync(() async {
      network.complete({
        'ok': 1,
        'data': {
          'msgs': [
            {'id': '1', 'deleted': 1}
          ]
        },
      });
      await network.future;
      // Let the cache write drain before checking the persisted snapshot.
      expect((await snapshot.read()).single.deleted, isTrue);
    });
    await tester.pump();
    expect(find.text('已缓存的私信'), findsOneWidget);
    expect(find.text('已被删除'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
      'cached notifications survive offline and merge without inferring deletion',
      () async {
    final dir = await Directory.systemTemp.createTemp('message-cache-');
    addTearDown(() => dir.delete(recursive: true));
    MessageCache store() => MessageCache(directory: () async => dir);
    const old = MessageEntry(id: '1', author: '用户', text: '旧内容');
    const newer = MessageEntry(id: '2', author: '用户', text: '新内容');
    final first = MessagesController(
      cache: store()
          .notifications('12', MessageKind.comments, CommentCategory.received),
      load: (_, __) async =>
          const MessagePage([old], sourceIds: ['1'], hasMore: false),
    );
    await first.open();
    first.dispose();

    var offline = true;
    final second = MessagesController(
      cache: store()
          .notifications('12', MessageKind.comments, CommentCategory.received),
      load: (_, __) async {
        if (offline) throw const SocketException('offline');
        return const MessagePage([newer], sourceIds: ['2'], hasMore: false);
      },
    );
    await second.open();
    expect(second.items.single.text, '旧内容');
    expect(second.error, isNull);
    offline = false;
    await second.refresh();
    expect(second.items.map((item) => item.text), ['新内容', '旧内容']);
    expect(second.items.last.deleted, isFalse);
    second.dispose();

    expect(
        await store()
            .notifications('34', MessageKind.comments, CommentCategory.received)
            .read(),
        isEmpty);
    await store().clear();
    expect(
        await store()
            .notifications('12', MessageKind.comments, CommentCategory.received)
            .read(),
        isEmpty);
  });
}
