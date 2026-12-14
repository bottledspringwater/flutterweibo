import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/main.dart' as app;
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/session/web_session.dart';

// Opt-in live test on a signed-out simulator. Always use --no-uninstall.
// Set REQUIRE_FRESH_GUEST for a first-launch cookie acquisition check.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const requireNewPages = bool.fromEnvironment('REQUIRE_NEW_PAGES');
  const requireFresh = bool.fromEnvironment('REQUIRE_FRESH_GUEST');
  const hotOnly = bool.fromEnvironment('HOT_STARTUP_ONLY');

  testWidgets('starts hot feed as a guest without manually opening the WebView',
      (tester) async {
    Future<void> tick() async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
    }

    Future<void> waitUntil(bool Function() ready, int seconds) async {
      for (var i = 0; i < seconds * 4 && !ready(); i++) {
        await tick();
      }
      expect(ready(), isTrue,
          reason: 'Timed out waiting for native/network work');
    }

    final session = WebSession();
    addTearDown(session.dispose);
    if (requireFresh) {
      expect(await tester.runAsync(session.restore), isFalse,
          reason: 'Use a separate simulator with no saved Weibo session.');
    }
    app.main();
    await tester.pump();
    final failures = <String>[];
    for (final index in hotOnly ? [1] : [1, 0]) {
      final name = index == 0 ? '推荐' : '热点';
      if (index == 0) {
        await tester.tap(find.byTooltip('切换信息流'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, name));
        await tester.pumpAndSettle();
      } else {
        expect(
            find.descendant(of: find.byType(AppBar), matching: find.text(name)),
            findsOneWidget);
      }
      final finder = find.byWidgetPredicate(
          (widget) => widget is FeedList && widget.storageKey == 'feed-$index',
          skipOffstage: false);
      final controller = tester.widget<FeedList>(finder).controller;
      await waitUntil(() => controller.attempted && !controller.loading, 65);
      final cookiesReady = await tester.runAsync(session.restore) ?? false;
      debugPrint('LIVE_GUEST cookies=$cookiesReady hotDefault=${index == 1} '
          'posts=${controller.posts.length} error=${controller.error != null}');
      expect(cookiesReady, isTrue, reason: 'No visitor cookies were saved.');
      expect(find.byType(InAppWebView), findsNothing);
      if (controller.error != null || controller.posts.isEmpty) {
        failures.add('$name: ${controller.error?.message ?? "没有微博"}');
        debugPrint('LIVE_FEED ${Platform.operatingSystem} $name failed: '
            '${controller.error == null ? "empty" : "request failed"}');
        continue;
      }
      final firstIds = controller.posts.map((post) => post.id).toSet();
      debugPrint('LIVE_FEED ${Platform.operatingSystem} $name '
          'first=${firstIds.length} more=${controller.hasMore} webview=closed');
      if (hotOnly) break;
      if (!controller.hasMore) {
        debugPrint('LIVE_PAGING $name: server supplied no next page');
        if (requireNewPages) failures.add('$name: 接口没有提供下一页');
        continue;
      }
      final cursor = controller.nextCursor;
      await tester.runAsync(controller.loadMore);
      await tester.pump();
      if (controller.error != null) {
        // An access requirement must preserve the visible posts and retry cursor.
        expect(controller.posts.map((post) => post.id).toSet(), firstIds);
        expect(controller.nextCursor?.sameAs(cursor), isTrue);
        if (!controller.error!.needsSession || requireNewPages) {
          failures.add('$name 下一页: ${controller.error!.message}');
        }
        debugPrint('LIVE_PAGING $name: session required, previous posts kept');
      } else if (controller.posts.length <= firstIds.length) {
        expect(controller.hasMore, isFalse,
            reason: 'Repeated content must not keep loading automatically');
        if (requireNewPages) failures.add('$name 下一页: 没有新增微博');
        debugPrint('LIVE_PAGING $name: repeated page, stopped');
      } else {
        debugPrint('LIVE_PAGING $name: new posts received');
      }
      expect(controller.posts.map((post) => post.id).toSet().length,
          controller.posts.length,
          reason: 'Duplicate posts across pages');
      debugPrint('LIVE_FEED ${Platform.operatingSystem} $name '
          'total=${controller.posts.length} pages=${controller.loadedPages}');
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
    expect(find.byType(InAppWebView), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
