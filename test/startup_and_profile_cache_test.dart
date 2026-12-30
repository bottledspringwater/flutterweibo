import 'dart:io';
import 'package:clock/clock.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/main.dart' show BoardCatalogCache;
import 'package:flutterweibo/messages/notifications/weibo_notification_settings.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/profile/subscription_feed.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(ProfileMemoryCache.clear);
  tearDown(SpecialFollowCache.clear);

  test('board catalog survives restart per viewer for exactly seven days',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('boards-');
    final store = AppPreferencesStore.instance;
    addTearDown(() async {
      store.resetForTest();
      await dir.delete(recursive: true);
    });
    store.configureForTest(directory: () async => dir);
    final at = DateTime.utc(2026);
    var now = at;
    await withClock(Clock(() => now), () async {
      await BoardCatalogCache.write('1', at, [
        HomeBoard(
            'desktop-group:21123', 'Group', HomeSource.desktopGroup, '21123'),
      ]);
      store.configureForTest(directory: () async => dir);
      now = at.add(const Duration(hours: 167));
      expect((await BoardCatalogCache.read('1'))?.boards.single.key,
          'desktop-group:21123');
      expect(await BoardCatalogCache.read('2'), isNull);
      now = at.add(const Duration(days: 7));
      expect(await BoardCatalogCache.read('1'), isNull);
      await BoardCatalogCache.clear('1');
      expect(await BoardCatalogCache.read('1'), isNull);
    });
  });

  test('notification cache honors 72h across restart and force bypasses it',
      () async {
    var now = DateTime.utc(2026);
    String? saved;
    var reads = 0;
    WeiboNotificationSettings create() => WeiboNotificationSettings(
        owner: () => ('1', 1, 1),
        now: () => now,
        readCache: (_) async => saved,
        writeCache: (_, value) async => saved = value,
        getJson: (uri) async {
          reads++;
          return uri.path == '/ajax/statuses/config'
              ? {'ok': 1, 'data': '1'}
              : {
                  'ok': 1,
                  'settings': {'in_like': 2}
                };
        });
    final first = create();
    await first.refresh();
    first.dispose();
    final count = reads;
    expect(count, greaterThan(0));
    now = now.add(const Duration(hours: 71));
    final next = create();
    addTearDown(next.dispose);
    await next.refresh();
    expect(reads, count);
    now = now.add(const Duration(hours: 1));
    await next.refresh();
    expect(reads, count * 2);
    await next.refresh(force: true);
    expect(reads, count * 3);
  });

  test('profile header, detail and first posts share only a fresh scoped entry',
      () async {
    var now = DateTime.utc(2026);
    var calls = 0;
    Future<void> open(String? viewer, [String uid = '2']) async {
      final api = ProfileApi(
          viewerUid: viewer,
          getJson: (uri) async {
            calls++;
            return {
              'ok': 1,
              'data': {
                'userInfo': {'id': uid, 'screen_name': 'Author'},
                'user': {'id': uid},
                'cards': <Object>[],
              }
            };
          });
      await api.fetch(uid);
      await api.fetchDesktop(uid);
      await api.fetchDesktopDetail(uid);
      await api.posts(uid, 'posts', null);
    }

    await withClock(Clock(() => now), () async {
      await open('1');
      expect(calls, 4);
      now = now.add(const Duration(seconds: 179));
      await open('1');
      expect(calls, 4);
      await open('3');
      expect(calls, 8);
      now = now.add(const Duration(seconds: 1));
      await open('1');
      expect(calls, 12);
      ProfileMemoryCache.invalidate('1', '2');
      await open('1');
      expect(calls, 16);
      await open(null);
      await open(null);
      expect(calls, 24);
      ProfileMemoryCache.clear();
      for (var i = 1; i <= 30; i++) {
        await open('1', '$i');
      }
      final before = calls;
      await open('1', '1');
      await open('1', '31');
      await open('1', '1');
      await open('1', '2');
      expect(calls, before + 8);
    });
  });

  test('concurrent special checks share one read per account and retry errors',
      () async {
    var calls = 0;
    final uri = Uri.https('weibo.com', '/ajax/profile/detail', {'uid': '8'});
    Future<Map<String, dynamic>> get(Uri uri) async {
      calls++;
      await Future<void>.delayed(Duration.zero);
      if (calls == 1) throw StateError('failed');
      return {
        'ok': 1,
        'data': {'special_follow': true}
      };
    }

    Future<Map<String, dynamic>> read(String owner) =>
        SpecialFollowCache.read(owner, uri, get);
    await Future.wait([
      expectLater(read('11'), throwsStateError),
      expectLater(read('11'), throwsStateError),
    ]);
    expect(calls, 1);
    await Future.wait([read('11'), read('11'), read('12')]);
    expect(calls, 3);
    await read('11');
    expect(calls, 3);
  });

  test('special membership resolves once per account and expires after 24h',
      () async {
    var now = DateTime.utc(2026);
    var groups = 0, details = 0;
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/feed/allGroups') {
        return {
          'ok': 1,
          'groups': [
            {
              'group': [
                {'title': '特别关注', 'gid': '20123'}
              ]
            }
          ]
        };
      }
      if (uri.path == '/ajax/profile/getGroupMembers') {
        groups++;
        expect(uri.queryParameters['list_id'], '20123');
        return {
          'ok': 1,
          'data': {
            'users': [
              {'idstr': '2'}
            ],
            'total_number': 1
          }
        };
      }
      details++;
      return {
        'ok': 1,
        'data': {'special_follow': false}
      };
    }

    Future<void> directory() async {
      await SpecialFollowCache.read(
          '1', Uri.https('weibo.com', '/ajax/feed/allGroups'), get);
    }

    Future<bool> check(String viewer, String uid) async {
      final result = await SpecialFollowCache.read(viewer,
          Uri.https('weibo.com', '/ajax/profile/detail', {'uid': uid}), get);
      return result['data']['special_follow'] as bool;
    }

    await withClock(Clock(() => now), () async {
      await directory();
      expect(
          await Future.wait([check('1', '2'), check('1', '3')]), [true, false]);
      now = now.add(const Duration(hours: 23));
      await directory();
      expect(await check('1', '2'), isTrue);
      expect(groups, 1);
      expect(details, 0);
      expect(await check('4', '2'), isFalse);
      expect(await check('4', '2'), isFalse);
      expect(details, 1);
      now = now.add(const Duration(hours: 1));
      expect(await check('1', '2'), isTrue);
      expect(groups, 2);
      SpecialFollowCache.invalidate('1');
      await directory();
      expect(await check('1', '2'), isTrue);
      expect(groups, 3);
    });
  });
}
