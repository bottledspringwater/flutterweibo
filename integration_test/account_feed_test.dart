// Run with flutter test --no-uninstall to preserve installed app data.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/main.dart' as app;
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/session/web_session.dart';

// Uses the existing native cookie store. Never logs credentials or post contents.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('restores existing login and opens the following homepage',
      (tester) async {
    Future<void> waitUntil(bool Function() done) async {
      for (var n = 0; n < 240 && !done(); n++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump();
      }
      expect(done(), isTrue,
          reason: 'Account or following feed did not become ready');
    }

    for (var launch = 0; launch < 2; launch++) {
      app.main();
      await tester.pump();
      await tester.tap(find.text('我的'));
      await tester.pump();
      const states = ['已登录', '登录后查看关注动态', '登录状态暂未确认，已保留凭证'];
      await waitUntil(
          () => states.any((text) => find.text(text).evaluate().isNotEmpty));
      if (find.text('已登录').evaluate().isEmpty) {
        final cookies =
            await tester.runAsync(() => NativeSessionCookieStore().read(null));
        debugPrint('ACCOUNT_STORE count=${cookies?.length} '
            'hasSUB=${cookies?.any((cookie) => cookie.name == "SUB")} '
            'sessionOnly=${cookies?.where((cookie) => cookie.isSessionOnly == true).length}');
      }
      expect(find.text('已登录'), findsOneWidget,
          reason:
              'Account state: ${states.where((text) => find.text(text).evaluate().isNotEmpty).join()}');
      await tester.tap(find.text('首页'));
      await tester.pump();
      await tester.tap(find.text('全部关注'));
      await tester.pump(const Duration(milliseconds: 500));
      final finder = find
          .byWidgetPredicate((w) => w is FeedList && w.storageKey == 'feed-2');
      await waitUntil(() =>
          finder.evaluate().isNotEmpty &&
          tester.widget<FeedList>(finder).controller.attempted &&
          !tester.widget<FeedList>(finder).controller.loading);
      final feed = tester.widget<FeedList>(finder).controller;
      expect(feed.error, isNull);
      debugPrint(
          'ACCOUNT_FEED launch=$launch authenticated=true posts=${feed.posts.length}');
      if (launch == 0 && feed.hasMore) {
        await tester.runAsync(feed.loadMore);
        await tester.pump();
        expect(feed.error, isNull);
        debugPrint(
            'ACCOUNT_FEED pagination pages=${feed.loadedPages} posts=${feed.posts.length}');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
