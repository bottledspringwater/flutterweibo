import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_actions_settings.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/feed_refresh_settings.dart';
import 'package:flutterweibo/feed/latest_timeline.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_position_settings.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/ui/app_refresh_indicator.dart';
import 'package:material_ui/material_ui.dart';

class _Store extends ReadingStore {
  _Store([Map<String, dynamic>? initial]) : saved = initial ?? {};
  Map<String, dynamic> saved;
  @override
  Future<Map<String, dynamic>> loadTimeline(String uid, String key) async =>
      saved;
  @override
  Future<void> saveTimeline(
      String uid, String key, Map<String, dynamic> snapshot) async {
    saved = snapshot;
  }

  @override
  Future<void> saveTimelineAnchor(String uid, String key, String id) async {
    saved['anchor'] = id;
  }
}

FeedPage _page(int head, {int end = 1, bool short = false}) => FeedPage(posts: [
      for (var i = head; i >= end; i--)
        WeiboPost(
            id: '$i',
            author: 'Author',
            text: short && i == head ? '' : 'Post $i\nOne\nTwo\nThree\nFour')
    ], next: end > 1 ? const FeedCursor({'page': '2'}) : null);

void main() {
  late FeedController feed;
  late FeedPage page;
  Future<void> start() async {
    addTearDown(FeedRefreshSettings.resetForTest);
    final store = _Store();
    addTearDown(store.dispose);
    page = _page(20);
    feed = FeedController(readingStore: store, load: (_) async => page);
    addTearDown(feed.dispose);
    await feed.restoreTimeline('1');
    await feed.refresh();
    feed.rememberPost('20');
  }

  test('Explicit snap recenters at head, mid-feed and unchanged head',
      () async {
    await start();
    for (final head in [22, 25, 25]) {
      if (head == 25 && feed.posts.first.id != '25') feed.rememberPost('15');
      final revision = feed.readingRevision;
      page = _page(head);
      await feed.refresh(snapToNewest: true);
      expect(feed.readingAnchor, '$head');
      expect(feed.readingRevision, revision + 1);
      expect(feed.timelinePrependRevision, 0);
    }
  });

  test('Only actual prepends and gap inserts signal their boundary', () async {
    await start();
    page = _page(25, end: 24);
    await feed.refresh(snapToNewest: false);
    expect(feed.readingAnchor, '20');
    expect(feed.lastPrependKind, TimelinePrependKind.refresh);
    expect(feed.lastPrependBoundaryId, '20');
    expect(feed.timelinePrependRevision, 1);
    await feed.refresh();
    expect(feed.timelinePrependRevision, 1);
    page = _page(23);
    await feed.fillGap('20');
    expect(feed.timelinePrependRevision, 2);
    expect(feed.lastPrependKind, TimelinePrependKind.gapFill);
    expect(feed.lastPrependBoundaryId, '20');
    feed.reset();
    expect(feed.lastPrependKind, isNull);
    expect(feed.lastPrependBoundaryId, isNull);
  });

  late ScrollController scroll;
  Future<void> mount(WidgetTester tester,
      {bool reverse = true,
      bool reduced = false,
      bool remember = true,
      bool short = false,
      int center = 20,
      bool gap = false,
      double topContentInset = 0,
      TargetPlatform platform = TargetPlatform.android,
      Future<FeedPage> Function(FeedCursor?)? customLoad,
      bool prepareFeed = true}) async {
    FlutterSecureStorage.setMockInitialValues({});
    if (prepareFeed) {
      await start();
      if (customLoad != null) {
        final nextFeed =
            FeedController(readingStore: _Store(), load: customLoad);
        addTearDown(nextFeed.dispose);
      }
    }
    if (reverse)
      FeedRefreshSettings.resetForTest(
          refreshOrder: FeedRefreshOrder.oldestFirst);
    if (!remember) {
      await ReadingPositionSettings.setEnabled(
          ReadingPositionOption.home, false);
      addTearDown(() =>
          ReadingPositionSettings.setEnabled(ReadingPositionOption.home, true));
    }
    if (short) {
      await FeedActionsSettings.setEnabled(false);
      addTearDown(() => FeedActionsSettings.setEnabled(true));
    }
    if (prepareFeed) {
      feed.rememberPost('$center');
      if (gap) {
        page = _page(25, end: 24);
        await feed.refresh();
      }
    }
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: platform),
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: MediaQuery(
            data: MediaQueryData(
                size: const Size(800, 600),
                disableAnimations: reduced,
                textScaler: TextScaler.linear(short ? 0.5 : 1)),
            child: Scaffold(
                body: FeedList(
                    controller: feed,
                    storageKey: 'latest',
                    hasSession: true,
                    topContentInset: topContentInset,
                    onOpenSession: () {},
                    scrollController: scroll)))));
    await tester.pumpAndSettle();
    if (prepareFeed) page = _page(25);
  }

  Future<void> refresh(WidgetTester tester) async {
    await tester
        .widget<AppRefreshIndicator>(find.byType(AppRefreshIndicator))
        .onRefresh();
    await tester.pumpAndSettle();
  }

  Finder row(int id) =>
      find.byWidgetPredicate((w) => w is PostCard && w.post.id == '$id');
  for (final offset in [0.0, 400.0]) {
    testWidgets('Newest first snaps from $offset', (tester) async {
      await mount(tester, reverse: false);
      expect(row(20), findsOneWidget);
      scroll.jumpTo(offset);
      await tester.pumpAndSettle();
      if (offset == 0) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
        await tester.pumpAndSettle();
      } else {
        // Invoke the same indicator callback without dragging away the offset.
        await refresh(tester);
      }
      expect(scroll.offset, 0);
      expect(tester.getTopLeft(row(25)).dy, closeTo(0, 1));
    });
  }
  for (final remember in [true, false]) {
    testWidgets('Reverse reveal keeps session anchor with memory $remember',
        (tester) async {
      await mount(tester, remember: remember);
      expect(scroll.offset, 0);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(-112, 1));
      expect(tester.getBottomLeft(row(21)).dy, greaterThan(0));
      expect(tester.getTopLeft(row(20)).dy, closeTo(112, 1));
      expect(feed.readingAnchor, '20');
    });
  }
  testWidgets('Reverse reveal starts at the previous negative extent',
      (tester) async {
    await mount(tester, center: 15);
    scroll.jumpTo(scroll.position.minScrollExtent);
    await tester.pumpAndSettle();
    final old = scroll.position.minScrollExtent;
    expect(old, isNegative);
    await refresh(tester);
    expect(scroll.offset, closeTo(old - 112, 1));
    expect(tester.getBottomLeft(row(21)).dy, greaterThan(0));
  });
  testWidgets('Short prepend clamps to the new minimum', (tester) async {
    await mount(tester, short: true);
    page = _page(21, short: true);
    await refresh(tester);
    expect(scroll.position.minScrollExtent, inExclusiveRange(-112, 0));
    expect(scroll.offset, scroll.position.minScrollExtent);
  });
  testWidgets('Unchanged refresh and background prepend far from top stay put',
      (tester) async {
    await mount(tester);
    page = _page(20);
    await refresh(tester);
    expect(scroll.offset, 0);
    scroll.jumpTo(400);
    await tester.pumpAndSettle();
    page = _page(25);
    await feed.refresh();
    await tester.pumpAndSettle();
    expect(scroll.offset, 400);
  });
  testWidgets('Gap fill reveals the adjacent post at the center',
      (tester) async {
    await mount(tester, gap: true);
    expect(scroll.offset, 0);
    page = _page(23);
    await feed.fillGap('20');
    await tester.pumpAndSettle();
    expect(scroll.offset, closeTo(-112, 1));
    expect(tester.getBottomLeft(row(21)).dy, greaterThan(0));
  });
  for (final reduced in [false, true]) {
    testWidgets('First frame respects reduced motion $reduced', (tester) async {
      await mount(tester, reduced: reduced);
      await feed.refresh();
      await tester.pump();
      if (reduced) {
        expect(scroll.offset, closeTo(-112, 1));
      } else {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(scroll.offset, inExclusiveRange(-112, 0));
      }
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(-112, 1));
    });
  }
  testWidgets(
      'Android pull-to-refresh with topContentInset and async load reveals -112 below top bar',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(FeedRefreshSettings.resetForTest);
    FeedRefreshSettings.resetForTest(
        refreshOrder: FeedRefreshOrder.oldestFirst);
    final store = _Store();
    addTearDown(store.dispose);
    Completer<FeedPage>? pending;
    var firstLoad = true;
    feed = FeedController(
      readingStore: store,
      load: (_) async {
        if (firstLoad) {
          firstLoad = false;
          return _page(20);
        }
        return pending!.future;
      },
    );
    addTearDown(feed.dispose);
    await feed.restoreTimeline('1');
    await feed.refresh();
    feed.rememberPost('20');
    await mount(tester,
        prepareFeed: false,
        topContentInset: 108,
        platform: TargetPlatform.android);
    expect(scroll.offset, 0);
    expect(tester.getTopLeft(row(20)).dy, closeTo(108, 1));

    pending = Completer<FeedPage>();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
    await tester.pump(const Duration(milliseconds: 220));
    pending.complete(_page(25));
    await tester.pumpAndSettle();

    expect(scroll.offset, closeTo(-112, 1));
    expect(tester.getTopLeft(row(20)).dy, closeTo(220, 1));
    expect(tester.getBottomLeft(row(21)).dy, closeTo(220, 1));
  });

  for (final delayMs in [60, 220, 550]) {
    testWidgets(
        'iOS pull-to-refresh with BouncingScrollPhysics, topContentInset 108, ${delayMs}ms async settles at -112',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      addTearDown(FeedRefreshSettings.resetForTest);
      FeedRefreshSettings.resetForTest(
          refreshOrder: FeedRefreshOrder.oldestFirst);
      final store = _Store();
      addTearDown(store.dispose);
      var firstLoad = true;
      Completer<FeedPage>? pending;
      feed = FeedController(
        readingStore: store,
        load: (_) async {
          if (firstLoad) {
            firstLoad = false;
            return _page(20);
          }
          return pending!.future;
        },
      );
      addTearDown(feed.dispose);
      await feed.restoreTimeline('1');
      await feed.refresh();
      feed.rememberPost('20');
      await mount(tester,
          prepareFeed: false,
          topContentInset: 108,
          platform: TargetPlatform.iOS);
      expect(scroll.offset, 0);

      pending = Completer<FeedPage>();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(Duration(milliseconds: delayMs));
      pending.complete(_page(25));
      await tester.pumpAndSettle();

      expect(scroll.offset, closeTo(-112, 1));
      expect(tester.getTopLeft(row(20)).dy, closeTo(220, 1));
      expect(tester.getBottomLeft(row(21)).dy, closeTo(220, 1));
    });
  }

  testWidgets(
      'In-flight refresh completing while user holds drag reveals after finger releases',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(FeedRefreshSettings.resetForTest);
    FeedRefreshSettings.resetForTest(
        refreshOrder: FeedRefreshOrder.oldestFirst);
    final store = _Store();
    addTearDown(store.dispose);
    var firstLoad = true;
    final completer = Completer<FeedPage>();
    feed = FeedController(
      readingStore: store,
      load: (_) async {
        if (firstLoad) {
          firstLoad = false;
          return _page(20);
        }
        return completer.future;
      },
    );
    addTearDown(feed.dispose);
    await feed.restoreTimeline('1');
    await feed.refresh();
    feed.rememberPost('20');
    await mount(tester, prepareFeed: false, topContentInset: 108);

    final refreshFuture = feed.refresh();
    await tester.pump();
    final gesture = await tester.startGesture(const Offset(400, 300));
    await gesture.moveBy(const Offset(0, 80));
    await tester.pump();

    completer.complete(_page(25));
    await refreshFuture;
    await tester.pump();
    // Reveal waits while the user is still holding the drag.
    expect(scroll.offset, greaterThan(-100));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(scroll.offset, closeTo(-112, 1));
    expect(tester.getBottomLeft(row(21)).dy, closeTo(220, 1));
  });

  testWidgets(
      'Cold-start auto-refresh completing before first _timeline build still reveals -112',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(FeedRefreshSettings.resetForTest);
    final seedStore = _Store();
    addTearDown(seedStore.dispose);
    final seed = FeedController(
        readingStore: seedStore, load: (_) async => _page(20));
    addTearDown(seed.dispose);
    await seed.restoreTimeline('1');
    await seed.refresh();
    seed.rememberPost('20');

    final store = _Store(Map<String, dynamic>.of(seedStore.saved));
    addTearDown(store.dispose);
    feed = FeedController(readingStore: store, load: (_) async => _page(25));
    addTearDown(feed.dispose);
    FeedRefreshSettings.resetForTest(
        refreshOrder: FeedRefreshOrder.oldestFirst);

    scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: Scaffold(
          body: FeedList(
            controller: feed,
            storageKey: 'latest',
            hasSession: true,
            topContentInset: 108,
            onOpenSession: () {},
            scrollController: scroll,
          ),
        ),
      ),
    ));

    await feed.restoreTimeline('1');
    await feed.refresh(snapToNewestIfAtTop: false);
    expect(feed.readingAnchor, '20');
    expect(feed.timelinePrependRevision, 1);

    await tester.pumpAndSettle();
    expect(scroll.offset, closeTo(-112, 1));
    expect(tester.getBottomLeft(row(21)).dy, closeTo(220, 1));
  });

  testWidgets(
      'Pinned post at index 0 still signals prepend and reveals newly spliced posts',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(FeedRefreshSettings.resetForTest);
    FeedRefreshSettings.resetForTest(
        refreshOrder: FeedRefreshOrder.oldestFirst);
    final store = _Store();
    addTearDown(store.dispose);
    const pinned = WeiboPost(
      id: '999',
      author: 'Pinned',
      text: 'Pinned top post',
      pinned: true,
      pinnedObservedAt: 1,
    );
    var head = 20;
    feed = FeedController(
      readingStore: store,
      load: (_) async => FeedPage(
        posts: [pinned, ..._page(head).posts],
        next: const FeedCursor({'page': '2'}),
      ),
    );
    addTearDown(feed.dispose);
    await feed.restoreTimeline('1');
    await feed.refresh();
    feed.rememberPost('20');

    scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: Scaffold(
          body: FeedList(
            controller: feed,
            storageKey: 'latest',
            hasSession: true,
            onOpenSession: () {},
            scrollController: scroll,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final oldMin = scroll.position.minScrollExtent;
    expect(oldMin, isNegative);
    scroll.jumpTo(oldMin);
    await tester.pumpAndSettle();

    head = 25;
    await refresh(tester);
    expect(feed.timelinePrependRevision, 1);
    expect(feed.lastPrependBoundaryId, '20');
    expect(scroll.offset, closeTo(oldMin - 112, 1));
  });

  testWidgets(
      '_saveReadingPosition ignores posts hidden completely behind topContentInset',
      (tester) async {
    await mount(tester, topContentInset: 108);
    expect(feed.readingAnchor, '20');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
    await tester.pumpAndSettle();
    final anchorId = feed.readingAnchor!;
    final anchorBottom = tester.getBottomLeft(row(int.parse(anchorId))).dy;
    expect(anchorBottom, greaterThan(108));
  });

  test('restoreTimeline(snapToNewest: true) anchors cold start at newest post',
      () async {
    final seed = _Store();
    addTearDown(seed.dispose);
    final writer = FeedController(readingStore: seed, load: (_) async => _page(20));
    await writer.restoreTimeline('1');
    await writer.refresh();
    writer.rememberPost('10');
    expect(writer.readingAnchor, '10');
    writer.dispose();

    final oldestController = FeedController(
        readingStore: _Store(Map<String, dynamic>.of(seed.saved)),
        load: (_) async => _page(20));
    addTearDown(oldestController.dispose);
    await oldestController.restoreTimeline('1', snapToNewest: false);
    expect(oldestController.readingAnchor, '10');

    final newestController = FeedController(
        readingStore: _Store(Map<String, dynamic>.of(seed.saved)),
        load: (_) async => _page(20));
    addTearDown(newestController.dispose);
    await newestController.restoreTimeline('1', snapToNewest: true);
    expect(newestController.readingAnchor, '20');
  });

  testWidgets(
      'Non-persistent FeedList resets scroll to top on newest-first refresh',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    addTearDown(FeedRefreshSettings.resetForTest);
    FeedRefreshSettings.resetForTest(
        refreshOrder: FeedRefreshOrder.newestFirst);
    var head = 30;
    final standardFeed = FeedController(load: (_) async => _page(head));
    final stdScroll = ScrollController();
    addTearDown(() {
      standardFeed.dispose();
      stdScroll.dispose();
    });
    await standardFeed.refresh();

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: Scaffold(
          body: FeedList(
            controller: standardFeed,
            storageKey: 'standard-scroll-top-test',
            hasSession: true,
            onOpenSession: () {},
            scrollController: stdScroll,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    stdScroll.jumpTo(400);
    await tester.pumpAndSettle();
    expect(stdScroll.offset, 400);

    head = 40;
    await tester
        .widget<AppRefreshIndicator>(find.byType(AppRefreshIndicator))
        .onRefresh();
    await tester.pumpAndSettle();

    expect(stdScroll.offset, 0);
    expect(tester.getTopLeft(row(40)).dy, closeTo(12, 1));
    expect(find.text('回到刚才'), findsNothing);
  });

  testWidgets(
      'Persistent newest-first pull refresh from mid-feed snaps to top and offers 回到刚才',
      (tester) async {
    await mount(tester, reverse: false, center: 20);
    FeedRefreshSettings.resetForTest(
        refreshOrder: FeedRefreshOrder.newestFirst);

    scroll.jumpTo(450);
    await tester.pumpAndSettle();
    expect(scroll.offset, 450);

    await refresh(tester);

    expect(scroll.offset, 0);
    expect(tester.getTopLeft(row(25)).dy, closeTo(0, 1));
    expect(find.text('回到刚才'), findsOneWidget);

    await tester.tap(find.text('回到刚才'));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(200));
    expect(find.text('回到刚才'), findsNothing);
  });

  test(
      'Leading pinned post preserves chronological gap boundary and catch-up fill',
      () async {
    const pinned = WeiboPost(
      id: '999',
      author: 'Pinned',
      text: 'Pinned top post',
      pinned: true,
      pinnedObservedAt: 1,
    );
    final timeline = LatestTimeline()
      ..refresh(FeedPage(posts: [pinned, ..._page(20, end: 1).posts]));
    expect(timeline.chronologicalHeadId, '20');

    // Server returns pinned post + newer un-overlapped batch 45..26 with next cursor.
    timeline.refresh(FeedPage(
      posts: [pinned, ..._page(45, end: 26).posts],
      next: const FeedCursor({'max_id': 'after-26'}),
    ));
    expect(timeline.gaps.containsKey('999'), isFalse);
    expect(timeline.gaps.containsKey('20'), isTrue);
    expect(timeline.posts.first.id, '999');
    expect(timeline.posts[1].id, '45');
    expect(timeline.posts.contains(pinned), isTrue);

    // Full controller catch-up bridges past the pinned head using chronologicalHeadId.
    final store = _Store();
    addTearDown(store.dispose);
    var stage = 'init';
    final controller = FeedController(
      readingStore: store,
      load: (cursor) async {
        final maxId = cursor?.parameters['max_id'];
        if (stage == 'init') {
          return FeedPage(posts: [pinned, ..._page(20, end: 1).posts]);
        }
        if (maxId == null) {
          return FeedPage(
            posts: [pinned, ..._page(30, end: 26).posts],
            next: const FeedCursor({'max_id': '26'}),
          );
        }
        expect(maxId, '26');
        return FeedPage(posts: _page(25, end: 19).posts);
      },
    )..timelineRefreshPageLimit = 2;
    addTearDown(controller.dispose);

    await controller.restoreTimeline('1');
    await controller.refresh();
    stage = 'later';
    await controller.refresh(snapToNewest: true);

    expect(controller.hasGapBefore('20'), isFalse);
    expect(controller.posts.map((p) => p.id).take(14).toList(), [
      '999',
      '30',
      '29',
      '28',
      '27',
      '26',
      '25',
      '24',
      '23',
      '22',
      '21',
      '20',
      '19',
      '18',
    ]);
  });
}
