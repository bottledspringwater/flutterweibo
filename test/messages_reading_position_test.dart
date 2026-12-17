import 'reading_return_scenarios.dart';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/message_cache.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';

Future<void> _until(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 120 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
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

Map<String, dynamic> _msgRow(int id, String label) => {
      'id': '$id',
      'text': '$label #$id 多行正文内容用于撑高通知列表项以便准确验证滚动位置记忆与锚点恢复\n第二行测试内容',
      'created_at': 'Mon Dec 08 12:00:00 +0800 2026',
      'user': {'id': '90$id', 'screen_name': '用户$id'},
      'status': {
        'idstr': '700$id',
        'text': '关联微博正文 $id',
        'user': {'idstr': '800$id', 'screen_name': '原博主$id'},
      },
    };

MessagesApi _api() => MessagesApi(
      getDesktopJson: (_) async => throw StateError('unused desktop'),
      getJson: (uri) async {
        final page = int.tryParse(uri.queryParameters['page'] ?? '1') ?? 1;
        final isComments = uri.path.contains('cmt') || uri.path.contains('myCmt');
        final isLikes = uri.path.contains('attitude');
        final isOutbox = uri.path.contains('myCmt');
        final prefix = isLikes
            ? '点赞'
            : isComments
                ? (isOutbox ? '发出评论' : '收到评论')
                : uri.path.contains('mentionsCmt')
                    ? '@我的评论'
                    : '@我的微博';
        final rows = <Map<String, dynamic>>[
          for (var i = (page - 1) * 20; i < page * 20; i++)
            _msgRow(isComments ? 1000 + i : 2000 + i, prefix),
        ];
        return {
          'ok': 1,
          'data': {
            'maxPage': 2,
            'data': rows,
          },
        };
      },
    );

void main() {
  testWidgets('@我的 shares one-shot return and timeout behavior', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: MessagesPage(
        kind: MessageKind.reposts,
        mentionsOnly: true,
        scroll: scroll,
        onLogin: () async {},
        sessionGeneration: () => 0,
        api: _api(),
      ),
    ));
    await tester.pumpAndSettle();
    await verifyReadingReturn(tester, find.byType(ListView).first, scroll);
  });

  testWidgets(
      'MessagesPage keeps pure in-session 回到刚才 on @我的, never persists 继续浏览, and ignores 评论 & Likes',
      (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('weibo-msg-session-');
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      final cache = MessageCache(directory: () async => dir, reading: store);
      addTearDown(() async {
        await store.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      Widget buildPage(MessageKind kind) => ReadingScope(
            store: store,
            child: MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: MessagesPage(
                kind: kind,
                mentionsOnly: kind == MessageKind.reposts,
                cache: cache,
                cacheUid: '1',
                onLogin: () async {},
                sessionGeneration: () => 0,
                api: _api(),
              ),
            ),
          );

      final returnPill = find.byKey(const ValueKey('messages-return-pill'));
      final resumePill = find.byKey(const ValueKey('messages-resume-pill'));

      // 1. @我的 -> @我的微博: scroll down, scroll up -> 回到刚才 returns near anchor.
      await tester.pumpWidget(buildPage(MessageKind.reposts));
      await _until(
        tester,
        () => find.textContaining('@我的微博 #2000').evaluate().isNotEmpty,
      );
      final msgListView = find.descendant(
        of: find.byType(MessagesPage),
        matching: find.byType(ListView),
      );
      final msgScrollable = find.descendant(
        of: msgListView,
        matching: find.byType(Scrollable),
      );
      await tester.drag(msgListView, const Offset(0, -1350));
      await _until(
        tester,
        () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      final postsAnchor =
          tester.state<ScrollableState>(msgScrollable).position.pixels;
      expect(postsAnchor, greaterThan(1050));

      await tester.drag(msgListView, const Offset(0, 1300));
      await tester.pumpAndSettle();
      expect(returnPill, findsOneWidget);
      await tester.tap(returnPill);
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(msgScrollable).position.pixels,
        closeTo(postsAnchor, 25),
      );
      expect(returnPill, findsNothing);

      // 2. Switch to @我的评论 inside @我的 -> independent in-session 回到刚才.
      await tester.tap(find.byTooltip('@我的微博'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('@我的评论'));
      await _until(
        tester,
        () => find.textContaining('@我的评论 #2000').evaluate().isNotEmpty,
      );
      expect(returnPill, findsNothing);

      await tester.drag(msgListView, const Offset(0, -1350));
      await _until(
        tester,
        () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      final cmtAnchor =
          tester.state<ScrollableState>(msgScrollable).position.pixels;
      expect(cmtAnchor, greaterThan(1050));
      await tester.drag(msgListView, const Offset(0, 1300));
      await tester.pumpAndSettle();
      expect(returnPill, findsOneWidget);
      await tester.tap(returnPill);
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(msgScrollable).position.pixels,
        closeTo(cmtAnchor, 25),
      );

      // 3. Reopening @我的 starts fresh at the top with no cross-visit 继续浏览 pill.
      await tester.pumpWidget(const SizedBox.shrink());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pumpWidget(buildPage(MessageKind.reposts));
      await _until(
        tester,
        () => find.textContaining('@我的微博 #2000').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(msgScrollable).position.pixels, 0);
      expect(resumePill, findsNothing);
      expect(returnPill, findsNothing);

      // 4. 评论 tab never shows 回到刚才 or 继续浏览 (even on scroll-to-top).
      await tester.pumpWidget(buildPage(MessageKind.comments));
      await _until(
        tester,
        () => find.textContaining('收到评论 #1000').evaluate().isNotEmpty,
      );
      await tester.drag(msgListView, const Offset(0, -580));
      await tester.pumpAndSettle();
      await tester.drag(msgListView, const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(returnPill, findsNothing);
      expect(resumePill, findsNothing);
      final comments = tester.widget<ListView>(msgListView).controller!;
      scrollControllerToTop(comments);
      await tester.pumpAndSettle();
      expect(returnPill, findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 5. Likes tab never shows reading pills.
      await tester.pumpWidget(buildPage(MessageKind.likes));
      await _until(
        tester,
        () => find.textContaining('点赞 #2000').evaluate().isNotEmpty,
      );
      await tester.drag(msgListView, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.drag(msgListView, const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(returnPill, findsNothing);
      expect(resumePill, findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets(
      'MessagesPage shows 回到刚才 on upward scroll and iOS status-bar tap, clearing bottom nav on iOS',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    const dpr = 3.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = const Size(393 * dpr, 852 * dpr);
    tester.view.viewPadding =
        const FakeViewPadding(top: 59 * dpr, bottom: 34 * dpr);
    tester.view.padding =
        const FakeViewPadding(top: 59 * dpr, bottom: 34 * dpr);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetViewPadding();
      tester.view.resetPadding();
    });

    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('weibo-msg-shell-');
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      final cache = MessageCache(directory: () async => dir, reading: store);
      addTearDown(() async {
        await store.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        ReadingScope(
          store: store,
          child: wrapWithAppLiquidGlass(
            MaterialApp(
              theme: ThemeData(platform: TargetPlatform.iOS),
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: ClientShell(
                accountStatus: 'logged in',
                authenticated: true,
                onLogin: () {},
                onSearch: (_, __) {},
                onProfile: () {},
                onClearSession: () async {},
                onFeedSelected: (_) {},
                feedBuilder: (_, scroll) => ListView(
                  controller: scroll,
                  children: const [SizedBox(height: 1200)],
                ),
                notificationFeedBuilder: (context, kind, scroll, category) =>
                    MessagesPage(
                  kind: kind,
                  mentionsOnly: kind == MessageKind.reposts,
                  embedded: true,
                  embeddedCategory: category,
                  scroll: scroll,
                  cache: cache,
                  cacheUid: '1',
                  onLogin: () async {},
                  sessionGeneration: () => 0,
                  api: _api(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to 消息 tab -> opens @我的 by default.
      await tester.tap(find.descendant(
        of: find.byType(GlassBottomNavigation),
        matching: find.byIcon(Icons.notifications_outlined),
      ));
      await _until(
        tester,
        () => find.textContaining('@我的微博 #2000').evaluate().isNotEmpty,
      );

      final listView = find.descendant(
        of: find.byType(MessagesPage),
        matching: find.byType(ListView),
      );
      final scrollable = find.descendant(
        of: listView.first,
        matching: find.byType(Scrollable),
      );
      await tester.drag(listView.first, const Offset(0, -1600));
      await _until(
        tester,
        () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();
      final anchorPixels =
          tester.state<ScrollableState>(scrollable.first).position.pixels;
      expect(anchorPixels, greaterThan(1300));

      // Upward scroll triggers 回到刚才 cleanly above GlassBottomNavigation.
      await tester.drag(listView.first, const Offset(0, 1500));
      await tester.pumpAndSettle();
      final returnPill = find.byKey(const ValueKey('messages-return-pill'));
      expect(returnPill, findsOneWidget);

      final navRect = tester.getRect(find.byType(GlassBottomNavigation));
      final pillRect = tester.getRect(returnPill);
      expect(pillRect.bottom, lessThanOrEqualTo(navRect.top - 11.5));

      // Tap 回到刚才 returns near anchorPixels and hides pill.
      await tester.tap(returnPill);
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(scrollable.first).position.pixels,
        closeTo(anchorPixels, 25),
      );
      expect(returnPill, findsNothing);

      // Tap iOS status bar -> jumps to top and shows 回到刚才.
      await _statusBarTap(tester);
      expect(returnPill, findsOneWidget);
      expect(
        tester.state<ScrollableState>(scrollable.first).position.pixels,
        0,
      );

      // Dismiss hides pill.
      await tester.tap(find.byKey(const ValueKey('messages-return-dismiss')));
      await tester.pumpAndSettle();
      expect(returnPill, findsNothing);

      // Scroll down again then switch to 评论 -> must not falsely trigger 回到刚才.
      await tester.drag(listView.first, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('评论').first);
      await _until(
        tester,
        () => find.textContaining('收到评论 #1000').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(returnPill, findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets(
      'MessagesPage with enableReturnToReading: false never shows 回到刚才 (e.g. embedded in Me tab)',
      (tester) async {
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('weibo-msg-disabled-');
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      final cache = MessageCache(directory: () async => dir, reading: store);
      addTearDown(() async {
        await store.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      final outerScroll = ScrollController();
      addTearDown(outerScroll.dispose);

      await tester.pumpWidget(
        ReadingScope(
          store: store,
          child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.iOS),
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: StatusBarScrollToTop(
              controller: () => outerScroll,
              child: Scaffold(
                body: MessagesPage(
                  kind: MessageKind.reposts,
                  mentionsOnly: true,
                  embedded: true,
                  embeddedCategory: MentionCategory.posts.index,
                  enableReturnToReading: false,
                  scroll: outerScroll,
                  cache: cache,
                  cacheUid: '1',
                  onLogin: () async {},
                  sessionGeneration: () => 0,
                  api: _api(),
                ),
              ),
            ),
          ),
        ),
      );

      await _until(
        tester,
        () => find.textContaining('@我的微博 #2000').evaluate().isNotEmpty,
      );

      final listView = find.descendant(
        of: find.byType(MessagesPage),
        matching: find.byType(ListView),
      );
      await tester.drag(listView.first, const Offset(0, -1100));
      await tester.pumpAndSettle();
      await tester.drag(listView.first, const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('messages-return-pill')), findsNothing);

      await _statusBarTap(tester);
      expect(outerScroll.offset, 0);
      expect(find.byKey(const ValueKey('messages-return-pill')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
