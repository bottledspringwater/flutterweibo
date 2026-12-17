import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/latest_timeline.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';
import 'package:sqflite/sqflite.dart';

FeedPage batch(List<int> ids, [String? cursor]) => FeedPage(
      posts: [
        for (final id in ids)
          WeiboPost.fromJson({
            'id': id,
            'text': 'Post $id',
            'user': {'screen_name': 'Author $id'},
          }),
      ],
      next: cursor == null ? null : FeedCursor({'max_id': cursor}),
    );

void main() {
  late Directory directory;
  late ReadingStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('weibo-reading-test-');
    store = ReadingStore(directory: () async => directory)..owner.value = '1';
  });

  tearDown(() async {
    store.dispose();
    await directory.delete(recursive: true);
  });

  test(
      'a lower storage limit evicts thumbnails first across accounts and survives restart',
      () async {
    Future<File> cached(String path, int size, int day) async {
      final file = File('${directory.path}/reading-v1/$path');
      await file.parent.create(recursive: true);
      final handle = await file.open(mode: FileMode.write);
      try {
        await handle.truncate(size);
      } finally {
        await handle.close();
      }
      await file.setLastModified(DateTime.utc(2026, 1, day));
      return file;
    }

    const mb = ReadingStore.bytesPerMb;
    final timeline = await cached('1/latest.json', 4 * mb, 1);
    final oldest = await cached('2/thumbnails/old.img', 18 * mb, 2);
    final newest = await cached('1/thumbnails/new.img', 18 * mb, 3);
    await store.initializeStorage();
    expect(store.usage.value, (usedBytes: 40 * mb, limitMb: 64));

    await store.setStorageLimit(32);
    expect(store.usage.value, (usedBytes: 22 * mb, limitMb: 32));
    expect(await oldest.exists(), isFalse);
    expect(await newest.exists(), isTrue);
    expect(await timeline.exists(), isTrue);

    final reopened = ReadingStore(directory: () async => directory);
    addTearDown(reopened.dispose);
    await reopened.initializeStorage();
    expect(reopened.usage.value, (usedBytes: 22 * mb, limitMb: 32));
    await reopened.clearAll();
    expect(reopened.usage.value, (usedBytes: 0, limitMb: 32));
    await reopened.initializeStorage();
    expect(reopened.usage.value.limitMb, 32);
  });

  test('new offline writes enforce the selected limit', () async {
    const mb = ReadingStore.bytesPerMb;
    final thumbnail = File('${directory.path}/reading-v1/2/thumbnails/old.img');
    await thumbnail.parent.create(recursive: true);
    final handle = await thumbnail.open(mode: FileMode.write);
    try {
      await handle.truncate(32 * mb);
    } finally {
      await handle.close();
    }
    await store.setStorageLimit(32);
    await store.record('1', batch([7]).posts.single);
    expect(await thumbnail.exists(), isFalse);
    expect((await store.history('1')).single.id, '7');
    expect(store.usage.value.usedBytes, inExclusiveRange(0, 32 * mb));
  });

  test('offline restore preserves the anchor and fills a stored gap later',
      () async {
    var network = 'first';
    Future<FeedPage> load(FeedCursor? cursor) async {
      if (network == 'offline') throw const FeedException('offline');
      return switch ((network, cursor?.parameters['max_id'])) {
        ('first', null) => batch([4, 3, 2]),
        ('later', null) => batch([9, 8], 'after-8'),
        ('later', 'after-8') => batch([7, 6, 5, 4]),
        _ => throw StateError('unexpected cursor'),
      };
    }

    final first = FeedController(load: load, readingStore: store);
    await first.restoreTimeline('1');
    await first.refresh();
    first.rememberPost('3');
    network = 'later';
    await first.refresh();
    expect(first.hasGapBefore('4'), true);
    first.dispose();

    final restarted = FeedController(load: load, readingStore: store);
    await restarted.restoreTimeline('2');
    expect(restarted.posts, isEmpty);
    await restarted.restoreTimeline('1');
    expect(restarted.readingAnchor, '3');
    expect(restarted.posts.map((p) => p.id), ['9', '8', '4', '3', '2']);
    network = 'offline';
    await restarted.fillGap('4');
    expect(restarted.canFillGap('4'), true);
    expect(restarted.gapError('4'), isNotNull);
    expect(restarted.error, isNull);
    network = 'later';
    await restarted.fillGap('4');
    expect(restarted.hasGapBefore('4'), false);
    expect(restarted.posts.map((p) => p.id),
        ['9', '8', '7', '6', '5', '4', '3', '2']);
    await store.loadLatest('1');
    restarted.dispose();
  });

  test(
      'a refresh spanning a formerly missing range keeps its intervening posts',
      () {
    final timeline = LatestTimeline()
      ..refresh(batch([4, 3, 2]))
      ..refresh(batch([9, 8], 'after-8'))
      ..refresh(batch([10, 9, 8, 7, 6, 5, 4]));
    expect(timeline.gaps, isEmpty);
    expect(timeline.posts.map((post) => post.id),
        ['10', '9', '8', '7', '6', '5', '4', '3', '2']);
  });

  test('auto catch-up stops at the configured page count and leaves a gap',
      () async {
    var initial = true;
    final cursors = <String?>[];
    final controller = FeedController(
        readingStore: store,
        load: (cursor) async {
          final value = cursor?.parameters['max_id'];
          cursors.add(value);
          if (initial) return batch([1]);
          return switch (value) {
            null => batch([6], 'after-6'),
            'after-6' => batch([5], 'after-5'),
            'after-5' => batch([4], 'after-4'),
            'after-4' => batch([3, 2, 1]),
            _ => throw StateError('unexpected cursor'),
          };
        })
      ..timelineRefreshPageLimit = 3;
    await controller.restoreTimeline('1');
    await controller.refresh();
    cursors.clear();
    initial = false;
    await controller.refresh();
    expect(cursors, [null, 'after-6', 'after-5']);
    expect(controller.canFillGap('1'), isTrue);
    await controller.fillGap('1');
    expect(controller.hasGapBefore('1'), isFalse);
    await store.loadLatest('1');
    controller.dispose();
  });

  test('history is deduplicated, account scoped and clearable', () async {
    final posts = batch([9, 8]).posts;
    await Future.wait([
      store.record('1', posts[0]),
      store.record('1', posts[1]),
      store.record('1', posts[0]),
    ]);
    store.owner.value = '2';
    await store.record('2', posts[1]);
    store.owner.value = '1';
    expect((await store.history('1')).map((post) => post.id), ['9', '8']);
    expect((await store.history('2')).map((post) => post.id), ['8']);
    final before = store.historyRevision.value;
    await store.record('1', batch([10]).posts.single);
    expect(store.historyRevision.value, greaterThan(before));
    expect((await store.history('1')).first.id, '10');
    // Clearing disposable cache preserves reading history.
    await store.clearAll();
    expect((await store.history('1')).first.id, '10');
    await store.clearHistory('1');
    expect(await store.history('1'), isEmpty);
    expect(await store.history('2'), hasLength(1));
  });

  test('legacy history migrates with latest references and survives reopen',
      () async {
    final legacy = File('${directory.path}/reading-v1/1/history.json');
    await legacy.parent.create(recursive: true);
    final seed = {
      'id': '9',
      'author': 'A',
      'text': 'legacy full text',
      'pinned': false,
      'time': '',
      'source': '',
      'comments': 0,
      'reposts': 0,
      'likes': 0,
      'images': <Object>[],
      'videos': <Object>[]
    };
    await legacy.writeAsString(jsonEncode({
      'posts': [seed]
    }));
    expect((await store.history('1')).single.text, 'legacy full text');
    await store.saveLatest('1', {
      'posts': [
        {...seed, 'text': 'short', 'pinned': true}
      ]
    });
    final db = await openReadOnlyDatabase(
        '${directory.path}/offline-v2/content.db',
        singleInstance: false);
    expect(
        Sqflite.firstIntValue(await db.rawQuery('SELECT count(*) FROM posts')),
        1);
    await db.close();
    final reopened = ReadingStore(directory: () async => directory);
    addTearDown(reopened.dispose);
    expect((await reopened.loadLatest('1'))['posts'][0]['text'],
        'legacy full text');
    expect((await reopened.history('1')).single.text, 'legacy full text');
  });

  test('a downloaded thumbnail is readable from disk only by its owner',
      () async {
    final uri = Uri.parse('https://wx1.sinaimg.cn/thumb180/example.jpg');
    final key = sha256.convert(utf8.encode(uri.toString()));
    final file = File('${directory.path}/reading-v1/1/thumbnails/$key.img');
    await file.parent.create(recursive: true);
    await file.writeAsBytes([1, 2, 3]);
    store.owner.value = '1';
    final cached = await store.thumbnail('1', uri);
    expect(await cached?.readAsBytes(), [1, 2, 3]);
    store.owner.value = '2';
    expect(await store.thumbnail('1', uri), isNull);
    await store.clearAll();
    expect(await file.exists(), isFalse);
  });

  testWidgets(
      'saved post starts at the viewport and newer posts remain above it',
      (tester) async {
    final scroll = ScrollController();
    final controller = FeedController(
      load: (_) async => batch(List.generate(12, (i) => 12 - i)),
      readingStore: store,
    );
    await tester.runAsync(() async {
      await controller.restoreTimeline('1');
      await controller.refresh();
      controller.rememberPost('5');
      await store.loadLatest('1');
    });
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
          body: FeedList(
        controller: controller,
        scrollController: scroll,
        storageKey: 'offline',
        hasSession: false,
        onOpenSession: () {},
      )),
    ));
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(scroll.position.minScrollExtent, lessThan(0));
    expect(tester.getTopLeft(find.text('Post 5')).dy, inInclusiveRange(0, 200));
    expect(find.text('Show newer posts'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    scroll.dispose();
  });

  testWidgets(
      'return to reading preserves startup anchor across repeated jumps to newest',
      (tester) async {
    final scroll = ScrollController();
    var phase = 0;
    final controller = FeedController(
      load: (_) async => phase == 0
          ? batch(List.generate(12, (i) => 12 - i))
          : batch(List.generate(24, (i) => 24 - i)),
      readingStore: store,
    );
    await tester.runAsync(() async {
      await controller.restoreTimeline('1');
      await controller.refresh();
      controller.rememberPost('5');
      await store.loadLatest('1');
    });
    // Simulate a fresh startup reload anchored on Post 5 with newer posts above.
    final reopened = FeedController(
      load: (_) async => batch(
        List.generate(phase == 0 ? 24 : 36, (i) => (phase == 0 ? 24 : 36) - i),
      ),
      readingStore: store,
    );
    await tester.runAsync(() async {
      await reopened.restoreTimeline('1');
      await reopened.refresh();
    });
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
          body: FeedList(
        controller: reopened,
        scrollController: scroll,
        storageKey: 'offline-return',
        hasSession: false,
        onOpenSession: () {},
      )),
    ));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Post 5')).dy, inInclusiveRange(0, 220));
    expect(find.text('查看新微博'), findsNothing);

    // Trigger scroll-to-top -> jumps all the way to top, capturing Post 5.
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    expect(find.text('Post 24'), findsOneWidget);
    expect(find.text('回到刚才'), findsOneWidget);

    // Scrolling down without genuinely newer posts does not show 查看新微博.
    scroll.jumpTo(scroll.position.minScrollExtent + 300);
    await tester.pumpAndSettle();
    expect(find.text('查看新微博'), findsNothing);

    // When genuinely newer posts arrive via refresh and user scrolls back to top
    // again from an intermediate position, 回到刚才 still goes back to Post 5.
    phase = 1;
    await tester.runAsync(reopened.refresh);
    await tester.pumpAndSettle();
    expect(find.text('查看新微博'), findsNothing);
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();

    await tester.tap(find.text('回到刚才'));
    await tester.pump();
    expect(find.text('回到刚才'), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Post 5')).dy, inInclusiveRange(0, 220));

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    reopened.dispose();
    scroll.dispose();
  });
}
