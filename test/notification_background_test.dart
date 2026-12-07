import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutterweibo/session/cookie_backup.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/notification_unread_reader.dart';

class _Backup implements CookieBackup {
  bool locked = false;
  int writes = 0, clears = 0;
  List<Cookie> cookies = [
    Cookie(
        name: 'SUB',
        value: 'credential',
        domain: '.weibo.cn',
        path: '/',
        isSecure: true)
  ];
  @override
  Future<List<Cookie>> read() async {
    if (locked) throw StateError('locked');
    return cookies;
  }

  @override
  Future<void> write(List<Cookie> value) async {
    writes++;
  }

  @override
  Future<void> clear() async {
    clears++;
  }
}

void main() {
  test(
      'headless reader uses frozen secure cookies for only unread and never writes or clears them',
      () async {
    final backup = _Backup(), seen = <Uri>[];
    final identity = NotificationIdentity(
        uid: '1',
        fingerprint: sha256.convert(utf8.encode('credential')).toString(),
        userAgent: 'saved agent');
    final reader = NotificationUnreadReader(
        backup: backup,
        request: (uri, snapshot) async {
          seen.add(uri);
          expect(snapshot.cookieHeader, 'SUB=credential');
          expect(snapshot.userAgent, 'saved agent');
          return {
            'ok': 1,
            'data': {'uid': '1', 'cmt': 2}
          };
        });
    addTearDown(reader.close);
    expect((await reader.read(identity)).comments, 2);
    expect(seen.single.path, '/api/remind/unread');
    expect(backup.writes, 0);
    expect(backup.clears, 0);
    backup.cookies = [
      Cookie(name: 'SUB', value: 'changed', domain: '.weibo.cn', path: '/')
    ];
    await expectLater(reader.read(identity), throwsA(isA<FeedException>()));
    expect(seen, hasLength(1));
  });
  test(
      'locked credentials and an unexpected returned uid cannot become notification counts',
      () async {
    final backup = _Backup();
    final identity = NotificationIdentity(
        uid: '1',
        fingerprint: sha256.convert(utf8.encode('credential')).toString(),
        userAgent: 'agent');
    final reader = NotificationUnreadReader(
        backup: backup,
        request: (_, __) async => {
              'ok': 1,
              'data': {'uid': '2', 'cmt': 5}
            });
    addTearDown(reader.close);
    await expectLater(reader.read(identity), throwsA(isA<FeedException>()));
    backup.locked = true;
    await expectLater(reader.read(identity), throwsA(anything));
    expect(backup.clears, 0);
    expect(backup.writes, 0);
  });
}
