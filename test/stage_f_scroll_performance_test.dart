import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/scroll_chrome_scaffold.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';

const _warm = 'https://wx1.sinaimg.cn/stage-f-warm.png';
const _cold = 'https://wx1.sinaimg.cn/stage-f-cold.png';
final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNo+K8AAAOiAaD8dfZoAAAAAElFTkSuQmCC');

Widget _app(Widget child) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: child,
    );

class _LayoutProbe extends SingleChildRenderObjectWidget {
  const _LayoutProbe(this.onLayout);

  final VoidCallback onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _LayoutRenderBox(onLayout);
}

class _LayoutRenderBox extends RenderProxyBox {
  _LayoutRenderBox(this.onLayout);

  final VoidCallback onLayout;

  @override
  void performLayout() {
    super.performLayout();
    onLayout();
  }
}

class _AnchoredStore extends ReadingStore {
  @override
  Future<Map<String, dynamic>> loadLatest(String uid) async => {
        'anchor': '15',
        'posts': [
          for (var id = 40; id > 0; id--)
            postToSnapshot(WeiboPost(
                id: '$id', author: 'Author', text: 'Post $id\nOne\nTwo\nThree'))
        ]
      };

  @override
  Future<void> saveAnchor(String uid, String id) async {}
}

class _FlingPhysics extends ClampingScrollPhysics {
  const _FlingPhysics({super.parent});

  @override
  _FlingPhysics applyTo(ScrollPhysics? ancestor) =>
      _FlingPhysics(parent: buildParent(ancestor));

  @override
  bool recommendDeferredLoading(
          double velocity, ScrollMetrics metrics, BuildContext context) =>
      velocity.abs() > 200;
}

