// Always use --no-uninstall: native login data must survive integration tests.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/main.dart' as app;
import 'package:flutterweibo/feed/feed_list.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('following feeds restore and paginate independently',
      (tester) async {
    Future<void> waitUntil(bool Function() ready) async {
      for (var n = 0; n < 260 && !ready(); n++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump();
      }
      expect(ready(), true, reason: 'Timed out waiting for feed');
    }

    app.main();
    await tester.pump();
    final menu = find.byTooltip('切换信息流');
    await waitUntil(() => menu.evaluate().isNotEmpty);
    await waitUntil(() => find.text('最新微博').evaluate().isNotEmpty);
    final failures = <String>[];
    for (final index in [2, 3]) {
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(
          CheckedPopupMenuItem<int>, index == 2 ? '全部关注' : '最新微博'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      final finder = find.byWidgetPredicate(
          (w) => w is FeedList && w.storageKey == 'feed-$index');
      await waitUntil(() => finder.evaluate().isNotEmpty);
      final feed = tester.widget<FeedList>(finder).controller;
      await tester.runAsync(feed.refresh);
      await tester.pump();
      debugPrint(
          'HOME_FEED index=$index posts=${feed.posts.length} error=${feed.error?.message} hasMore=${feed.hasMore}');
      if (feed.error != null || feed.posts.isEmpty) {
        failures.add('feed $index: ${feed.error?.message ?? "empty"}');
        continue;
      }
      while (feed.hasMore && feed.loadedPages < 3) {
        final before = feed.posts.length;
        await tester.runAsync(feed.loadMore);
        await tester.pump();
        debugPrint(
            'HOME_PAGE index=$index posts=${feed.posts.length} pages=${feed.loadedPages} error=${feed.error?.message}');
        if (feed.error != null || feed.posts.length <= before) {
          failures.add('pagination $index failed or returned no new posts');
          break;
        }
      }
    }
    expect(failures, isEmpty, reason: failures.join('; '));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
