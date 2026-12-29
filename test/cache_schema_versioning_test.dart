import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/notifications/notification_store_codec.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<List<ChatMessage>> _history(List<Map<String, dynamic>> msgs) =>
    ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': {'msgs': msgs},
      },
    ).history((
      id: '90',
      group: true,
      request: false,
      title: '',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null,
    ));

ChatMessage _plain(String text) => chatMessageFromCache({
      'id': '1',
      'sender': 'a',
      'text': text,
      'mine': false,
      'showAvatar': true,
      'isNotice': false,
      'deleted': false,
      'links': const [],
    });

void main() {
  test('v2 cache preserves isNotice false for notice-like text', () async {
    final m = (await _history([
      {
        'id': '1',
        'text': '温馨提示：这是用户消息',
        'source_msg': {'id': '9', 'text': 'x'}
      }
    ]))
        .single;
    expect(m.isNotice, isFalse);
    final cached = chatMessageToCache(m);
    expect(cached['schemaVersion'], chatCacheSchemaVersion);
    expect(cached['noticeStamp'], isA<int>());
    expect(cached['links'], isEmpty);
    expect(chatMessageFromCache(cached).isNotice, isFalse);
  });

  test('legacy rows and unstamped mutations upgrade via inference', () {
    final cached = chatMessageToCache(_plain('hello'));
    expect(
        chatMessageFromCache({...cached, 'text': '对方撤回了一条消息'}).isNotice,
        isTrue);
    final legacy = {...cached}
      ..remove('schemaVersion')
      ..remove('noticeStamp')
      ..['text'] = '风险提示：谨防诈骗';
    expect(chatMessageFromCache(legacy).isNotice, isTrue);
  });

  test('reply and reaction messages stay ordinary bubbles across cache',
      () async {
    final messages = await _history([
      {
        'id': '1',
        'text': '温馨提示：回复',
        'source_msg': {'id': '9', 'text': 'x'}
      },
      {
        'id': '2',
        'text': '温馨提示：反应',
        'attitude_info': {
          'attitudes': [
            {'name': '赞', 'count': 1, 'selected': 0}
          ]
        }
      },
    ]);
    for (final m in messages) {
      expect(m.isNotice, isFalse);
      expect(
          chatMessageFromCache(
                  jsonDecode(jsonEncode(chatMessageToCache(m)))
                      as Map<String, dynamic>)
              .isNotice,
          isFalse);
    }
  });

  test('notification preferences v1 upgrade and corrupt fields', () {
    final base = {'epoch': 'e1', 'base': 5, 'enabled': true};
    final v1 = NotificationPreferences.fromJson(base);
    expect(v1.toJson()['v'], NotificationPreferences.schemaVersion);
    final again = NotificationPreferences.fromJson(v1.toJson());
    expect(again.epoch, 'e1');
    expect(again.idBase, 5);
    final bad = NotificationPreferences.fromJson({
      ...base,
      'rawDirect': -3,
      'rawGroups': 'x',
      'inboxAtMs': -1,
      'kinds': 'nope',
      'mutedSig': 7,
      'language': 3,
      'foreground': 'z',
    });
    expect(bad.lastRawDirect, isNull);
    expect(bad.lastRawGroups, isNull);
    expect(bad.lastInboxReadAtMs, 0);
    expect(bad.kinds, isEmpty);
    expect(bad.lastMutedSignature, isNull);
    expect(bad.language, 'system');
    expect(bad.foregroundUntil, 0);
    expect(() => NotificationPreferences.fromJson({'epoch': 1}),
        throwsFormatException);
  });

  for (final bad in ['not-json', '{"epoch":""}', '[1]']) {
    test('corrupt config row "$bad" recovers without throwing', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      addTearDown(db.close);
      await db.execute(
          'CREATE TABLE config(id INTEGER PRIMARY KEY,json TEXT NOT NULL,lease TEXT,expires INTEGER NOT NULL DEFAULT 0)');
      await db.insert(
          'config', {'id': 1, 'json': bad, 'lease': 'old', 'expires': 99});
      final row = await readNotificationConfigRow(db);
      expect(row.preferences.epoch, isNotEmpty);
      expect(row.lease, isNull);
      expect(row.expires, 0);
      final again = await readNotificationPreferences(db);
      expect(again.epoch, row.preferences.epoch);
      expect(again.idBase, row.preferences.idBase);
    });
  }
}
