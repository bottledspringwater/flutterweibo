import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/follow_groups.dart';
import 'package:flutterweibo/profile/new_followers_seen_store.dart';
import 'package:flutterweibo/profile/subscription_feed.dart';
import 'package:flutterweibo/profile/subscriptions_api.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/search/advanced_search.dart';
import 'package:flutterweibo/search/hot_search_api.dart';
import 'package:flutterweibo/search/hot_search_feed.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';
import 'package:flutterweibo/supertopics/supertopic_cache.dart';
import 'package:material_ui/material_ui.dart';

WeiboPost _post(int id) => WeiboPost(
    id: '$id',
    author: 'A',
    text: '$id',
    createdAt: DateTime.utc(2026, 1, 1).add(Duration(minutes: id)));

FeedPage _page(List<WeiboPost> posts, [String? cursor]) => FeedPage(
    posts: posts, next: cursor == null ? null : FeedCursor({'page': cursor}));

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('[P1 #43] advanced search keeps the tab axis', () {
    test('implied tab params apply only while the axis is default', () {
      const timeOnly =
          AdvancedSearchFilter(timePreset: AdvancedSearchTimePreset.hour24);
      final now = DateTime(2026, 3, 1, 12);
      expect(
          timeOnly.toQueryParameters('q', now: now, kind: SearchKind.hot)
            ..remove('timescope'),
          {'q': 'q', 'Refer': 'g', 'xsort': 'hot', 'suball': '1'});
      expect(
          timeOnly.toQueryParameters('q', now: now, kind: SearchKind.following)
            ..remove('timescope'),
          {'q': 'q', 'Refer': 'g', 'atten': '1', 'suball': '1'});
      expect(
          timeOnly.toQueryParameters('q', now: now, kind: SearchKind.images)
            ..remove('timescope'),
          {'q': 'q', 'Refer': 'g', 'typeall': '1', 'haspic': '1'});
      expect(
          timeOnly.toQueryParameters('q', now: now, kind: SearchKind.videos)
            ..remove('timescope'),
          {'q': 'q', 'Refer': 'g', 'typeall': '1', 'hasvideo': '1'});
      // Explicit filter axes win over the tab.
      expect(
          const AdvancedSearchFilter(
                  type: AdvancedSearchType.original,
                  media: AdvancedSearchMedia.link)
              .toQueryParameters('q', kind: SearchKind.images),
          {'q': 'q', 'Refer': 'g', 'scope': 'ori', 'haslink': '1'});
      // Default kind keeps the historical output.
      expect(const AdvancedSearchFilter().toQueryParameters('q'),
          {'q': 'q', 'Refer': 'g', 'typeall': '1', 'suball': '1'});
    });

    test('desktop search request carries the selected tab', () async {
      final requests = <Uri>[];
      final api = SearchApi(
          getJson: (_) async => {'ok': 1},
          getSearchHtml: (uri) async {
            requests.add(uri);
            return '<html></html>';
          });
      try {
        await api.search('猫', SearchKind.videos,
            advancedFilter: const AdvancedSearchFilter(
                timePreset: AdvancedSearchTimePreset.day7));
      } catch (_) {
        // An empty document may not parse; only the request matters here.
      }
      expect(requests.single.queryParameters['hasvideo'], '1');
      expect(requests.single.queryParameters.containsKey('suball'), isFalse);
    });
  });

  group('[P1 #42] subscription feed', () {
    test('rate limit halts the remaining sources', () async {
      final calls = <String>[];
      final controller = SubscriptionFeedController(
          pageSize: 5,
          loadUser: (uid, _) async {
            calls.add(uid);
            if (uid == '1') {
              throw const FeedException('limited', rateLimited: true);
            }
            return _page([_post(int.parse(uid))]);
          },
          loadSpecial: (_) async => _page([]));
      addTearDown(controller.dispose);
      controller.configure(['1', '2', '3', '4', '5'], includeSpecial: false);
      await controller.refresh();
      expect(controller.error?.rateLimited, isTrue);
      expect(calls, isNot(contains('3')));
      expect(calls, isNot(contains('4')));
      expect(calls, isNot(contains('5')));
    });

    test('rate limit is preferred over an earlier generic failure', () async {
      final controller = SubscriptionFeedController(
          loadUser: (uid, _) async {
            if (uid == '1') throw const FeedException('generic');
            throw const FeedException('limited', rateLimited: true);
          },
          loadSpecial: (_) async => _page([]));
      addTearDown(controller.dispose);
      controller.configure(['1', '2'], includeSpecial: false);
      await controller.refresh();
      expect(controller.error?.rateLimited, isTrue);
    });

    test('a load that emits nothing does not count as a page', () async {
      final controller = SubscriptionFeedController(
          loadUser: (_, __) async => _page([]),
          loadSpecial: (_) async => _page([]));
      addTearDown(controller.dispose);
      controller.configure(['1'], includeSpecial: true);
      await controller.refresh();
      expect(controller.posts, isEmpty);
      expect(controller.pages, 0);
    });

    test('special posts isolate one unreadable author', () async {
      final api = SubscriptionsApi(
          uid: '1',
          post: (_, __) async => fail('no writes'),
          getJson: (uri) async {
            if (uri.path == '/ajax/statuses/config') {
              return {'ok': 1, 'data': '1'};
            }
            if (uri.path == '/api/config/list') {
              return {
                'ok': 1,
                'data': {
                  'groups': [
                    {'name': '特别关注', 'gid': '987654'}
                  ]
                }
              };
            }
            if (uri.path == '/ajax/profile/info') {
              final target = uri.queryParameters['uid']!;
              if (target == '2') throw const FeedException('broken');
              return {
                'ok': 1,
                'data': {
                  'user': {'idstr': target, 'special_follow': true}
                }
              };
            }
            return {
              'ok': 1,
              'data': {
                'statuses': [
                  {
                    'idstr': '100',
                    'text_raw': 'kept',
                    'user': {'idstr': '3', 'screen_name': 'ok'}
                  },
                  {
                    'idstr': '90',
                    'text_raw': 'hidden',
                    'user': {'idstr': '2', 'screen_name': 'broken'}
                  },
                ],
                'max_id': '60'
              }
            };
          });
      final result = await api.specialPosts(null);
      expect(result.posts.map((p) => p.id), ['100']);
    });

    test('special posts abort on a rate-limited author', () async {
      final api = SubscriptionsApi(
          uid: '1',
          post: (_, __) async => fail('no writes'),
          getJson: (uri) async {
            if (uri.path == '/ajax/statuses/config') {
              return {'ok': 1, 'data': '1'};
            }
            if (uri.path == '/api/config/list') {
              return {
                'ok': 1,
                'data': {
                  'groups': [
                    {'name': '特别关注', 'gid': '987654'}
                  ]
                }
              };
            }
            if (uri.path == '/ajax/profile/info') {
              throw const FeedException('limited', rateLimited: true);
            }
            return {
              'ok': 1,
              'data': {
                'statuses': [
                  {
                    'idstr': '100',
                    'text_raw': 'x',
                    'user': {'idstr': '3', 'screen_name': 'a'}
                  },
                ],
                'max_id': '60'
              }
            };
          });
      await expectLater(
          api.specialPosts(null),
          throwsA(isA<FeedException>()
              .having((e) => e.rateLimited, 'rateLimited', isTrue)));
    });
  });

  group('[P1 #39/#40] follow group batch writes', () {
    test(
        'partial batch failure reports committed UIDs and still resyncs '
        'with a full refresh when no directory is loaded', () async {
      final getCalls = <String>[];
      var posts = 0, changed = 0;
      final groups = FollowGroups(
        owner: () => ('123', 1, 1),
        hasDesktopCredential: () => true,
        storage: const FlutterSecureStorage(),
        onGroupsChanged: () => changed++,
        getJson: (uri) async {
          getCalls.add(uri.path);
          switch (uri.path) {
            case '/ajax/statuses/config':
              return {'ok': 1, 'data': '123'};
            case '/ajax/feed/allGroups':
              return {
                'ok': 1,
                'groups': [
                  {
                    'title': '默认分组',
                    'group': [
                      {'gid': '211', 'title': '互相关注'},
                    ],
                  },
                  {
                    'title': '我的分组',
                    'group': [
                      {'gid': '2301', 'title': '摄影', 'idstr': '301'},
                    ],
                  },
                ],
              };
            case '/ajax/profile/getGroups':
              return {
                'ok': 1,
                'data': {
                  'lists': [
                    {'idstr': '301', 'name': '摄影', 'mode': 'private'},
                  ],
                },
              };
          }
          return {'ok': 0};
        },
        guardedPostJson: (uri, fields, beforeSend) async {
          beforeSend();
          posts++;
          return {
            'ok': 1,
            'data': {'result': posts == 1},
          };
        },
      );
      addTearDown(groups.dispose);
      final uids = [for (var i = 1001; i <= 1025; i++) '$i'];
      Object? caught;
      try {
        await groups.addMembersToGroup(('123', 1, 1), '301', uids);
      } catch (error) {
        caught = error;
      }
      expect(caught, isA<FollowGroupBatchPartialFailure>());
      final partial = caught! as FollowGroupBatchPartialFailure;
      expect(partial.committedUids, uids.take(20).toList());
      expect(posts, 2);
      expect(changed, 1);
      // No directory was loaded: the mutation triggered a full refresh rather
      // than persisting a synthesized, default-less list.
      expect(getCalls, contains('/ajax/feed/allGroups'));
    });

    test('first chunk failure rethrows the original error untouched',
        () async {
      var changed = 0;
      final groups = FollowGroups(
        owner: () => ('123', 1, 1),
        hasDesktopCredential: () => true,
        storage: const FlutterSecureStorage(),
        onGroupsChanged: () => changed++,
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '123'}
            : {'ok': 0},
        guardedPostJson: (uri, fields, beforeSend) async => {
          'ok': 1,
          'data': {'result': false},
        },
      );
      addTearDown(groups.dispose);
      Object? caught;
      try {
        await groups.addMembersToGroup(('123', 1, 1), '301', ['1001']);
      } catch (error) {
        caught = error;
      }
      expect(caught, isA<FeedException>());
      expect(caught, isNot(isA<FollowGroupBatchPartialFailure>()));
      expect(changed, 0);
    });
  });

  group('[P1 #48] new followers seen session', () {
    test('a slower initial load never overwrites a newer observation',
        () async {
      FlutterSecureStorage.setMockInitialValues({
        'weibo.new_followers_seen.v1.7': jsonEncode({
          'seenUnreadCount': 5,
          'latestSeenFollowerIds': ['1'],
          'updatedAt': DateTime.utc(2026).toIso8601String(),
        }),
      });
      final store =
          NewFollowersSeenStore(storage: const FlutterSecureStorage());
      final session = NewFollowersSeenSession(store, '7', isCurrent: () => true);
      final ready = session.ready; // starts the durable read
      session.observeCount(3);
      session.markViewed(['9'], requestedUnreadCount: 3);
      await ready;
      // The newer in-memory head ('9') must survive the stale stored head.
      expect(session.observeFirstPage(['9', '1']), isFalse);
      expect(session.visibleCount, 0);
    });
  });

  group('[P1 #49] super topic cache generation', () {
    test('writes captured at a stale generation are dropped', () async {
      final dir = await Directory.systemTemp.createTemp('audit-v123-topic-');
      try {
        final store = ReadingStore(directory: () async => dir)
          ..owner.value = '7';
        await store.initializeStorage();
        final cache = SuperTopicCache(store);
        const page = SuperTopicPage(
            topic: SuperTopicSummary(id: '100808abc', name: '主题'),
            feed: FeedPage(
                posts: [WeiboPost(id: '1', author: '作者', text: '正文')]));
        await cache.saveAt('7', '100808abc', page,
            expectedGeneration: store.generation + 1);
        expect(await cache.load('7', '100808abc'), isNull);
        await cache.saveAt('7', '100808abc', page,
            expectedGeneration: store.generation);
        expect((await cache.load('7', '100808abc'))!.feed.posts.single.text,
            '正文');
        store.dispose();
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('[P1 #44] hot search feed', () {
    Widget app(HotSearchApi api) => MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(body: HotSearchFeed(api: api, onSearch: (_) {})),
        );

    Map<String, dynamic> rows(String word) => {
          'ok': 1,
          'data': {
            'realtime': [
              {'word': word, 'rank': 0},
            ],
          },
        };

    testWidgets('a stale response from a replaced API is discarded',
        (tester) async {
      final pending = Completer<Map<String, dynamic>>();
      final first = HotSearchApi((_) => pending.future);
      final second = HotSearchApi((_) async => rows('新的热搜'));
      await tester.pumpWidget(app(first));
      await tester.pumpWidget(app(second));
      await tester.pump();
      await tester.pump();
      pending.complete(rows('旧的热搜'));
      await tester.pump();
      await tester.pump();
      expect(find.text('新的热搜'), findsOneWidget);
      expect(find.text('旧的热搜'), findsNothing);
    });
  });
}
