import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_position_settings.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';

FeedPage batch(int head) => FeedPage(posts: [
      for (var id = head; id > 0; id--)
        WeiboPost(
            id: '$id',
            author: 'Author',
            text: 'Post $id\nOne\nTwo\nThree\nFour')
    ]);

void main() {
  testWidgets(
      'Latest returns to the same row and offset without discarding new posts',
      (tester) async {
    final directory = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('return-reading-')))!;
    final store = ReadingStore(directory: () async => directory)
      ..owner.value = '1';
    var head = 30;
    final controller =
        FeedController(readingStore: store, load: (_) async => batch(head));
    final scroll = ScrollController();
    await tester.runAsync(() async {
      await controller.restoreTimeline('1');
      await controller.refresh();
      controller.rememberPost('15');
    });
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(
          body: FeedList(
              controller: controller,
              storageKey: 'latest',
              hasSession: true,
              onOpenSession: () {},
              scrollController: scroll)),
    ));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -135));
    await tester.pumpAndSettle();
    final row =
        find.byWidgetPredicate((w) => w is PostCard && w.post.id == '14');
    expect(row, findsOneWidget);
    final before = tester.getTopLeft(row).dy;
    head = 40;
    await tester.runAsync(controller.refresh);
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);
    expect(find.text('查看新微博'), findsNothing);
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsOneWidget);
    await tester.tap(find.text('回到刚才'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row).dy, closeTo(before, 1));
    expect(controller.posts.first.id, '40');
    expect(find.text('回到刚才'), findsNothing);
    // A session reset and restoration can be coalesced before the next frame.
    head = 50;
    await tester.runAsync(controller.refresh);
    await tester.pumpAndSettle();
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsOneWidget);
    var resetReady = false;
    store.loadLatest('1').then((_) => resetReady = true);
    for (var i = 0; i < 500 && !resetReady; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(resetReady, isTrue);
    controller.reset();
    await tester.runAsync(() async {
      await controller.restoreTimeline('1');
      await controller.refresh();
    });
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    var flushed = false;
    store.loadLatest('1').then((_) => flushed = true);
    for (var i = 0; i < 40 && !flushed; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(flushed, isTrue);
    await tester.runAsync(() async {
      controller.dispose();
      store.dispose();
      await directory.delete(recursive: true);
    });
    scroll.dispose();
  });

  testWidgets(
      'Scrolling upward manually shows return pill and restores exact position',
      (tester) async {
    final directory = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('upward-return-')))!;
    final store = ReadingStore(directory: () async => directory)
      ..owner.value = '1';
    final controller =
        FeedController(readingStore: store, load: (_) async => batch(40));
    final scroll = ScrollController();
    await tester.runAsync(() async {
      await controller.restoreTimeline('1');
      await controller.refresh();
      controller.rememberPost('20');
    });
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(
          body: FeedList(
              controller: controller,
              storageKey: 'upward-latest',
              hasSession: true,
              onOpenSession: () {},
              scrollController: scroll)),
    ));
    await tester.pumpAndSettle();

    // Scroll downward slightly to Post 19; return pill must stay hidden.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -140));
    await tester.pumpAndSettle();
    final row =
        find.byWidgetPredicate((w) => w is PostCard && w.post.id == '19');
    expect(row, findsOneWidget);
    final before = tester.getTopLeft(row).dy;
    expect(find.text('回到刚才'), findsNothing);

    // Manually drag upward (finger moves down) without tapping 查看新微博.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 260));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsOneWidget);

    // Tapping 回到刚才 returns to Post 19 at the same offset and hides the pill.
    await tester.tap(find.text('回到刚才'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row).dy, closeTo(before, 2));
    expect(find.text('回到刚才'), findsNothing);

    // Drag upward again, then dismiss with close icon -> stays hidden while
    // continuing upward.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 260));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('feed-return-dismiss')));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 260));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      controller.dispose();
      store.dispose();
      await directory.delete(recursive: true);
    });
    scroll.dispose();
  });

  testWidgets(
      'Standard feed supports upward scroll, jump-to-top return, manual clear, and ignores top pull-to-refresh bounce',
      (tester) async {
    final controller = FeedController(load: (_) async => batch(40));
    await controller.refresh();
    final scroll = ScrollController();
    addTearDown(() {
      controller.dispose();
      scroll.dispose();
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(
          body: FeedList(
              controller: controller,
              storageKey: 'standard-feed',
              hasSession: true,
              onOpenSession: () {},
              scrollController: scroll)),
    ));
    await tester.pumpAndSettle();

    // Pulling down at the very top (iOS overscroll bounce) must NOT show 回到刚才.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);

    // Scroll down into the feed.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);
    final deepPixels = scroll.offset;
    expect(deepPixels, greaterThan(300));

    // Scroll upward manually -> 回到刚才 appears.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsOneWidget);

    // Manually scrolling back down past the saved position auto-hides the pill.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);

    // Jumping to top via status-bar / banner scroll-to-top also offers 回到刚才.
    final beforeJump = scroll.offset;
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(find.text('回到刚才'), findsOneWidget);

    await tester.tap(find.text('回到刚才'));
    await tester.pumpAndSettle();
    expect(scroll.offset, closeTo(beforeJump, 8));
    expect(find.text('回到刚才'), findsNothing);
  });

  testWidgets(
      'Centered timeline scrollControllerToTop snaps cleanly without overscroll bounce and never shows 查看新微博',
      (tester) async {
    final directory = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('centered-snap-')))!;
    final store = ReadingStore(directory: () async => directory)
      ..owner.value = '1';
    var head = 35;
    final controller = FeedController(
      readingStore: store,
      load: (_) async => FeedPage(posts: [
        for (var id = head; id > 0; id--)
          WeiboPost(
            id: '$id',
            author: 'Author',
            text: List.filled((id % 5) + 2, 'Variable line $id').join('\n'),
          ),
      ]),
    );
    final scroll = ScrollController();
    final overscrolls = <double>[];
    addTearDown(() async {
      controller.dispose();
      scroll.dispose();
      await tester.runAsync(() async {
        store.dispose();
        await directory.delete(recursive: true);
      });
    });

    await tester.runAsync(() async {
      await controller.restoreTimeline('1');
      await controller.refresh();
      controller.rememberPost('10');
    });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Scaffold(
        body: NotificationListener<OverscrollNotification>(
          onNotification: (n) {
            overscrolls.add(n.overscroll);
            return false;
          },
          child: FeedList(
            controller: controller,
            storageKey: 'latest-snap',
            hasSession: true,
            onOpenSession: () {},
            scrollController: scroll,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    overscrolls.clear();

    final row10 =
        find.byWidgetPredicate((w) => w is PostCard && w.post.id == '10');
    expect(row10, findsOneWidget);
    final beforeDy = tester.getTopLeft(row10).dy;

    // 1. scrollControllerToTop (used by bottom-nav double-tap / status-bar tap).
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    expect(overscrolls, isEmpty);
    expect(scroll.position.minScrollExtent, 0.0);
    expect(scroll.offset, 0.0);
    expect(find.text('回到刚才'), findsOneWidget);

    await tester.tap(find.text('回到刚才'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row10).dy, closeTo(beforeDy, 1));
    overscrolls.clear();

    // 2. Subsequent scrollControllerToTop snaps cleanly to top (0.0) without overscroll bounce
    // and never displays a floating 查看新微博 pill.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(find.text('查看新微博'), findsNothing);
    overscrolls.clear();
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    expect(overscrolls, isEmpty);
    expect(scroll.position.minScrollExtent, 0.0);
    expect(scroll.offset, 0.0);

    // 3. After catching up to center == 0, scrolling down or refreshing newer
    // posts continues to keep 查看新微博 absent.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(find.text('查看新微博'), findsNothing);

    head = 45;
    await tester.runAsync(controller.refresh);
    await tester.pumpAndSettle();
    expect(find.text('查看新微博'), findsNothing);
  });

  testWidgets(
      'Standard feed clears 回到刚才 after pull-to-refresh or external refresh',
      (tester) async {
    var head = 40;
    final controller = FeedController(load: (_) async => batch(head));
    await controller.refresh();
    final scroll = ScrollController();
    addTearDown(() {
      controller.dispose();
      scroll.dispose();
    });

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(
        body: FeedList(
          controller: controller,
          storageKey: 'standard-refresh-clear',
          hasSession: true,
          onOpenSession: () {},
          scrollController: scroll,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Upward scroll shows 回到刚才.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsOneWidget);

    // External refresh replaces posts -> stale 回到刚才 clears immediately.
    head = 50;
    await tester.runAsync(controller.refresh);
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);

    // Trigger via jump-to-top again, then pull-to-refresh at top -> clears immediately.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsOneWidget);

    head = 60;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);
  });

  testWidgets(
      'FeedList with enableReturnToReading: false never shows 回到刚才',
      (tester) async {
    final controller = FeedController(load: (_) async => batch(40));
    await controller.refresh();
    final scroll = ScrollController();
    addTearDown(() {
      controller.dispose();
      scroll.dispose();
    });

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(
        body: FeedList(
          controller: controller,
          storageKey: 'no-return-feed',
          enableReturnToReading: false,
          hasSession: true,
          onOpenSession: () {},
          scrollController: scroll,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 240));
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);

    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(find.text('回到刚才'), findsNothing);
  });

  testWidgets(
      'ReadingPositionOption.home disabled recenters to newest and disables 回到刚才',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.runAsync(ReadingPositionSettings.load);
    addTearDown(() async {
      await tester.runAsync(
          () => ReadingPositionSettings.setEnabled(ReadingPositionOption.home, true));
    });

    final directory = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('home-setting-off-')))!;
    final store = ReadingStore(directory: () async => directory)
      ..owner.value = '1';
    var head = 30;
    final persistent =
        FeedController(readingStore: store, load: (_) async => batch(head));
    final persistentScroll = ScrollController();
    final standard = FeedController(load: (_) async => batch(40));
    final standardScroll = ScrollController();
    addTearDown(() async {
      persistent.dispose();
      persistentScroll.dispose();
      standard.dispose();
      standardScroll.dispose();
      await tester.runAsync(() async {
        store.dispose();
        await directory.delete(recursive: true);
      });
    });

    await tester.runAsync(() async {
      await persistent.restoreTimeline('1');
      await persistent.refresh();
      persistent.rememberPost('15');
      await standard.refresh();
    });

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(
        body: Column(children: [
          Expanded(
            child: FeedList(
              key: const ValueKey('persistent-feed'),
              controller: persistent,
              storageKey: 'persistent-setting-off',
              hasSession: true,
              onOpenSession: () {},
              scrollController: persistentScroll,
            ),
          ),
          Expanded(
            child: FeedList(
              key: const ValueKey('standard-feed'),
              controller: standard,
              storageKey: 'standard-setting-off',
              hasSession: true,
              onOpenSession: () {},
              scrollController: standardScroll,
            ),
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    Finder persistentPost(String id) => find.descendant(
          of: find.byKey(const ValueKey('persistent-feed')),
          matching: find.byWidgetPredicate((w) => w is PostCard && w.post.id == id),
        );
    expect(find.text('查看新微博'), findsNothing);
    expect(persistentPost('15'), findsOneWidget);

    // Turn off home reading position -> immediately hides pills & recenters to newest.
    await tester.runAsync(
        () => ReadingPositionSettings.setEnabled(ReadingPositionOption.home, false));
    await tester.pumpAndSettle();
    expect(find.text('查看新微博'), findsNothing);
    expect(find.text('回到刚才'), findsNothing);
    expect(persistentPost('30'), findsOneWidget);

    // Refreshing newer posts while disabled keeps feed at newest and hides 查看新微博.
    head = 35;
    await tester.runAsync(persistent.refresh);
    await tester.pumpAndSettle();
    expect(persistentPost('35'), findsOneWidget);
    expect(find.text('查看新微博'), findsNothing);

    // Upward scroll & jump-to-top on both persistent and standard feeds show no 回到刚才.
    for (final view in [
      find.byType(CustomScrollView).at(0),
      find.byType(CustomScrollView).at(1),
    ]) {
      await tester.drag(view, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.drag(view, const Offset(0, 220));
      await tester.pumpAndSettle();
      expect(find.text('回到刚才'), findsNothing);
    }
    scrollControllerToTop(persistentScroll);
    scrollControllerToTop(standardScroll);
    await tester.pumpAndSettle();
    expect(find.text('回到刚才'), findsNothing);
  });

  testWidgets(
      'snapToNewestIfAtTop advances top anchor on cold-start refresh while preserving mid-feed anchors',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await ReadingPositionSettings.load();
    final directory = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('cold-snap-')))!;
    addTearDown(() => directory.delete(recursive: true));
    final store = ReadingStore(directory: () async => directory)
      ..owner.value = '1';
    var head = 30;
    final controller =
        FeedController(readingStore: store, load: (_) async => batch(head));
    final scroll = ScrollController();
    addTearDown(() {
      controller.dispose();
      scroll.dispose();
    });

    await tester.runAsync(() async {
      await controller.restoreTimeline('1');
      await controller.refresh();
      controller.rememberPost('30');
    });

    // Without snapToNewestIfAtTop, refreshing while at head retains anchor '30'.
    head = 32;
    await tester.runAsync(() => controller.refresh());
    expect(controller.readingAnchor, '30');

    // Reset back to head '32' and verify snapToNewestIfAtTop jumps to '35'.
    await tester.runAsync(() async {
      controller.rememberPost('32');
      head = 35;
      await controller.refresh(snapToNewestIfAtTop: true);
    });
    expect(controller.readingAnchor, '35');

    // Mid-feed reading anchor must still stay anchored without showing 查看新微博.
    await tester.runAsync(() async {
      controller.rememberPost('15');
      head = 38;
      await controller.refresh(snapToNewestIfAtTop: true);
    });
    expect(controller.readingAnchor, '15');

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(
          body: FeedList(
              controller: controller,
              storageKey: 'cold-snap-test',
              hasSession: true,
              onOpenSession: () {},
              scrollController: scroll)),
    ));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is PostCard && w.post.id == '15'),
        findsOneWidget);
    expect(find.text('查看新微博'), findsNothing);
  });
}
