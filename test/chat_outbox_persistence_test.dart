import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/chat/chat_outbox_store.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';

const ChatConversation chat = (
  id: '22',
  title: 'test',
  avatar: null,
  preview: '',
  group: false,
  request: false,
  unread: 0,
  ext: null,
);
void main() {
  late Directory dir;
  Future<Directory> root() async => dir;
  ChatOutboxStore fresh() => ChatOutboxStore(root, '11', chat);
  Future<ChatOutboxStore> restored() async {
    final box = fresh();
    await box.load();
    return box;
  }

  Future<void> blockIndex() async {
    await Directory('${dir.path}/chat_outbox_v1/11/direct_22.json.tmp')
        .create(recursive: true);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('review-outbox-');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  for (final blocked in [false, true]) {
    test('queue photo, index blocked=$blocked', () async {
      final photo = await File('${dir.path}/input.jpg').writeAsString('photo');
      final box = await restored();
      if (blocked) await blockIndex();
      final staged = await box.stage(
        OriginalPostDraft(text: 'caption', photos: [photo]),
        null,
        null,
        false,
        'offline',
        requirePersistentMedia: true,
      );
      final after = await restored();
      expect(staged, !blocked);
      expect(await photo.readAsString(), 'photo');
      if (blocked) {
        expect(box.items, isEmpty);
        final media =
            Directory('${dir.path}/chat_outbox_v1/11/direct_22_media');
        expect(await media.list().toList(), isEmpty);
      }
      expect(staged && after.items.isEmpty, false);
    });
  }
  test('text stage after load of unreadable index', () async {
    final index = File('${dir.path}/chat_outbox_v1/11/direct_22.json');
    await index.parent.create(recursive: true);
    await index.writeAsString('[');
    final box = await restored();
    final staged = await box.stage(
      const OriginalPostDraft(text: 'text'),
      null,
      null,
      false,
      'offline',
      requirePersistentMedia: true,
    );
    expect(await index.readAsString(), '[');
    expect(box.items, isEmpty);
    expect(staged, false);
  });
  test('old snapshot should not replace newer failed messages', () async {
    final a = await restored(), b = await restored();
    await a.add(ChatFailedMessage(text: 'first'));
    await b.add(ChatFailedMessage(text: 'second'));
    final after = await restored();
    expect(after.items.map((item) => item.text), ['first', 'second']);
    await a.remove(a.items.single);
    await b.updateError(b.items.first, 'late');
    expect((await restored()).items.single.text, 'second');
  });
  for (final blocked in [false, true]) {
    test('manual retry through fake transport, index blocked=$blocked',
        () async {
      final box = await restored();
      await box.add(ChatFailedMessage(text: 'test'));
      if (blocked) await blockIndex();
      var sent = 0;
      final api = ChatApi(
        uid: '11',
        getJson: (_) async => {},
        sendText: (_, __) async {
          sent++;
        },
      );
      await box.resend(box.items.single, api, null, () => true);
      final after = await restored();
      expect(sent, 1);
      expect(after.items, isEmpty);
    });
  }

  test('confirmed removal retains media until index compaction', () async {
    final photo = await File('${dir.path}/input.jpg').writeAsString('photo');
    final box = await restored();
    final item = ChatFailedMessage(text: 'photo', photoPaths: [photo.path]);
    await box.add(item);
    final copy = File(item.photoPaths.single);
    await box.add(ChatFailedMessage(text: 'other'));
    await blockIndex();
    await box.remove(item, delivered: true);
    expect(await copy.exists(), isTrue);
    final reopened = await restored();
    expect(reopened.items.single.text, 'other');
    await Directory('${dir.path}/chat_outbox_v1/11/direct_22.json.tmp')
        .delete();
    await reopened.add(ChatFailedMessage(text: 'new'));
    expect(await copy.exists(), isFalse);
    expect((await restored()).items.map((e) => e.text), ['other', 'new']);
  });
  test('text requires durable storage before draft removal', () async {
    await blockIndex();
    for (final box in [fresh(), ChatOutboxStore(null, '11', chat)]) {
      expect(
          await box.stage(const OriginalPostDraft(text: 'text'), null, null,
              false, 'offline',
              requirePersistentMedia: true),
          isFalse);
      expect(box.items, isEmpty);
    }
  });

  test('two open stores cannot both retry the same delivered message',
      () async {
    final a = await restored();
    await a.add(ChatFailedMessage(text: 'once'));
    final b = await restored();
    final stale = await restored();
    var sends = 0;
    final api = ChatApi(
        uid: '11',
        getJson: (_) async => {},
        sendText: (_, __) async {
          sends++;
        });
    await Future.wait([
      for (final box in [a, b])
        box.resend(box.items.single, api, null, () => true)
    ]);
    await stale.resend(stale.items.single, api, null, () => true);
    expect(sends, 1);
    expect(stale.items, isEmpty);
  });
  test('concurrent additions and removals merge by id', () async {
    final a = await restored(), b = await restored();
    final first = ChatFailedMessage(text: 'first');
    final second = ChatFailedMessage(text: 'second');
    await Future.wait([a.add(first), b.add(second)]);
    expect((await restored()).items.map((e) => e.text),
        unorderedEquals(['first', 'second']));
    await Future.wait([a.remove(first), b.remove(second)]);
    expect((await restored()).items, isEmpty);
  });
}
