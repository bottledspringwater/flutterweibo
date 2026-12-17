import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/article_reader_page.dart';
import 'package:flutterweibo/detail/entry_meta_line.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/account_library_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/top_tab_double_tap_settings.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/session/app_mutation_bus.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/ui/app_refresh_indicator.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

Map<String, dynamic> _comment(String id, {int replies = 0}) => {
      'idstr': id,
      'text': 'First line\nSecond line',
      'created_at': '2026-12-01 12:30:00',
      'source': '来自北京',
      'reply_count': replies,
      'user': {'idstr': '9', 'screen_name': 'Author $id'},
    };

void _expectAligned(WidgetTester tester, Finder row, String id) {
  final like = tester.getRect(find.descendant(
    of: row,
    matching: find.byKey(ValueKey('comment-like-$id')),
  ));
  final meta = tester.getRect(find.descendant(
    of: row,
    matching: find.byWidgetPredicate(
        (w) => w is EntryMetaLine && w.entry.id == id),
  ));
  expect(meta.height, greaterThan(0));
  expect((like.center.dy - meta.center.dy).abs(), lessThan(12));
  expect(like.left, greaterThanOrEqualTo(meta.right - 2));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final bus = AppMutationBus.instance;

  void reset() {
    bus.resetForTest();
    AppPreferencesStore.instance.resetForTest();
    TopTabDoubleTapSettings.resetForTest();
    FlutterSecureStorage.setMockInitialValues({});
  }

  setUp(reset);
  tearDown(reset);

  for (final count in [4, 8]) {
    final inline = count <= 5;
    testWidgets('like aligns with metadata in ${inline ? 'inline' : 'sheet'} thread',
        (tester) async {
      Future<Map<String, dynamic>> get(Uri uri) async {
        switch (uri.path) {
          case '/comments/hotflow':
            return {
              'ok': 1,
              'data': {
                'data': [_comment('10', replies: count)],
                'max': 0,
              },
            };
          case '/comments/hotFlowChild':
            return {
              'ok': 1,
              'total_number': count,
              'data': [for (var i = 0; i < count; i++) _comment('20$i')],
            };
          case '/statuses/show':
            return {
              'ok': 1,
              'data': {
                'idstr': '100',
                'text': 'Original',
                'user': {'idstr': '7', 'screen_name': 'Poster'},
              },
            };
          default:
            return {'ok': 0};
        }
      }

      await tester.pumpWidget(PostActions(
        api: PostActionsApi(getJson: get, postForm: (_, __) async => {'ok': 1}),
        child: _app(PostDetailPage(
          initial: const WeiboPost(id: '100', author: 'Poster', text: 'Original'),
          api: PostDetailApi(getJson: get),
        )),
      ));
      await tester.pumpAndSettle();
      final detail = find.byType(PostDetailPage);
      _expectAligned(tester, detail, '10');
      final expand = find.text(inline ? '查看 4 条回复' : '查看全部 8 条回复');
      await tester.ensureVisible(expand);
      await tester.tap(expand);
      await tester.pumpAndSettle();
      final thread = inline
          ? find.byKey(const ValueKey('inline-replies-10'))
          : find.byType(SubCommentSheet);
      final row = find.descendant(
        of: thread,
        matching: find.byWidgetPredicate(
            (w) => w is ThreadCommentRow && w.entry.id == '200'),
      );
      _expectAligned(tester, row, '200');
    });
  }

  testWidgets('trigger shows the indicator and joins its in-flight refresh',
      (tester) async {
    final done = Completer<void>();
    var calls = 0;
    final controller = AppRefreshController();
    await tester.pumpWidget(_app(Scaffold(
      body: AppRefreshIndicator(
        controller: controller,
        onRefresh: () {
          calls++;
          return done.future;
        },
        child: ListView(),
      ),
    )));
    final first = controller.trigger();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    expect(controller.isRefreshing, isTrue);
    expect(calls, 1);
    var joined = false;
    final others = Future.wait([
      controller.trigger(bypassCooldown: true),
      controller.runRefresh(() async => fail('duplicate refresh')),
    ]).then((_) => joined = true);
    await tester.pump();
    expect(joined, isFalse);
    done.complete();
    await tester.pumpAndSettle();
    await first;
    await others;
    expect(controller.isRefreshing, isFalse);
    expect(calls, 1);
  });

  test('detached controller uses fallback and observes the manual cooldown', () async {
    var now = DateTime.utc(2026);
    await withClock(Clock(() => now), () async {
      var calls = 0;
      final controller = AppRefreshController(fallbackRefresh: () async {
        calls++;
      });
      expect(controller.hasIndicator, isFalse);
      expect(AppRefreshController.manualCooldown, const Duration(milliseconds: 1500));
      await controller.trigger();
      await controller.trigger();
      expect(calls, 1);
      await controller.trigger(bypassCooldown: true);
      expect(calls, 2);
      now = now.add(const Duration(milliseconds: 1499));
      await controller.trigger();
      expect(calls, 2);
      now = now.add(const Duration(milliseconds: 1));
      await controller.trigger();
      expect(calls, 3);
    });
  });

  test('dirty markers respect domain, owner and exclusive since timestamp', () {
    final marked = DateTime.utc(2026);
    withClock(Clock.fixed(marked), () {
      const domain = AppMutationDomain.myPosts;
      bus.markDirty(domain, ownerUid: '12');
      expect(bus.isDirty(domain, ownerUid: '12', since: marked), isFalse);
      expect(bus.isDirty(domain, ownerUid: '12',
          since: marked.subtract(const Duration(microseconds: 1))), isTrue);
      expect(bus.isDirty(domain, ownerUid: '42'), isFalse);
      expect(bus.isDirty(domain), isFalse);
      bus.markDirty(domain);
      expect(bus.isDirty(domain), isTrue);
      expect(bus.isDirty(domain, ownerUid: '42'), isTrue);
      expect(bus.isDirty(AppMutationDomain.myLikes), isFalse);
      bus.clearDirty(domain);
      expect(bus.isDirty(domain), isFalse);
      expect(bus.isDirty(domain, ownerUid: '12'), isTrue);
      bus.clearDirty(domain, ownerUid: '12');
      expect(bus.isDirty(domain, ownerUid: '12'), isFalse);
    });
  });

  test('rate limits escalate per scope, clamp at ten minutes and reset', () {
    var now = DateTime.utc(2026);
    withClock(Clock(() => now), () {
      // Checking isBackedOff after expiry preserves escalation history until
      // recordSuccess or reset clears the scope.
      const minutes = [2, 5, 10, 10];
      for (final expected in minutes) {
        bus.recordRateLimit('feed');
        final end = now.add(Duration(minutes: expected));
        now = end.subtract(const Duration(microseconds: 1));
        expect(bus.isBackedOff('feed'), isTrue);
        expect(bus.isBackedOff('other'), isFalse);
        now = end;
        expect(bus.isBackedOff('feed'), isFalse);
      }
      bus.recordSuccess('feed');
      expect(bus.isBackedOff('feed'), isFalse);
      bus.recordRateLimit('feed');
      now = now.add(const Duration(minutes: 2));
      expect(bus.isBackedOff('feed'), isFalse);

      bus.recordRateLimit('reset');
      bus.markDirty(AppMutationDomain.myPosts, ownerUid: '12');
      bus.reset();
      expect(bus.isBackedOff('reset'), isFalse);
      expect(bus.isDirty(AppMutationDomain.myPosts, ownerUid: '12'), isFalse);
    });
  });

  test('AppRefreshController skips cooldown on failed refreshes and supports reset',
      () async {
    var attempts = 0;
    final controller = AppRefreshController(
      fallbackRefresh: () async {
        attempts++;
        if (attempts == 1) throw StateError('network error');
      },
    );
    await expectLater(controller.trigger(), throwsStateError);
    // Immediate retry succeeds without waiting for the 1.5s manualCooldown.
    await controller.trigger();
    expect(attempts, 2);

    controller.reset();
    await controller.trigger();
    expect(attempts, 3);
  });

  test('mode preferences round trip and accept legacy booleans', () async {
    for (final mode in TopTabDoubleTapMode.values) {
      await TopTabDoubleTapSettings.setMode(mode);
      TopTabDoubleTapSettings.resetForTest(enabled: mode == TopTabDoubleTapMode.off);
      await TopTabDoubleTapSettings.load();
      expect(TopTabDoubleTapSettings.mode.value, mode);
      expect(TopTabDoubleTapSettings.enabled.value, mode != TopTabDoubleTapMode.off);
    }
    for (final enabled in [true, false]) {
      FlutterSecureStorage.setMockInitialValues({
        'weibo.appearance.top_tab_double_tap_top': enabled.toString(),
      });
      await TopTabDoubleTapSettings.load();
      expect(TopTabDoubleTapSettings.mode.value,
          enabled ? TopTabDoubleTapMode.scrollAndRefresh : TopTabDoubleTapMode.off);
      expect(TopTabDoubleTapSettings.enabled.value, enabled);
    }
  });

  testWidgets('top-tab modes dispatch scroll and refresh in order', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_app(ListView(
      controller: scroll,
      children: const [SizedBox(height: 2000)],
    )));
    for (final mode in TopTabDoubleTapMode.values) {
      TopTabDoubleTapSettings.resetForTest(mode: mode);
      for (final offset in [0.0, 1.0, 240.0]) {
        scroll.jumpTo(offset);
        final events = <String>[];
        final action = performTopTabDoubleTap(
          scroll: scroll,
          scrollToTop: () {
            events.add('scroll');
            scroll.jumpTo(0);
          },
          onRefresh: () async => events.add('refresh'),
        );
        await tester.pump();
        await tester.pump();
        await action;
        expect(events, switch (mode) {
          TopTabDoubleTapMode.scrollAndRefresh => ['scroll', 'refresh'],
          TopTabDoubleTapMode.refreshAtTopOnly => [offset == 240 ? 'scroll' : 'refresh'],
          TopTabDoubleTapMode.scrollOnly => ['scroll'],
          TopTabDoubleTapMode.off => <String>[],
        }, reason: '$mode at $offset');
      }
    }
  });

  testWidgets('Home bottom double-tap awaits scroll before native refresh',
      (tester) async {
    final allowScroll = Completer<void>();
    final done = Completer<void>();
    var scrollRequests = 0;
    var refreshes = 0;
    var clears = 0;
    final pageRefreshes = <int?>[];
    await tester.pumpWidget(_app(ClientShell(
      authenticated: true,
      defaultHomeFeed: 3,
      accountStatus: 'Tester',
      onLogin: () {},
      onProfile: () {},
      onSearch: (_, __) {},
      onFeedSelected: (_) {},
      onClearSession: () async {
        clears++;
      },
      onRefreshPage: (id) async => pageRefreshes.add(id),
      feedBuilder: (id, scroll) => AppRefreshIndicator(
        onRefresh: () {
          refreshes++;
          return done.future;
        },
        child: ListView.builder(
          key: ValueKey('feed-$id'),
          controller: scroll,
          itemExtent: 80,
          itemCount: 40,
          itemBuilder: (_, i) => Text('Feed $id item $i'),
        ),
      ),
    )));
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('feed-3'));
    final scroll = tester.widget<ListView>(list).controller!;
    Future<void> scrollToTop() async {
      scrollRequests++;
      await allowScroll.future;
      scroll.jumpTo(scroll.position.minScrollExtent);
    }

    registerScrollToTopHandler(scroll, scrollToTop);
    addTearDown(() => unregisterScrollToTopHandler(scroll, scrollToTop));
    scroll.jumpTo(600);
    await tester.pump();
    final tab = find.byTooltip('首页');
    await tester.tap(tab);
    await tester.pump(const Duration(milliseconds: 60));
    expect(scroll.offset, 600);
    await tester.tap(tab);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(scrollRequests, 1);
    expect(scroll.offset, 600);
    expect(refreshes, 0);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    allowScroll.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(scroll.offset, 0);
    expect(refreshes, 1);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);
    done.complete();
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(pageRefreshes, isEmpty);
    expect(clears, 0);
  });

  for (final domain in [AppMutationDomain.myPosts, AppMutationDomain.myLikes]) {
    testWidgets('$domain revisits respect dirty state and the three-minute TTL',
        (tester) async {
      var fetches = 0;
      var requests = 0;
      const uid = '42';
      Future<Map<String, dynamic>> get(Uri uri) async {
        requests++;
        switch (uri.path) {
          case '/api/container/getIndex':
            if (uri.queryParameters['containerid'] == 'posts') {
              fetches++;
              return {
                'ok': 1,
                'data': {
                  'statuses': [
                    {'idstr': '$fetches', 'text': 'Post $fetches'},
                  ],
                },
              };
            }
            return {
              'ok': 1,
              'data': {
                'userInfo': {'idstr': uid, 'screen_name': 'Me'},
                'tabsInfo': {
                  'tabs': [
                    {'tab_type': 'weibo', 'containerid': 'posts'},
                  ],
                },
              },
            };
          case '/ajax/statuses/config':
            return {'ok': 1, 'data': uid};
          case '/ajax/statuses/likelist':
            fetches++;
            return {
              'ok': 1,
              'total_page': 1,
              'data': {
                'list': [
                  {'idstr': '$fetches', 'text_raw': 'Like $fetches'},
                ],
              },
            };
          default:
            return {'ok': 0};
        }
      }

      final profile = domain == AppMutationDomain.myPosts;
      final page = profile
          ? ProfilePage(
              uid: uid,
              getJson: get,
              selfTabs: const [ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博')],
            )
          : AccountLibraryPage(
              uid: uid,
              embeddedTab: AccountLibraryTab.likes,
              api: AccountLibraryApi(getJson: get),
              detailApi: PostDetailApi(getJson: get),
              onLogin: () {},
            );
      Future<void> visible(bool value) async {
        await tester.pumpWidget(_app(Scaffold(
          body: TickerMode(enabled: value, child: page),
        )));
        await tester.pumpAndSettle();
      }

      await visible(true);
      expect(fetches, 1);
      final initialRequests = requests;
      await visible(false);
      await tester.pump(const Duration(minutes: 1));
      await visible(true);
      expect(fetches, 1);
      expect(requests, initialRequests);

      await visible(false);
      bus.markDirty(domain, ownerUid: uid);
      await visible(true);
      expect(fetches, 2);
      if (profile) {
        expect(bus.isDirty(domain, ownerUid: uid), isFalse);
      } else {
        // AccountLibraryPage tracks staleness per consumer via lastRefreshedAt
        // instead of clearing the bus globally, so revisiting immediately does
        // not re-fetch while sibling views/tags still observe the mutation.
        expect(bus.isDirty(domain, ownerUid: uid), isTrue);
        await visible(false);
        await tester.pump(const Duration(seconds: 30));
        await visible(true);
        expect(fetches, 2);
      }

      await visible(false);
      await tester.pump(const Duration(minutes: 3));
      await visible(true);
      expect(fetches, 3);
    });
  }

  testWidgets(
      'two likes views track AppMutationBus staleness independently without global clear',
      (tester) async {
    var fetchesA = 0;
    var fetchesB = 0;
    const uid = '42';
    AccountLibraryApi makeApi(void Function() onFetch) => AccountLibraryApi(
          getJson: (uri) async {
            if (uri.path == '/ajax/statuses/config') {
              return {'ok': 1, 'data': uid};
            }
            if (uri.path == '/ajax/statuses/likelist') {
              onFetch();
              return {
                'ok': 1,
                'total_page': 1,
                'data': {
                  'list': [
                    {'idstr': '${fetchesA + fetchesB}', 'text_raw': 'Like'},
                  ],
                },
              };
            }
            return {'ok': 0};
          },
        );
    final apiA = makeApi(() => fetchesA++);
    final apiB = makeApi(() => fetchesB++);
    final pageA = AccountLibraryPage(
      uid: uid,
      embeddedTab: AccountLibraryTab.likes,
      api: apiA,
      detailApi: PostDetailApi(getJson: apiA.getJson),
      onLogin: () {},
    );
    final pageB = AccountLibraryPage(
      uid: uid,
      embeddedTab: AccountLibraryTab.likes,
      api: apiB,
      detailApi: PostDetailApi(getJson: apiB.getJson),
      onLogin: () {},
    );

    Future<void> mount({required bool showA, required bool showB}) async {
      await tester.pumpWidget(_app(Scaffold(
        body: Column(
          children: [
            Expanded(child: TickerMode(enabled: showA, child: pageA)),
            Expanded(child: TickerMode(enabled: showB, child: pageB)),
          ],
        ),
      )));
      await tester.pumpAndSettle();
    }

    await mount(showA: true, showB: true);
    expect(fetchesA, 1);
    expect(fetchesB, 1);

    await mount(showA: false, showB: false);
    await tester.pump(const Duration(seconds: 5));
    bus.markDirty(AppMutationDomain.myLikes, ownerUid: uid);

    // Consumer A refreshes on revisit, but must NOT clear dirty state for B.
    await mount(showA: true, showB: false);
    expect(fetchesA, 2);
    expect(fetchesB, 1);

    // Consumer B still sees the mutation when revisited shortly after.
    await tester.pump(const Duration(seconds: 5));
    await mount(showA: false, showB: true);
    expect(fetchesA, 2);
    expect(fetchesB, 2);

    // Revisiting either consumer without a new mutation does not refetch.
    await mount(showA: false, showB: false);
    await tester.pump(const Duration(seconds: 5));
    await mount(showA: true, showB: true);
    expect(fetchesA, 2);
    expect(fetchesB, 2);
  });

  testWidgets(
      'favorite tag switch checks dirty state and preserves staleness across tags',
      (tester) async {
    final fetchesByTag = <String, int>{};
    const uid = '42';
    Future<Map<String, dynamic>> get(Uri uri) async {
      switch (uri.path) {
        case '/ajax/statuses/config':
          return {'ok': 1, 'data': uid};
        case '/ajax/favorites/tags':
          return {
            'ok': 1,
            'total_number': 1,
            'tags': [
              {'id': '5', 'tag': '精选', 'count': 1},
            ],
          };
        case '/ajax/favorites/all_fav':
          final tag = uri.queryParameters['tid'] ?? '0';
          final count = (fetchesByTag[tag] ?? 0) + 1;
          fetchesByTag[tag] = count;
          return {
            'ok': 1,
            'total_page': 1,
            'data': {
              'status': [
                {'idstr': '${tag == '0' ? 100 : 200}$count', 'text_raw': 'Fav $tag #$count'},
              ],
            },
          };
        default:
          return {'ok': 0};
      }
    }

    final page = AccountLibraryPage(
      uid: uid,
      embeddedTab: AccountLibraryTab.favorites,
      api: AccountLibraryApi(getJson: get),
      detailApi: PostDetailApi(getJson: get),
      onLogin: () {},
    );

    Future<void> mount(bool visible) async {
      await tester.pumpWidget(_app(Scaffold(
        body: TickerMode(enabled: visible, child: page),
      )));
      await tester.pumpAndSettle();
    }

    Future<void> selectTag(String tagId) async {
      await tester.tap(find.byKey(const ValueKey('account-library-tag-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('favorite-tag-$tagId')));
      await tester.pumpAndSettle();
    }

    // Visit tag '0' (all bookmarks), then switch to tag '5' ('精选').
    await mount(true);
    expect(fetchesByTag['0'], 1);
    await selectTag('5');
    expect(fetchesByTag['5'], 1);

    // Mark myFavorites dirty and refresh tag '5' via revisit.
    await mount(false);
    await tester.pump(const Duration(seconds: 5));
    bus.markDirty(AppMutationDomain.myFavorites, ownerUid: uid);
    await mount(true);
    expect(fetchesByTag['5'], 2);
    expect(fetchesByTag['0'], 1);

    // Switching back to tag '0' must still detect dirty state and refresh it.
    await tester.pump(const Duration(seconds: 5));
    await selectTag('0');
    expect(fetchesByTag['0'], 2);
  });

  testWidgets('article retry and pull-to-refresh replace the displayed body',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(_app(ArticleReaderPage(
      article: const PostArticle(title: 'Article', id: '2309404991583169675468'),
      loadArticle: (_) async {
        attempts++;
        if (attempts == 1) throw StateError('offline');
        return '<div class="WB_editor_iframe"><p>Body $attempts</p></div>';
      },
    )));
    await tester.pumpAndSettle();
    expect(find.byType(AppRefreshIndicator), findsOneWidget);
    expect(attempts, 1);
    final retry = find.text('重试加载');
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(attempts, 2);
    expect(find.text('Body 2', findRichText: true), findsOneWidget);

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(attempts, 3);
    expect(find.text('Body 2', findRichText: true), findsNothing);
    expect(find.text('Body 3', findRichText: true), findsOneWidget);
  });
}
