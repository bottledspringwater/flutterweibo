import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/chat/chat_failed_bubble.dart';
import 'package:flutterweibo/messages/chat/chat_notice_classifier.dart';
import 'package:flutterweibo/messages/chat/chat_outbox_store.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/message_cache.dart';
import 'package:flutterweibo/messages/message_sync.dart';
import 'package:material_ui/material_ui.dart';

const _chat = (
  id: '2',
  group: false,
  request: false,
  title: 'Alice',
  preview: '',
  unread: 0,
  avatar: null,
  ext: null,
);

const _group = (
  id: '2',
  group: true,
  request: false,
  title: 'Group',
  preview: '',
  unread: 0,
  avatar: null,
  ext: null,
);

bool _notice(String body,
        {Map<String, dynamic> row = const {},
        int type = 0,
        int? subtype,
        String sender = '2',
        bool image = false,
        bool file = false}) =>
    isSystemChatNotice(
      row: row,
      type: type,
      subtype: subtype,
      sender: sender,
      plainBody: body,
      hasImage: image,
      hasAttachment: file,
    );

void main() {
  test('official notices match whole lines, including ordinary DM types', () {
    for (final text in [
      '你撤回了一条消息',
      '"Alice"撤回了一条消息',
      '你撤回了一条消息 重新编辑',
      '该消息已撤回',
      '已撤回一条成员消息。',
      'The other\n person recalled a message.',
      '对方未关注你，在对方回复你之前只能发送一条消息',
      '在收到对方回复之前，你只能发送一条消息',
      '由于对方的隐私设置，你无法发送私信',
      '消息已发出，但被对方拒收了',
      '对方已开启私信保护，无法接收消息',
      '风险提示：注意安全',
      '温馨提示：请勿转账',
      '尊敬的用户，群聊是网络公共空间。请遵守社区规则',
      'Alice、Bob、Carol、David、Ella、Frank、Grace邀请Harry加入了群聊',
      'Alice修改群名称为测试',
      '群主将Alice移出了群聊',
      '已解除全员禁言',
      'Alice已成为新群主',
      '管理员撤回了一条成员消息',
      '你已关注Alice，现在可以开始聊天了！',
      '你们已经成为好友, 现在可以开始聊天',
      '对方尚未关注你，在收到回复前只能发送一条消息',
      '以上是打招呼的内容',
      '以上为历史消息。',
      '安全提示：谨防诈骗',
      '系统提示:请确认',
      '防骗提醒：不要转账',
      'AliceMk3 邀请 某车站、用户100001 加入了群',
      'Alice加入了群聊',
      'Bob退出了群聊',
      'Alice被移出群聊',
      'Alice修改群名为ABC',
      'Bob开启了全员禁言',
      'Bob关闭了全员禁言',
    ]) {
      expect(_notice(text), isTrue, reason: text);
      expect(_notice(text, type: 321, subtype: 0), isTrue);
    }
    expect(_notice('对方未关注你是什么意思'), isFalse);
    expect(_notice('你撤回了一条消息吗'), isFalse);
    expect(_notice('普通消息', type: 321), isFalse);
    expect(_notice('普通消息', type: 321, subtype: 1), isTrue);
    expect(_notice(' ', sender: ''), isFalse);
    expect(_notice('提示', sender: ''), isFalse);
    expect(_notice('', sender: '0'), isTrue);
  });

  testWidgets('legacy deleted chats distinguish recalls from retained text',
      (tester) async {
    for (final body in ['', '旧私信']) {
      final dir = (await tester
          .runAsync(() => Directory.systemTemp.createTemp('chat-offline-')))!;
      addTearDown(() => dir.delete(recursive: true));
      final store = (await tester
          .runAsync(() async => MessageCache(directory: () async => dir)))!;
      const chat = _chat;
      final snapshot = store.thread('12', chat);
      await tester.runAsync(() => snapshot.write([
            (
              id: '1',
              sender: '联系人',
              senderUid: null,
              text: body,
              mine: false,
              senderAvatar: null,
              showMemberAvatar: false,
              isNotice: false,
              deleted: true,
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
      if (body.isEmpty) {
        final recall = find.text('联系人撤回了一条消息');
        expect(tester.widget<Text>(recall).textAlign, TextAlign.center);
        expect(find.byType(Card), findsNothing);
      } else {
        expect(find.text('旧私信'), findsOneWidget);
        expect(find.byType(DeletedMessageLabel), findsOneWidget);
        expect(find.text('已被删除'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  test('media wins over flags and structured cards block heuristics', () {
    for (final row in [
      {'dm_type': '9'},
      {'msg_type': 9},
      {'sys_type': '2'},
      {'is_system': 1},
      {'is_system': true},
      {'is_system': '1'},
      {'is_recall': '1'},
      {'recalled': true},
      {'msg_status': 3},
      {'recall_status': '1'},
    ]) {
      expect(_notice('x', row: row), isTrue);
      expect(_notice('x', row: row, image: true), isFalse);
      expect(_notice('x', row: row, file: true), isFalse);
    }
    for (final key in ['status', 'mblog', 'page_info', 'card_info']) {
      expect(_notice('x', type: 4, row: {key: {}}), isTrue);
      final row = {
        key: {'id': 1}
      };
      expect(_notice('x', type: 4, row: row), isFalse);
      expect(_notice('以上为历史消息', row: row), isFalse);
    }
  });

  test('profile links never turn a notice into a card in either inbox',
      () async {
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': {
          'msgs': [
            {
              'id': 1,
              'sender_id': 2,
              'type': 8,
              'text': '<a href="https://weibo.com/u/2">Alice</a>加入了群聊',
            }
          ]
        }
      },
    );
    for (final chat in [_chat, _group]) {
      final message = (await api.history(chat)).single;
      expect(message.isNotice, isTrue);
      expect(message.links, isEmpty);
      expect(message.showMemberAvatar, isFalse);
    }
  });

  test(
      'help links stay in notices while shared posts and live rooms stay cards',
      () async {
    for (final (prefix, label, url, notice) in [
      ('你撤回了一条消息 ', '重新编辑', 'https://help.weibo.com/edit', true),
      ('风险提示：', '查看帮助', 'https://help.weibo.com/help', true),
      ('尊敬的用户，群聊是网络公共空间。', '社区规则', 'https://help.weibo.com/policy', true),
      ('风险提示：', '查看微博', 'https://m.weibo.cn/detail/123', false),
      ('温馨提示：', '查看直播', 'https://live.weibo.com/12345678', false),
    ]) {
      final api = ChatApi(
          uid: '1',
          sendText: (_, __) async {},
          getJson: (_) async => {
                'ok': 1,
                'data': {
                  'msgs': [
                    {
                      'id': '1',
                      'sender_id': '2',
                      'text': '$prefix<a href="$url">$label</a>',
                      'url_objects': [
                        {
                          'info': {'url': url, 'title': label}
                        }
                      ]
                    },
                  ]
                },
              });
      for (final chat in [_chat, _group]) {
        final message = (await api.history(chat)).single;
        expect(message.isNotice, notice, reason: url);
        expect(message.links, notice ? isEmpty : isNotEmpty, reason: url);
        expect(
            chatMessageFromCache(chatMessageToCache(message)).isNotice, notice,
            reason: url);
      }
    }
  });

  test('outbox owns media, isolates threads and restores reply metadata',
      () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    Future<Directory> root() async => dir;
    final source = await File('${dir.path}/a.png').writeAsString('bytes');
    final store = ChatOutboxStore(root, '1', _chat);
    const reply = (id: '3', sender: 'Alice', text: 'hello');
    await store.add(ChatFailedMessage(
      text: 'caption',
      photoPaths: [source.path],
      reply: reply,
      atAll: true,
    ));
    await store.add(ChatFailedMessage(
      text: '',
      filePath: source.path,
      fileName: 'report.png',
    ));
    await source.delete();
    for (final other in [
      ChatOutboxStore(root, '1', _group),
      ChatOutboxStore(root, '2', _chat),
    ]) {
      await other.load();
      expect(other.items, isEmpty);
    }
    final reopened = ChatOutboxStore(root, '1', _chat);
    await reopened.load();
    final first = reopened.items.first;
    expect(first.reply, reply);
    expect(first.atAll, isTrue);
    expect(first.retrying, isFalse);
    final photo = File(first.photoPaths.single);
    expect(await photo.readAsString(), 'bytes');
    await reopened.remove(first);
    expect(await photo.exists(), isFalse);
    final last = reopened.items.single;
    expect(last.fileName, 'report.png');
    expect(await File(last.filePath!).readAsString(), 'bytes');
    await reopened.remove(last);
    expect(await File(last.filePath!).exists(), isFalse);
    await store.load();
    expect(store.items, isEmpty);
  });

  test('transport errors queue while explicit rejections retain drafts', () {
    expect(isChatDeliveryFailure(TimeoutException('offline')), isTrue);
    expect(isChatDeliveryFailure(const SocketException('offline')), isTrue);
    expect(
        isChatDeliveryFailure(
            const FeedException('offline', kind: FeedErrorKind.network)),
        isTrue);
    expect(
        isChatDeliveryFailure(
            const FeedException(Copy.deliveryCouldNotBeConfirmedRefreshThe)),
        isTrue);
    expect(isChatDeliveryFailure(const FeedException('rejected')), isFalse);
    expect(isChatDeliveryFailure(const FeedException(Copy.chatDraftSaveFailed)),
        isFalse);
  });

  test('unavailable storage still supports manual resend and deletion',
      () async {
    Future<Directory> unavailable() async => throw StateError('IO');
    final store = ChatOutboxStore(unavailable, '1', _chat);
    final item = ChatFailedMessage(text: 'hello');
    await store.add(item);
    var calls = 0;
    final api = ChatApi(
      uid: '1',
      getJson: (_) async => {},
      sendText: (_, text) async {
        expect(text, 'hello');
        calls++;
      },
    );
    await store.resend(item, api, null, () => false);
    expect(calls, 0);
    expect(store.items.single, item);
    await store.resend(item, api, null, () => true);
    expect(calls, 1);
    expect(store.items, isEmpty);
    await store.add(ChatFailedMessage(text: 'discard'));
    await store.remove(store.items.single);
    expect(store.items, isEmpty);
    expect(calls, 1);
  });

  test('partial photo retry persists only remaining photos without caption',
      () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    Future<Directory> root() async => dir;
    final store = ChatOutboxStore(root, '1', _chat);
    final paths = <String>[];
    for (final name in ['a', 'b', 'c']) {
      final file = await File('${dir.path}/$name.png').writeAsString(name);
      paths.add(file.path);
    }
    await store.add(ChatFailedMessage(text: 'caption', photoPaths: paths));
    final attempts = <String>[];
    final api = ChatApi(
      uid: '1',
      getJson: (_) async => {},
      sendText: (_, __) async => fail('expected photo'),
      sendPhoto: (_, file, text) async {
        attempts.add('${await file.readAsString()}-$text');
        if (attempts.length == 2) throw TimeoutException('offline');
      },
    );
    await expectLater(store.resend(store.items.single, api, null, () => true),
        throwsA(isA<TimeoutException>()));
    final reopened = ChatOutboxStore(root, '1', _chat);
    await reopened.load();
    expect(reopened.items.single.photoPaths, hasLength(2));
    expect(reopened.items.single.text, isEmpty);
    await reopened.resend(reopened.items.single, api, null, () => true);
    expect(attempts, ['a-caption', 'b-', 'b-', 'c-']);
    expect(reopened.items, isEmpty);
  });

  testWidgets('timeout clears composer and only explicit retry sends again',
      (tester) async {
    final sent = <String>[];
    final api = ChatApi(
      uid: '1',
      getJson: (_) async => {'ok': 1, 'data': <String, dynamic>{}},
      sendText: (_, text) async {
        sent.add(text);
        if (sent.length < 3) throw TimeoutException('offline');
      },
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ChatThread(api: api, chat: _chat),
    ));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    final strings = lookupAppLocalizations(const Locale('en'));
    for (final text in ['first', 'second']) {
      await tester.enterText(field, text);
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    }
    expect(sent, ['first', 'second']);
    final bubbles = find.byType(ChatFailedBubble);
    expect(bubbles, findsNWidgets(2));
    await tester.enterText(field, 'draft');
    await tester.pump();
    final item = tester.widget<ChatFailedBubble>(bubbles.first).item;
    await tester.tap(find.byKey(Key('chat-failed-retry-${item.localId}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatRetrySend));
    await tester.pumpAndSettle();
    expect(sent, ['first', 'second', item.text]);
    expect(tester.widget<TextField>(field).controller!.text, 'draft');
    expect(bubbles, findsOneWidget);
    await tester.longPress(bubbles);
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatDeleteFailedMessage));
    await tester.pumpAndSettle();
    expect(bubbles, findsNothing);
    expect(sent, hasLength(3));
    await tester.pumpWidget(const SizedBox());
  });
}
