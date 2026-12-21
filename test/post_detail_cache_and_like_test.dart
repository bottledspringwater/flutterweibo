import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_actions_settings.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';

Map<String, dynamic> _row({List<Object>? pics}) => {
      'idstr': '77',
      'text': 'body',
      'can_repost': true,
      'user': {'idstr': '5', 'screen_name': 'A'},
      if (pics != null) 'pic_ids': pics,
      if (pics != null)
        'pics': [
          for (final pid in pics)
            {
              'pid': pid,
              'type': 'livephoto',
              'url': 'https://wx1.sinaimg.cn/large/$pid.jpg',
            }
        ],
    };

void main() {
  for (final limited in [false, true]) {
    test('mobile detail survives desktop enrichment failure (limited=$limited)',
        () async {
      var desktop = 0;
      final api = PostDetailApi(
          canReadDesktopMedia: () => true,
          getJson: (uri) async {
            if (uri.host == 'weibo.com') {
              desktop++;
              throw FeedException('desktop',
                  needsSession: !limited, rateLimited: limited);
            }
            return {
              'ok': 1,
              'data': {
                ..._row(pics: ['p0']),
                'liked': true,
                'favorited': true
              }
            };
          });
      expect((await api.fetchPost('77')).post.id, '77');
      expect(desktop, 1);
      if (!limited) {
        expect((await api.fetchLikeStatus('77')).liked, isTrue);
        expect(await api.fetchFavoriteStatus('77'), isTrue);
      }
    });
  }

  setUp(() => PostDetailCache.shared.clear());

  test('ordinary unfavorited post never hits desktop statuses/show', () async {
    final hosts = <String>[];
    final api = PostDetailApi(
      canReadDesktopMedia: () => true,
      getJson: (uri) async {
        hosts.add(uri.host);
        return {'ok': 1, 'data': _row()};
      },
    );
    final detail = await api.fetchPost('77');
    expect(detail.liked, isNull);
    expect(hosts, ['m.weibo.cn']);
  });

  test('posts that may have more media still supplement from desktop',
      () async {
    final hosts = <String>[];
    final api = PostDetailApi(
      canReadDesktopMedia: () => true,
      getJson: (uri) async {
        hosts.add(uri.host);
        return uri.host == 'weibo.com'
            ? {'ok': 1, ...(_row())}
            : {
                'ok': 1,
                'data': _row(pics: ['p0'])
              };
      },
    );
    await api.fetchPost('77');
    expect(hosts, contains('weibo.com'));
  });

  test('cache is account scoped, expires after 3 minutes, and invalidates', () {
    final cache = PostDetailCache.shared;
    const post = WeiboPost(id: '1', author: 'a', text: 't');
    final start = DateTime(2026, 1, 1);
    withClock(Clock.fixed(start), () {
      cache.putDetail('u1', '1', const PostDetail(post), cache.epoch('1'));
      expect(cache.detail('u1', '1'), isNotNull);
      expect(cache.detail('u2', '1'), isNull);
    });
    withClock(Clock.fixed(start.add(const Duration(minutes: 2, seconds: 59))),
        () => expect(cache.detail('u1', '1'), isNotNull));
    withClock(Clock.fixed(start.add(const Duration(minutes: 3))),
        () => expect(cache.detail('u1', '1'), isNull));
    final token = cache.epoch('1');
    cache.invalidatePost('1');
    cache.putDetail('u1', '1', const PostDetail(post), token); // stale fetch
    expect(cache.detail('u1', '1'), isNull);
  });

  test('cache is a bounded LRU', () {
    final cache = PostDetailCache(maxEntries: 2);
    const post = WeiboPost(id: '1', author: 'a', text: 't');
    for (final id in ['1', '2']) {
      cache.putDetail('u', id, const PostDetail(post), cache.epoch(id));
    }
    cache.detail('u', '1');
    cache.putDetail('u', '3', const PostDetail(post), cache.epoch('3'));
    expect(cache.detail('u', '2'), isNull);
    expect(cache.detail('u', '1'), isNotNull);
  });

  testWidgets('re-entering PostDetailPage reuses cache; refresh bypasses it',
      (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('weibo-detail-cache-');
      final store = ReadingStore(directory: () async => dir)..owner.value = '9';
      addTearDown(() async {
        await store.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final paths = <String>[];
      PostDetailApi api() => PostDetailApi(getJson: (uri) async {
            paths.add(uri.path);
            if (uri.path == '/statuses/show') {
              return {'ok': 1, 'data': _row()};
            }
            return {
              'ok': 1,
              'data': {
                'max_id': 0,
                'data': [
                  {
                    'idstr': 'c1',
                    'text': '缓存评论',
                    'created_at': 'Mon Dec 08 10:00:00 +0800 2026',
                    'user': {'idstr': '3', 'screen_name': 'B'},
                  }
                ],
              },
            };
          });
      Widget harness() => ReadingScope(
            store: store,
            child: MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: PostDetailPage(
                  initial: const WeiboPost(id: '77', author: 'A', text: 'x'),
                  api: api()),
            ),
          );
      Future<void> settle() async {
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      }

      await tester.pumpWidget(harness());
      await settle();
      expect(paths, contains('/statuses/show'));
      expect(find.text('缓存评论'), findsOneWidget);
      final first = paths.length;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(harness());
      await settle();
      expect(paths.length, first, reason: 'cache hit makes 0 requests');
      expect(find.text('缓存评论'), findsOneWidget);

      PostDetailCache.shared.invalidatePost('77');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(harness());
      await settle();
      expect(paths.length, greaterThan(first));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets('first like with unknown state sends one write and no probe',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    await FeedActionsSettings.setLongPressActions(false);
    final reads = <Uri>[];
    final writes = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        SystemChannels.platform, (_) async => null);
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final actions = PostActionsApi(
      getJson: (uri) async {
        reads.add(uri);
        return {
          'ok': 1,
          'data': {'login': true, 'st': 'tok'},
        };
      },
      postForm: (uri, _) async {
        writes.add(uri.path);
        return {'ok': 1};
      },
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: PostActions(
        api: actions,
        child: Scaffold(
          body: PostCard(
            post: const WeiboPost(id: '88', author: 'A', text: 'b'),
            showMetrics: true,
            getJson: (uri) async {
              reads.add(uri);
              return {'ok': 1, 'data': {}};
            },
          ),
        ),
      ),
    ));
    reads.clear();
    await tester.tap(find.byKey(const Key('action-like')));
    await tester.pumpAndSettle();
    expect(writes, ['/api/attitudes/create']);
    expect(reads.where((u) => u.path.contains('statuses/show')), isEmpty);
  });
}