void main() {
  testWidgets(
      'chrome animation keeps body layout and bottom bar opacity stable',
      (tester) async {
    var layouts = 0;
    final body = _LayoutProbe(() => layouts++);
    final hidden = ValueNotifier(false);
    addTearDown(hidden.dispose);
    await tester.pumpWidget(_app(ValueListenableBuilder(
      valueListenable: hidden,
      builder: (context, value, _) => ScrollChromeScaffold(
        hidden: value,
        scope: 'home',
        extendBody: true,
        appBar: AppBar(title: const Text('首页')),
        bottomNavigationBar: GlassBottomNavigation(
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
          ],
          selectedIndex: 0,
          onDestinationSelected: (_) {},
        ),
        body: body,
      ),
    )));
    final initial = layouts;
    final rect = tester.getRect(find.byWidget(body));
    for (final value in [true, false]) {
      hidden.value = value;
      await tester.pump();
      for (var i = 0; i < 36; i++) {
        await tester.pump(const Duration(microseconds: 8333));
        expect(layouts, initial);
        expect(tester.getRect(find.byWidget(body)), rect);
      }
    }
    expect(
        find.ancestor(
            of: find.byType(GlassBottomNavigation),
            matching: find.descendant(
                of: find.byType(Scaffold),
                matching: find.byType(FadeTransition))),
        findsNothing);
  });

  testWidgets(
      'scrolling anchored timeline keeps mounted widgets intact without showing newer pill',
      (tester) async {
    final store = _AnchoredStore();
    final controller = FeedController(
        readingStore: store, load: (_) async => const FeedPage(posts: []));
    final scroll = ScrollController();
    addTearDown(() {
      scroll.dispose();
      controller.dispose();
      store.dispose();
    });
    await controller.restoreTimeline('1');
    await tester.pumpWidget(_app(Scaffold(
        body: FeedList(
      controller: controller,
      storageKey: 'latest',
      hasSession: true,
      onOpenSession: () {},
      scrollController: scroll,
    ))));
    await tester.pumpAndSettle();
    final view = find.byType(CustomScrollView);
    scroll.jumpTo(scroll.position.minScrollExtent + 119);
    await tester.pump();
    expect(find.text('查看新微博'), findsNothing);
    final before = tester.widget(view);
    final post = find.byWidgetPredicate(
        (widget) => widget is PostCard && widget.post.id == '38');
    final card = tester.widget(post);
    scroll.jumpTo(scroll.position.minScrollExtent + 121);
    await tester.pump();
    expect(find.text('查看新微博'), findsNothing);
    expect(tester.widget(view), same(before));
    expect(tester.widget(post), same(card));
  });

  testWidgets(
      'ballistic scroll shows warm files and starts cold images at rest',
      (tester) async {
    final directory = Directory.systemTemp.createTempSync('stage-f-fling-');
    final warm = File('${directory.path}/warm.png')..writeAsBytesSync(_png);
    final downloads = <Uri>[];
    final store = ReadingStore(
        directory: () async => directory,
        mediaFetch: (uri) async {
          downloads.add(uri);
          return MediaResponse(
              bytes: Stream.value(_png), contentType: 'image/png');
        })
      ..owner.value = '1';
    store.rememberImageFile('1', _warm, store.generation, warm);
    final scroll = ScrollController();
    final show = ValueNotifier(false);
    addTearDown(() {
      scroll.dispose();
      show.dispose();
      store.dispose();
      directory.deleteSync(recursive: true);
    });
    await tester.pumpWidget(_app(ReadingScope(
        store: store,
        child: Scaffold(
          body: ListView(
            controller: scroll,
            physics: const _FlingPhysics(),
            children: [
              ValueListenableBuilder(
                valueListenable: show,
                builder: (_, visible, __) => SizedBox(
                  height: 350,
                  child: visible
                      ? const Column(children: [
                          CachedImage(_warm,
                              key: ValueKey('warm'), width: 32, height: 32),
                          CachedImage(_cold,
                              key: ValueKey('cold'), width: 32, height: 32),
                        ])
                      : null,
                ),
              ),
              const SizedBox(height: 3000),
            ],
          ),
        ))));
    (scroll.position as ScrollPositionWithSingleContext).goBallistic(2400);
    show.value = true;
    await tester.pump();
    Finder image(String key) => find.descendant(
        of: find.byKey(ValueKey(key)), matching: find.byType(Image));
    expect(image('warm'), findsOneWidget);
    expect(image('cold'), findsNothing);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(downloads, isEmpty);
    // Stop within the same mounted row, then let the deferred image retry.
    await tester.pump(const Duration(milliseconds: 32));
    expect(image('cold'), findsNothing);
    (scroll.position as ScrollPositionWithSingleContext).goIdle();
    await tester.pumpAndSettle();
    for (var i = 0; i < 120 && image('cold').evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(downloads, [Uri.parse(_cold)]);
    expect(image('cold'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'an unrelated cached file leaves the sibling image and revision intact',
      (tester) async {
    final directory = Directory.systemTemp.createTempSync('stage-f-revision-');
    final warm = File('${directory.path}/warm.png')..writeAsBytesSync(_png);
    final store = ReadingStore(
        directory: () async => directory,
        mediaFetch: (_) async =>
            MediaResponse(bytes: Stream.value(_png), contentType: 'image/png'))
      ..owner.value = '1';
    addTearDown(() {
      store.dispose();
      directory.deleteSync(recursive: true);
    });
    store.rememberImageFile('1', _warm, store.generation, warm);
    await tester.pumpWidget(_app(ReadingScope(
      store: store,
      child: const Scaffold(body: CachedImage(_warm, width: 32, height: 32)),
    )));
    final rendered = tester.widget<Image>(find.byType(Image));
    final revision = store.cacheRevision.value;
    expect(
        await tester.runAsync(() => store.media.obtain('1', _cold)), isNotNull);
    await tester.pump();
    expect(store.cacheRevision.value, revision);
    expect(tester.widget<Image>(find.byType(Image)), same(rendered));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('thumbnail downloads cap concurrency and drop inactive queued requests',
      () async {
    final directory = await Directory.systemTemp.createTemp('stage-f-limit-');
    final release = Completer<void>();
    final saturated = Completer<void>();
    final started = <String>[];
    var active = 0, peak = 0;
    final store = ReadingStore(
      directory: () async => directory,
      mediaFetch: (uri) async {
        started.add(uri.path);
        active++;
        if (active > peak) peak = active;
        if (active == 6 && !saturated.isCompleted) saturated.complete();
        await release.future;
        active--;
        return MediaResponse(
            bytes: Stream.value(_png), contentType: 'image/png');
      },
    )..owner.value = '1';
    final jobs = [
      for (var i = 0; i < 9; i++)
        store.media
            .obtain('1', 'https://wx1.sinaimg.cn/limit-$i.png',
                thumbnail: true, isActive: () => i != 6 || !release.isCompleted)
            .then((result) => result != null, onError: (Object error) {
          if (error is MediaCacheCancelled) return false;
          throw error;
        }),
    ];

    try {
      await saturated.future.timeout(const Duration(seconds: 10));
      expect(started, hasLength(6));
    } finally {
      release.complete();
    }
    expect(await Future.wait(jobs),
        [true, true, true, true, true, true, false, true, true]);
    expect(peak, 6);
    expect(started, hasLength(8));
    expect(started, isNot(contains('/limit-6.png')));
    await store.refreshStorage();
    store.dispose();
    await directory.delete(recursive: true);
  });
}
