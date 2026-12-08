import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/detail_action_bar_settings.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/reading/offline_database.dart';

Future<void> _until(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 120 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump();
  }
  expect(ready(), isTrue);
}

Future<void> _statusBarTap(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/status_bar',
    const JSONMethodCodec()
        .encodeMethodCall(const MethodCall('handleScrollToTop')),
    (_) {},
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> _commentJson(String id, String text) => {
      'idstr': id,
      'text': text,
      'created_at': 'Mon Dec 08 10:00:00 +0800 2026',
      'user': {'idstr': '200$id', 'screen_name': '评论者$id'},
      'reply_count': 0,
      'like_counts': 1,
    };

Map<String, dynamic> _repostJson(String id, String text) => {
      'idstr': id,
      'raw_text': text,
      'text': text,
      'created_at': 'Mon Dec 08 10:05:00 +0800 2026',
      'user': {'idstr': '300$id', 'screen_name': '转发者$id'},
    };

PostDetailApi _detailApi({
  String authorUid = '999',
  int commentCount = 40,
  int repostCount = 40,
  bool includeLikes = false,
}) =>
    PostDetailApi(getJson: (uri) async {
      switch (uri.path) {
        case '/statuses/show':
          return {
            'ok': 1,
            'data': {
              'idstr': '5001',
              'text': '主帖正文内容',
              'reposts_count': repostCount,
              'comments_count': commentCount,
              'attitudes_count': includeLikes ? 12 : 0,
              'user': {'idstr': authorUid, 'screen_name': '发帖作者'},
            },
          };
        case '/ajax/statuses/buildComments':
        case '/comments/hotflow':
          final flow = uri.queryParameters['flow'] ?? '0';
          final maxId = uri.queryParameters['max_id'];
          final start = maxId == null ? 0 : 20;
          final items = [
            for (var i = start; i < start + 20 && i < commentCount; i++)
              _commentJson(
                '${flow == '1' ? 't' : 'h'}$i',
                '${flow == '1' ? '时间评论' : '热度评论'} #$i 占用多行文本方便滚动验证',
              ),
          ];
          return uri.path == '/comments/hotflow'
              ? {
                  'ok': 1,
                  'data': {
                    'max_id': start + 20 < commentCount ? 200 : 0,
                    'data': items,
                  },
                }
              : {
                  'ok': 1,
                  'max_id': start + 20 < commentCount ? 200 : 0,
                  'data': items,
                };
        case '/api/statuses/repostTimeline':
        case '/statuses/repostTimeline':
          final page = int.tryParse(uri.queryParameters['page'] ?? '1') ?? 1;
          final start = (page - 1) * 20;
          final items = [
            for (var i = start; i < start + 20 && i < repostCount; i++)
              _repostJson('r$i', '转发内容 #$i 占用较多高度方便定位恢复'),
          ];
          return {
            'ok': 1,
            'data': {
              'data': items,
              'max': repostCount > 20 ? 2 : 1,
            },
          };
        case '/api/attitudes/show':
        case '/attitudes/show':
          return {
            'ok': 1,
            'data': {
              'data': [
                {
                  'idstr': 'l1',
                  'user': {'idstr': '4001', 'screen_name': '点赞者1'},
                },
              ],
              'max': 1,
            },
          };
        default:
          return {'ok': 1, 'data': {}};
      }
    });

Widget _harness({
  required ReadingStore store,
  required PostDetailApi api,
  required WeiboPost initial,
  TargetPlatform platform = TargetPlatform.android,
  PostActionsApi? actions,
}) {
  Widget child = PostDetailPage(initial: initial, api: api);
  if (actions != null) {
    child = PostActions(api: actions, child: child);
  }
  return ReadingScope(
    store: store,
    child: MaterialApp(
      theme: ThemeData(platform: platform),
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: child,
    ),
  );
}

void main() {
  test('ReadingStore excludes own posts on record, read, and late resolution',
      () async {
    final dir = await Directory.systemTemp.createTemp('weibo-own-history-');
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    addTearDown(() async {
      await store.close();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    const ownPost = WeiboPost(
      id: '101',
      author: '我自己',
      authorUid: '1',
      text: '自己的微博',
    );
    const otherPost = WeiboPost(
      id: '102',
      author: '别人',
      authorUid: '2',
      text: '别人的微博',
    );
    const unresolvedPost = WeiboPost(
      id: '103',
      author: '未知uid',
      text: '初始未带uid的微博',
    );

    final revBeforeOwn = store.historyRevision.value;
    await store.record('1', ownPost);
    expect(store.historyRevision.value, revBeforeOwn);
    expect(await store.history('1'), isEmpty);

    await store.record('1', otherPost);
    await store.record('1', unresolvedPost);
    expect((await store.history('1')).map((p) => p.id), ['103', '102']);

    // Resolving post 103 to owner '1' removes it from history while keeping cache.
    await store.updatePost(
      '1',
      const WeiboPost(
        id: '103',
        author: '我自己',
        authorUid: '1',
        text: '原来是自己的微博',
      ),
    );
    expect((await store.history('1')).map((p) => p.id), ['102']);
    expect((await store.searchHistory('1')).map((p) => p.id), ['102']);
    final cached = await store.loadSharedSnapshot('1', 'post:103');
    expect((cached['posts'] as List), hasLength(1));

    // Legacy/pre-existing own post directly in SQLite history is filtered out on read.
    final db = OfflineDatabase('${dir.path}/offline-v2/content.db');
    await db.write('1', 'history', {
      'posts': [
        {
          'id': '104',
          'author': '我自己',
          'uid': '1',
          'text': '历史遗留自己微博',
          'time': '',
          'source': '',
          'comments': 0,
          'reposts': 0,
          'likes': 0,
          'images': <Object>[],
          'videos': <Object>[],
        },
        {
          'id': '102',
          'author': '别人',
          'uid': '2',
          'text': '别人的微博',
          'time': '',
          'source': '',
          'comments': 0,
          'reposts': 0,
          'likes': 0,
          'images': <Object>[],
          'videos': <Object>[],
        },
      ],
    });
    await db.close();
    expect((await store.history('1')).map((p) => p.id), ['102']);
    expect((await store.searchHistory('1')).map((p) => p.id), ['102']);
  });

  testWidgets('PostDetailPage never adds own post to browsing history',
      (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('weibo-detail-own-');
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      addTearDown(() async {
        await store.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(_harness(
        store: store,
        api: _detailApi(authorUid: '1', commentCount: 2, repostCount: 0),
        initial: const WeiboPost(
          id: '5001',
          author: '我自己',
          text: '主帖正文内容',
        ),
      ));
      await _until(
        tester,
        () => find.textContaining('热度评论 #0').evaluate().isNotEmpty,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await store.history('1'), isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets(
      'PostDetailPage uses in-session 回到刚才 for comments & reposts without cross-visit persistence',
      (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('weibo-detail-session-');
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      addTearDown(() async {
        await store.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      const initial = WeiboPost(
        id: '5001',
        author: '发帖作者',
        authorUid: '999',
        text: '主帖正文内容',
        reposts: 40,
        comments: 40,
      );

      await tester.pumpWidget(
        _harness(store: store, api: _detailApi(), initial: initial),
      );
      await _until(
        tester,
        () => find.textContaining('热度评论 #0').evaluate().isNotEmpty,
      );

      final scrollable = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      final returnPill = find.byKey(const ValueKey('detail-return-pill'));

      // 1. Comments tab: scroll down, then scroll up to trigger in-session 回到刚才.
      await tester.drag(scrollable, const Offset(0, -520));
      await tester.pumpAndSettle();
      final commentAnchor =
          tester.state<ScrollableState>(scrollable).position.pixels;
      expect(commentAnchor, greaterThan(300));
      await tester.drag(scrollable, const Offset(0, 220));
      await tester.pumpAndSettle();
      expect(returnPill, findsOneWidget);
      await tester.tap(returnPill);
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(commentAnchor, 25),
      );

      // 2. Switch to Reposts tab and test in-session 回到刚才 there too.
      await tester.drag(scrollable, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('转发 40'));
      await _until(
        tester,
        () => find.textContaining('转发内容 #0').evaluate().isNotEmpty,
      );
      await tester.drag(scrollable, const Offset(0, -500));
      await tester.pumpAndSettle();
      final repostAnchor =
          tester.state<ScrollableState>(scrollable).position.pixels;
      expect(repostAnchor, greaterThan(280));
      await tester.drag(scrollable, const Offset(0, 220));
      await tester.pumpAndSettle();
      expect(returnPill, findsOneWidget);
      await tester.tap(returnPill);
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(repostAnchor, 25),
      );

      // 3. Likes tab never shows return or resume pill.
      await tester.drag(scrollable, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('赞 0'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('detail-resume-pill')), findsNothing);
      expect(returnPill, findsNothing);

      // 4. Reopening same post always starts at the top with no cross-visit 继续浏览 pill.
      await tester.pumpWidget(const SizedBox.shrink());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pumpWidget(
        _harness(store: store, api: _detailApi(), initial: initial),
      );
      await _until(
        tester,
        () => find.textContaining('热度评论 #0').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
      expect(find.byKey(const ValueKey('detail-resume-pill')), findsNothing);
      expect(returnPill, findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets(
      'in-session upward scroll and iOS status-bar tap show 回到刚才 and avoid action bar',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const ui.Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    tester.view.viewPadding =
        const FakeViewPadding(top: 141, bottom: 102);
    tester.view.padding =
        const FakeViewPadding(top: 141, bottom: 102);
    addTearDown(() async {
      await DetailActionBarSettings.setSide(DetailActionBarSide.right);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetViewPadding();
      tester.view.resetPadding();
    });

    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('weibo-detail-return-');
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      addTearDown(() async {
        await store.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(_harness(
        store: store,
        api: _detailApi(),
        platform: TargetPlatform.iOS,
        initial: const WeiboPost(
          id: '5001',
          author: '发帖作者',
          authorUid: '999',
          text: '主帖正文内容',
          reposts: 40,
          comments: 40,
        ),
      ));
      await _until(
        tester,
        () => find.textContaining('热度评论 #0').evaluate().isNotEmpty,
      );

      final scrollable = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      await tester.drag(scrollable, const Offset(0, -600));
      await tester.pumpAndSettle();
      final anchorPixels =
          tester.state<ScrollableState>(scrollable).position.pixels;
      expect(anchorPixels, greaterThan(400));

      // Upward scroll > 120pt reveals 回到刚才 above _DetailActionBar.
      await tester.drag(scrollable, const Offset(0, 220));
      await tester.pumpAndSettle();
      final returnPill = find.byKey(const ValueKey('detail-return-pill'));
      expect(returnPill, findsOneWidget);

      // Verify clearance on both right and left action bar placements.
      final barFinder = find.byKey(const ValueKey('detail-action-bar'));
      expect(barFinder, findsOneWidget);
      expect(
        tester.getRect(returnPill).bottom,
        lessThanOrEqualTo(tester.getRect(barFinder).top - 11.5),
      );
      await DetailActionBarSettings.setSide(DetailActionBarSide.left);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(returnPill).bottom,
        lessThanOrEqualTo(tester.getRect(barFinder).top - 11.5),
      );

      // Tap 回到刚才 returns near anchorPixels and hides pill.
      await tester.tap(returnPill);
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(anchorPixels, 25),
      );
      expect(returnPill, findsNothing);

      // Bring tabs back on screen and test status bar tap + tab switching.
      await tester.drag(scrollable, const Offset(0, -100));
      await tester.pumpAndSettle();
      await tester.drag(scrollable, const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(returnPill, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('detail-return-dismiss')));
      await tester.pumpAndSettle();
      expect(returnPill, findsNothing);

      // Switching to reposts must not falsely trigger 回到刚才.
      await tester.tap(find.textContaining('转发 40'));
      await _until(
        tester,
        () => find.textContaining('转发内容 #0').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(returnPill, findsNothing);

      // Scroll down on comments and test iOS status-bar tap triggers 回到刚才.
      await tester.tap(find.textContaining('评论 40'));
      await tester.pumpAndSettle();
      await tester.drag(scrollable, const Offset(0, -600));
      await tester.pumpAndSettle();
      await _statusBarTap(tester);
      expect(returnPill, findsOneWidget);
      expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);

      // Dismiss works and hides pill.
      await tester.tap(find.byKey(const ValueKey('detail-return-dismiss')));
      await tester.pumpAndSettle();
      expect(returnPill, findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
