import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/offline_library_page.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_collection_controls.dart';
import 'package:flutterweibo/widgets/auto_pagination.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/reading/reading_query.dart';

void main() {
  test('local query matches terms across original and quoted text', () {
    const post = WeiboPost(
        id: '1',
        author: 'Alpha',
        text: 'Beta',
        retweet: WeiboPost(id: '2', author: 'Gamma', text: 'Delta', images: [
          PostImage(thumbnailUrl: 'preview', fullUrl: 'image'),
        ]));
    expect(
        ReadingQuery(' ALPHA  beta\tGAMMA delta ', true).matches(post), isTrue);
    expect(ReadingQuery('alpha missing').matches(post), isFalse);
  });

  test('history removal is bound to its account generation', () async {
    final dir = await Directory.systemTemp.createTemp();
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    addTearDown(() async {
      store.dispose();
      await dir.delete(recursive: true);
    });
    const post = WeiboPost(id: 'shared', author: 'Alpha', text: 'Beta');
    await store.record('1', post);
    final generation = store.generation;
    store.owner.value = '2';
    await store.record('2', post);
    store.owner.value = '1';
    await expectLater(
        store.removeHistory('1', {'shared'}, generation: generation),
        throwsA(anything));
    expect(await store.history('1'), hasLength(1));
    await store.removeHistory('1', {'shared'});
    expect(await store.history('1'), isEmpty);
    store.owner.value = '2';
    expect(await store.searchHistory('2', query: ReadingQuery('ALPHA beta')),
        hasLength(1));
    expect(await store.searchHistory('1', query: ReadingQuery()), isEmpty);
  });
  test('committed removal releases the account pin after switching owners',
      () async {
    final store = await _store(
        mediaFetch: (_) async => MediaResponse(
            bytes: Stream.value([1, 2, 3]), contentType: 'image/jpeg'));
    const url = 'https://wx1.sinaimg.cn/reading-batch-shared.jpg';
    const image = PostImage(thumbnailUrl: url, fullUrl: url);
    final library = store.library;
    for (final id in ['keep', 'remove']) {
      final post =
          WeiboPost(id: id, author: 'A', text: id, images: const [image]);
      await library.setReadLater('1', post, true);
      await library.download('1', post);
    }
    final file = (await store.media.cached('1', url))!;
    await library.removeDownload('1', 'remove');
    expect(await file.exists(), isTrue);
    void switchOwner() => store.owner.value = '2';
    library.addListener(switchOwner);
    await library.removeSelected('1', {'keep'},
        downloads: true, generation: store.generation);
    library.removeListener(switchOwner);
    expect(store.owner.value, '2');
    expect(await file.exists(), isFalse);
    store.owner.value = '1';
    expect(await library.count('1', downloads: false), 2);
    expect(await library.count('1', downloads: true), 0);
  });

  test(
      'an index record missing its snapshot is excluded from pagination totals',
      () async {
    final store = await _store();
    final library = store.library;
    for (final id in ['keep', 'missing']) {
      await library.setReadLater(
          '1', WeiboPost(id: id, author: 'A', text: id), true);
    }
    await store.removeSharedSnapshot('1', 'offline-entry:missing');
    final page = await library.queryPage('1',
        downloads: false, query: ReadingQuery(), limit: 1);
    expect(page.total, 1);
    expect(page.nextOffset, 1);
    expect(page.items.single.post.id, 'keep');
  });

  testWidgets(
      'filtered offline saves paginate and remove only their own references',
      (tester) async {
    await tester.runAsync(() async {
      final store = await _store();
      final library = store.library;
      const oldest = WeiboPost(
          id: 'oldest',
          author: 'Alpha',
          text: 'Earliest body',
          retweet: WeiboPost(
              id: 'quote',
              author: 'Gamma',
              text: 'Quoted delta',
              videos: [PostVideo(title: 'Clip')]));
      Future<void> save(WeiboPost post) async {
        await library.setReadLater('1', post, true);
        await library.download('1', post);
      }

      await save(oldest);
      for (var i = 0; i < 20; i++) {
        await save(WeiboPost(
            id: 'clip-$i',
            author: 'Alpha',
            text: 'Clip body $i',
            videos: const [PostVideo(title: 'Clip')]));
      }
      await save(
          const WeiboPost(id: 'text', author: 'Alpha', text: 'Text body'));
      await tester.pumpWidget(
          _app(OfflineLibraryPage(store: store, uid: '1', api: _api)));
      await _until(tester, () => find.text('Text body').evaluate().isNotEmpty);
      await tester.enterText(
          find.byType(TextField), 'ALPHA earliest gamma DELTA');
      await _until(
          tester, () => find.text('Earliest body').evaluate().isNotEmpty);
      expect(find.text('Text body'), findsNothing);
      await tester.enterText(find.byType(TextField), 'no such post');
      await _until(tester, () => find.text('没有匹配的微博').evaluate().isNotEmpty);
      await tester.tap(find.text('清除搜索和筛选'));
      await _until(tester, () => find.text('Text body').evaluate().isNotEmpty);
      await tester.tap(find.byKey(const ValueKey('reading-media-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('含媒体').last);
      await _until(
          tester, () => find.text('Clip body 19').evaluate().isNotEmpty);
      expect(find.text('Text body'), findsNothing);
      await tester.tap(find.text('选择'));
      await tester.pump();
      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(find.text('已选 1 项'), findsOneWidget);
      await tester.tap(find.text('全选'));
      await _until(tester, () => find.text('已选 21 项').evaluate().isNotEmpty);
      await tester.tap(find.text('取消全选'));
      await tester.pump();
      expect(find.text('已选 0 项'), findsOneWidget);
      final scrollable = find.descendant(
          of: find.byType(AutoPagination), matching: find.byType(Scrollable));
      final oldestBody = find.text('Earliest body');
      expect(oldestBody, findsNothing);
      final position = tester.state<ScrollableState>(scrollable).position;
      // Scroll to the end again as lazy layout measures rows and the
      // database returns the continuation page.
      final paginatedList = find.descendant(
          of: find.byType(AutoPagination), matching: find.byType(ListView));
      int? widgetCount() => tester
          .widget<ListView>(paginatedList)
          .childrenDelegate
          .estimatedChildCount;
      await _until(tester, () {
        if (widgetCount() == 22) return true;
        if (position.pixels < position.maxScrollExtent) {
          position.jumpTo(position.maxScrollExtent);
        }
        return false;
      });
      final oldestCard = find.byKey(const ValueKey('oldest'));
      if (oldestCard.evaluate().isEmpty) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
      }
      expect(oldestCard, findsOneWidget);
      expect(oldestBody, findsOneWidget);
      await tester.tap(find.text('全选'));
      await _until(tester, () => find.text('已选 21 项').evaluate().isNotEmpty);
      await tester.tap(find.text('移除所选'));
      await tester.pumpAndSettle();
      expect(find.text('移除所选微博？'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消').last);
      await tester.pumpAndSettle();
      expect(await library.count('1', downloads: true), 22);
      await tester.tap(find.text('移除所选'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '移除'));
      await _until(tester, () => find.text('没有匹配的微博').evaluate().isNotEmpty);
      expect(await library.count('1', downloads: true), 1);
      expect(await library.count('1', downloads: false), 22);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets(
      'offline confirmation cannot carry a selection across account changes',
      (tester) async {
    await tester.runAsync(() async {
      final store = await _store();
      const post =
          WeiboPost(id: 'same', author: 'Author', text: 'Separate copies');
      await store.library.download('1', post);
      store.owner.value = '2';
      await store.library.download('2', post);
      store.owner.value = '1';
      Widget page(String uid) =>
          _app(OfflineLibraryPage(store: store, uid: uid, api: _api));
      await tester.pumpWidget(page('1'));
      await _until(
          tester, () => find.text('Separate copies').evaluate().isNotEmpty);
      expect(tester.widget<PostCard>(find.byType(PostCard)).footer, isNotNull);
      await tester.tap(find.text('选择'));
      await tester.pump();
      expect(tester.widget<PostCard>(find.byType(PostCard)).footer, isNull);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('移除所选'));
      await tester.pumpAndSettle();
      store.owner.value = '2';
      await tester.pumpWidget(page('2'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '移除'));
      await tester.pump(const Duration(milliseconds: 300));
      await _until(
          tester, () => find.text('Separate copies').evaluate().isNotEmpty);
      expect(find.byType(Checkbox), findsNothing);
      expect(await store.library.count('2', downloads: true), 1);
      store.owner.value = '1';
      expect(await store.library.count('1', downloads: true), 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets(
      'history filters, removes one entry and confirms clearing all history',
      (tester) async {
    await tester.runAsync(() async {
      final store = await _store();
      await store.record(
          '1', const WeiboPost(id: '1', author: 'Gamma', text: 'Text history'));
      await store.record(
          '1',
          const WeiboPost(
              id: '2',
              author: 'Alpha',
              text: 'Video history',
              videos: [PostVideo(title: 'Clip')]));
      await tester.pumpWidget(
          _app(ReadingHistoryPage(store: store, uid: '1', api: _api)));
      await _until(
          tester, () => find.text('Video history').evaluate().isNotEmpty);
      await tester.enterText(find.byType(TextField), 'gamma HISTORY');
      await tester.pump();
      expect(find.text('Text history'), findsOneWidget);
      expect(find.text('Video history'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('reading-media-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('含媒体').last);
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的微博'), findsOneWidget);
      await tester.tap(find.byTooltip('清除'));
      await tester.pump();
      expect(find.text('Video history'), findsOneWidget);
      expect(find.text('Text history'), findsNothing);
      final remove = find.byTooltip('移除这条浏览记录');
      await tester.ensureVisible(remove);
      await tester.pump();
      await tester.tap(remove);
      await _until(tester, () => find.text('没有匹配的微博').evaluate().isNotEmpty);
      expect((await store.history('1')).single.id, '1');
      await tester.tap(find.byTooltip('清空浏览历史？'));
      await tester.pumpAndSettle();
      expect(find.text('清空当前账号在本机的全部浏览历史。'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(await store.history('1'), hasLength(1));
      await tester.tap(find.byTooltip('清空浏览历史？'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '清除'));
      await _until(tester, () => find.byTooltip('清空浏览历史？').evaluate().isEmpty);
      expect(await store.history('1'), isEmpty);
      await tester.tap(find.text('清除搜索和筛选'));
      await tester.pump();
      expect(find.text('暂无浏览历史'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets(
      'history batch removes every filtered result and keeps other entries',
      (tester) async {
    await tester.runAsync(() async {
      final store = await _store();
      await store.record(
          '1', const WeiboPost(id: 'a', author: 'A', text: 'Keep'));
      for (final id in ['b', 'c']) {
        await store.record(
            '1', WeiboPost(id: id, author: 'B', text: 'Remove $id'));
      }
      await tester.pumpWidget(
          _app(ReadingHistoryPage(store: store, uid: '1', api: _api)));
      await _until(tester, () => find.text('Remove c').evaluate().isNotEmpty);
      await tester.enterText(find.byType(TextField), 'REMOVE');
      await tester.pump();
      await tester.tap(find.text('选择'));
      await tester.pump();
      await tester.tap(find.text('全选'));
      await tester.pump();
      expect(find.text('已选 2 项'), findsOneWidget);
      await tester.tap(find.text('移除所选'));
      await tester.pumpAndSettle();
      expect(find.text('只移除本机浏览记录。'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '移除'));
      await _until(tester, () => find.text('没有匹配的微博').evaluate().isNotEmpty);
      expect((await store.history('1')).single.id, 'a');
      expect(find.byType(ReadingSelectionBar), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

final _api = PostDetailApi(getJson: (_) async => {});

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: home,
    );

Future<ReadingStore> _store({
  Future<MediaResponse> Function(Uri)? mediaFetch,
}) async {
  final dir = await Directory.systemTemp.createTemp('reading-collection-');
  final store = ReadingStore(directory: () async => dir, mediaFetch: mediaFetch)
    ..owner.value = '1';
  addTearDown(() async {
    store.dispose();
    await dir.delete(recursive: true);
  });
  return store;
}

Future<void> _until(WidgetTester tester, bool Function() ready) async {
  await tester.pump();
  for (var attempt = 0; !ready() && attempt < 250; attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(ready(), isTrue);
}
