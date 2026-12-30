import 'dart:convert';
import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutterweibo/session/cookie_backup.dart';
import 'package:flutterweibo/messages/unread_counts.dart';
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
      'onlyMissingDirect distinguishes zero from unknown and force bypasses it',
      () async {
    var calls = 0;
    Future<Map<String, dynamic>> inbox(Uri _) async {
      calls++;
      return {'ok': 1, 'data': []};
    }

    const kinds = {NotificationKind.direct};
    await NotificationUnreadReader.supplementInbox(
        const UnreadCounts(direct: 0), kinds, inbox,
        onlyMissingDirect: true);
    expect(calls, 0);
    await NotificationUnreadReader.supplementInbox(
        const UnreadCounts(), kinds, inbox,
        onlyMissingDirect: true);
    expect(calls, 1);
    await NotificationUnreadReader.supplementInbox(
        const UnreadCounts(direct: 0), kinds, inbox,
        onlyMissingDirect: true,
        forceInbox: true,
        baseline: const NotificationInboxBaseline(lastInboxReadAtMs: 1));
    expect(calls, 2);
  });

  test('group-only baseline cannot substitute for a missing DM count',
      () async {
    final start = DateTime.utc(2026);
    final result = await NotificationUnreadReader.supplementInbox(
        const UnreadCounts(), {NotificationKind.direct}, (_) async {
      return {
        'ok': 1,
        'data': [
          {'scheme': '/message/chat?uid=2', 'unread': 4}
        ]
      };
    },
        baseline: NotificationInboxBaseline(
            mutedSignature: NotificationInboxBaseline.signatureForMutedKeys({}),
            groupsCounter: 1,
            lastInboxReadAtMs: start.millisecondsSinceEpoch),
        now: start.add(const Duration(seconds: 5)));
    expect(result.inboxFetched, isTrue);
    expect(result.direct, 4);
  });

  test('missing DM count reuses only a recent successful inbox read', () async {
    final start = DateTime.utc(2026);
    var calls = 0;
    Future<UnreadCounts> tick(int seconds,
            {bool force = false, int? previous, bool muted = false}) =>
        NotificationUnreadReader.supplementInbox(
            const UnreadCounts(), {NotificationKind.direct}, (_) async {
          calls++;
          return {'ok': 1, 'data': []};
        },
            forceInbox: force,
            mutedConversationKeys: {if (muted) 'dm:99'},
            baseline: NotificationInboxBaseline(
                mutedSignature:
                    NotificationInboxBaseline.signatureForMutedKeys({}),
                lastRawDirect: previous,
                directCounter: 3,
                lastInboxReadAtMs: start.millisecondsSinceEpoch),
            now: start.add(Duration(seconds: seconds)));
    final recent = await tick(59);
    expect((recent.inboxFetched, recent.direct, recent.rawDirect),
        (false, 3, null));
    expect(calls, 0);
    // A forced refresh must not mistake a cached count for a raw server count.
    expect(recent.beforeInboxSupplement().direct, isNull);
    await tick(60);
    await tick(5, force: true);
    await tick(5, previous: 1);
    await tick(5, muted: true);
    await tick(-1);
    expect(calls, 5);
  });

  test('baseline and missing-DM reuse honor the injected clock', () async {
    final start = DateTime.utc(2026);
    var calls = 0;
    Future<Map<String, dynamic>> inbox(Uri _) async {
      calls++;
      return {
        'ok': 1,
        'data': [
          {'scheme': '/message/chat?uid=2', 'unread': 3}
        ]
      };
    }

    Future<UnreadCounts> supplement(NotificationInboxBaseline? baseline) =>
        NotificationUnreadReader.supplementInbox(
            const UnreadCounts(), {NotificationKind.direct}, inbox,
            baseline: baseline);
    final first = await withClock(Clock.fixed(start), () async {
      final counts = await supplement(null);
      return counts.nextInboxBaseline(null)!;
    });
    expect(calls, 1);
    expect(first.lastInboxReadAtMs, start.millisecondsSinceEpoch);
    final recent = await withClock(
        Clock.fixed(start.add(const Duration(seconds: 59))),
        () => supplement(first));
    expect(recent.inboxFetched, isFalse);
    expect(calls, 1);
    await withClock(Clock.fixed(start.add(const Duration(seconds: 60))),
        () => supplement(first));
    expect(calls, 2);
  });

  test('foreground fallback waits five minutes and retries an invalid inbox',
      () async {
    final start = DateTime.utc(2026);
    var calls = 0;
    Future<UnreadCounts> tick(int seconds) =>
        NotificationUnreadReader.supplementInbox(
            const UnreadCounts(), {NotificationKind.groups}, (_) async {
          calls++;
          return {'ok': calls == 1 ? 0 : 1, 'data': []};
        },
            baseline: NotificationInboxBaseline(
                lastInboxReadAtMs: start.millisecondsSinceEpoch),
            now: start.add(Duration(seconds: seconds)),
            groupPollInterval:
                NotificationUnreadReader.foregroundGroupFallbackInterval);
    expect((await tick(299)).inboxFetched, isFalse);
    expect(calls, 0);
    expect((await tick(300)).inboxFetched, isFalse);
    expect((await tick(301)).inboxFetched, isTrue);
    expect(calls, 2);
  });

  for (final (label, dm, age, kinds, fetch) in [
    ('quiet DM', 0, 1, {NotificationKind.direct}, false),
    ('new DM', 2, 1, {NotificationKind.direct}, true),
    ('missing groups before deadline', 0, 14, {NotificationKind.groups}, false),
    ('missing groups at deadline', 0, 15, {NotificationKind.groups}, true),
  ]) {
    test('inbox polling for $label', () async {
      final seen = <Uri>[];
      final reader = NotificationUnreadReader(
          backup: _Backup(),
          request: (uri, _) async {
            seen.add(uri);
            return {
              'ok': 1,
              'data':
                  uri.path == '/api/remind/unread' ? {'uid': '1', 'dm': dm} : []
            };
          });
      addTearDown(reader.close);
      final start = DateTime.utc(2026);
      final result = await reader.read(
          NotificationIdentity(
              uid: '1',
              fingerprint: sha256.convert(utf8.encode('credential')).toString(),
              userAgent: 'agent'),
          enabledKinds: kinds,
          baseline: NotificationInboxBaseline(
              lastRawDirect: 0,
              lastInboxReadAtMs: start.millisecondsSinceEpoch),
          now: start.add(Duration(minutes: age)));
      expect(seen.map((uri) => uri.path),
          ['/api/remind/unread', if (fetch) '/message/msglist']);
      if (fetch) expect(seen.last.query, 'page=1');
      expect((result.inboxFetched, result.rawDirect, result.rawGroups),
          (fetch, dm, null));
    });
  }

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

  test(
      'reader supplements null group count from msglist page 1 when groups enabled and tolerates failure',
      () async {
    final backup = _Backup();
    final seen = <Uri>[];
    final identity = NotificationIdentity(
        uid: '1',
        fingerprint: sha256.convert(utf8.encode('credential')).toString(),
        userAgent: 'saved agent');
    var failMsglist = false;
    var dm = 2;
    final reader = NotificationUnreadReader(
        backup: backup,
        request: (uri, snapshot) async {
          seen.add(uri);
          if (uri.path == '/api/remind/unread') {
            return {
              'ok': 1,
              'data': {'uid': '1', 'cmt': 1, 'dm': dm, 'group': null}
            };
          }
          if (uri.path == '/message/msglist') {
            if (failMsglist) throw const FeedException('network error');
            return {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'scheme': 'https://m.weibo.cn/message/chat?gid=1001',
                    'unread': 4,
                  },
                  {
                    'scheme': 'https://m.weibo.cn/message/chat?gid=1002',
                    'unread': 3,
                  },
                  {
                    'scheme': 'https://m.weibo.cn/message/chat?uid=2001',
                    'unread': 5,
                  },
                ]
              }
            };
          }
          throw StateError('Unexpected $uri');
        });
    addTearDown(reader.close);

    final withGroups = await reader.read(identity,
        enabledKinds: {NotificationKind.groups, NotificationKind.comments});
    expect(withGroups.comments, 1);
    expect(withGroups.direct, 2);
    expect(withGroups.groups, 7);
    expect(seen.map((u) => u.path), ['/api/remind/unread', '/message/msglist']);

    seen.clear();
    dm = 0;
    final direct =
        await reader.read(identity, enabledKinds: {NotificationKind.direct});
    expect((direct.direct, direct.groups), (5, null));
    expect(seen.last.queryParameters['page'], '1');

    seen.clear();
    failMsglist = true;
    final degraded = await reader.read(identity,
        enabledKinds: {NotificationKind.groups, NotificationKind.comments});
    expect(degraded.comments, 1);
    expect(degraded.groups, isNull);
    expect(seen.map((u) => u.path), ['/api/remind/unread', '/message/msglist']);
  });
}
