import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutterweibo/feed/feed_data.dart' show FeedException;
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/messages/chat_composer.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_remote_api.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_bubble_actions_test.dart' show ChatFixture;

const original = {
  'id': '501',
  'sender_id': '2',
  'sender_screen_name': 'Alice',
  'text': 'Hello'
};
const full = {'id': '502', 'source_msg': original};
const partial = {'id': '503', 'ext_text': '{"source_msg_id":501}'};

void main() {
  test('source message takes priority and extensions tolerate missing data',
      () {
    expect(
        parseChatReplyRef({
          ...full,
          'ext_text': {'source_msg_id': 1}
        }),
        (id: '501', sender: 'Alice', text: 'Hello'));
    for (final ext in [
      partial['ext_text'],
      {'source_msg_id': ' 501 '}
    ]) {
      expect(parseChatReplyRef({'ext_text': ext}),
          (id: '501', sender: '', text: ''));
    }
    for (final ext in [
      null,
      {},
      'broken',
      {'source_msg_id': 0}
    ]) {
      expect(parseChatReplyRef({'ext_text': ext}), isNull);
    }
  });

  test('cache preserves reply references and scrubs deleted rows', () {
    final row = <String, dynamic>{
      'id': '502',
      'sender': 'Bob',
      'text': 'Answer',
      'mine': true,
      'showAvatar': false,
    };
    expect(chatMessageFromCache(row).reply, isNull);
    for (final id in ['', ' 0 ', null]) {
      expect(
          chatMessageFromCache({
            ...row,
            'reply': {'id': id}
          }).reply,
          isNull);
    }
    row['reply'] = {'id': ' 501 ', 'sender': 'Alice', 'text': 'Hello'};
    final cached = chatMessageToCache(chatMessageFromCache(row));
    expect(chatMessageFromCache(cached).reply,
        (id: '501', sender: 'Alice', text: 'Hello'));
    final deleted = chatMessageFromCache({...cached, 'deleted': true});
    expect(deleted.reply, isNull);
    expect(chatMessageToCache(deleted)['reply'], isNull);
  });

  testWidgets('no Reply action without WebIM', (tester) async {
    await ChatFixture().open(tester, original, withRemote: false);
    await tester.longPress(find.byKey(const Key('chat-bubble-501')));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Reply'), findsNothing);
  });

  final answer = {...original, 'id': '502', 'text': 'Answer'};
  final pill502 = find.byKey(const Key('chat-reply-pill-502'));
  final banner = find.byKey(const Key('chat-webim-session-banner'));
  testWidgets('refresh retries transient WebIM failure', (tester) async {
    var reads = 0;
    await ChatFixture().open(tester, original,
        additionalRows: [answer], webImRows: [full], beforeWebImRead: () {
      if (++reads == 1) throw const SocketException('offline');
    });
    expect(pill502, findsNothing);
    expect(banner, findsNothing);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(pill502, findsOneWidget);
  });

  testWidgets('expired session can be verified or dismissed', (tester) async {
    var verified = false;
    await ChatFixture().open(tester, original,
        additionalRows: [answer], webImRows: [full], beforeWebImRead: () {
      if (!verified)
        throw const FeedException(Copy.logInToContinue, needsSession: true);
    }, onOpenSession: () async {
      verified = true;
    });
    expect(banner, findsOneWidget);
    await tester.tap(find.byKey(const Key('chat-webim-reverify')));
    await tester.pumpAndSettle();
    expect(verified, isTrue);
    expect(banner, findsNothing);
    expect(pill502, findsOneWidget);
    verified = false;
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('chat-webim-banner-dismiss')));
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
  });

  testWidgets('sending a file keeps the queued reply', (tester) async {
    final dir = Directory.systemTemp.createTempSync('chat-reply-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/note.txt')..writeAsStringSync('note');
    const channel = MethodChannel('weibo/chat_files');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel, (_) async => {'path': file.path, 'name': 'note.txt'});
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final sent = <String>[];
    final fixture = ChatFixture()..writeResult = {'id': 502};
    await fixture.open(tester, original, onSendFile: sent.add);
    await tester.longPress(find.byKey(const Key('chat-bubble-501')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    ChatComposer composer() =>
        tester.widget<ChatComposer>(find.byType(ChatComposer));
    await tester.runAsync(composer().onPickFile!);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-file-preview')), findsOneWidget);
    expect(find.byKey(const Key('chat-reply-preview')), findsOneWidget);
    const notice = 'Attachment sent separately; quote reply kept for your text';
    expect(find.text(notice), findsNothing);
    await tester.runAsync(composer().onSend!);
    await tester.pumpAndSettle();
    expect(sent, ['note.txt']);
    expect(find.text(notice), findsOneWidget);
    expect(find.byKey(const Key('chat-file-preview')), findsNothing);
    expect(find.byKey(const Key('chat-reply-preview')), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Answer');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pumpAndSettle();
    final fields = fixture.writes.single.$2;
    expect(fields['text'], 'Answer');
    expect(jsonDecode(fields['extensions']!)['source_msg_id'], 501);
    expect(find.byKey(const Key('chat-reply-preview')), findsNothing);
  });

  for (final group in [false, true]) {
    final kind = group ? 'group' : 'DM';
    final path = group
        ? '/webim/groupchat/send_message.json'
        : '/webim/2/direct_messages/new.json';
    final metadata = group ? 'annotations' : 'extensions';
    final body = group ? 'content' : 'text';
    test('$kind reads reply details and posts structured text', () async {
      final api = ChatRemoteApi(
          uid: '1',
          get: (endpoint, args) async {
            expect(
                endpoint,
                group
                    ? '/webim/groupchat/query_message.json'
                    : '/webim/2/direct_messages/conversation.json');
            expect(args[group ? 'max_mid' : 'max_id'], '504');
            return {
              'data': {
                (group ? 'messages' : 'direct_messages'): [full, partial]
              }
            };
          },
          post: (endpoint, fields) async {
            expect(endpoint, path);
            expect(fields[body], 'Answer');
            expect(fields[group ? 'id' : 'uid'], '2');
            final ext = jsonDecode(fields[metadata]!);
            expect(ext['source_msg_id'], 501);
            expect(ext['clientid'], startsWith('webim_'));
            if (group) expect(ext['webchat'], 1);
            return {'id': 504};
          });
      final refs = group
          ? (await api.queryGroupMessageDetails('2', maxMid: '504')).replies
          : await api.queryDirectMessageReplies('2', maxId: '504');
      expect(refs['502']?.text, 'Hello');
      expect(refs['503']?.id, '501');
      final id = await api.sendStructuredReply(
          group: group, chatId: '2', text: ' Answer ', replyMessageId: '501');
      expect(id, '504');
    });

    testWidgets('$kind keeps the composer clean and sends a reply',
        (tester) async {
      final fixture = ChatFixture()..writeResult = {'id': 502};
      final rows = <Map<String, dynamic>>[];
      await fixture.open(tester, original, group: group, additionalRows: rows);
      await tester.longPress(find.byKey(const Key('chat-bubble-501')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(group ? '回复' : 'Reply'));
      await tester.pumpAndSettle();
      final preview = find.byKey(const Key('chat-reply-preview'));
      expect(preview, findsOneWidget);
      final input = find.byType(TextField);
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await tester.enterText(input, 'Answer');
      await tester.pump();
      rows.add({...answer, 'sender_id': '1'});
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.pumpAndSettle();
      expect(fixture.plainTexts, isEmpty);
      final (endpoint, fields) = fixture.writes.single;
      expect(endpoint, path);
      expect(fields[body], 'Answer');
      expect(jsonDecode(fields[metadata]!)['source_msg_id'], 501);
      expect(preview, findsNothing);
      expect(pill502, findsOneWidget);
    });

    testWidgets('$kind resolves both pill formats and highlights the source',
        (tester) async {
      await ChatFixture().open(tester, original, group: group, additionalRows: [
        for (final id in ['502', '503'])
          {...original, 'id': id, 'text': 'Answer'}
      ], webImRows: [
        full,
        partial
      ]);
      for (final id in ['502', '503']) {
        final pill = find.byKey(Key('chat-reply-pill-$id'));
        expect(find.descendant(of: pill, matching: find.text('Alice: Hello')),
            findsOneWidget);
        expect(
            tester.getTopLeft(pill).dy,
            greaterThanOrEqualTo(
                tester.getBottomLeft(find.byKey(Key('chat-bubble-$id'))).dy));
      }
      final highlight = find.byKey(const ValueKey('chat-highlight-501'));
      BoxDecoration decoration() =>
          tester.widget<AnimatedContainer>(highlight).foregroundDecoration!
              as BoxDecoration;
      final initial = decoration();
      await tester.tap(find.byKey(const Key('chat-reply-pill-503')));
      await tester.pumpAndSettle();
      expect(decoration().border, isNot(initial.border));
      expect(decoration().borderRadius, initial.borderRadius);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(decoration(), initial);
    });
  }
}
