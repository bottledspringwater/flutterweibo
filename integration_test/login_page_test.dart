// Never uninstall the installed app or erase its real session during this test.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/main.dart' as app;
import 'package:flutterweibo/session/session_page.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('native mobile login page has no manual cookie button',
      (tester) async {
    Future<void> tick() async {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump();
    }

    app.main();
    await tester.pump();
    await tester.tap(find.text('我的'));
    await tester.pump();
    await tester.tap(find.text('登录与账号'));
    await tester.pump(const Duration(milliseconds: 500));
    // The parent first drains pending cookie writes before pushing the route.
    // Do not mistake that asynchronous preparation for an automatic return.
    for (var n = 0;
        n < 120 && find.byType(SessionPage).evaluate().isEmpty;
        n++) {
      await tick();
    }
    expect(find.byType(SessionPage), findsOneWidget,
        reason: 'Login route must open first');
    var sawWebView = false;
    for (var n = 0; n < 100; n++) {
      await tick();
      expect(find.text('保存会话并返回'), findsNothing);
      if (find.byType(SessionPage).evaluate().isEmpty) break;
      final web = find.byType(InAppWebView);
      if (web.evaluate().isNotEmpty) {
        sawWebView = true;
        expect(
            tester
                .widget<InAppWebView>(web)
                .platform
                .params
                .initialUrlRequest
                ?.url
                .toString(),
            'https://m.weibo.cn/');
      }
    }
    if (find.byType(SessionPage).evaluate().isEmpty) {
      debugPrint('LOGIN_PAGE returnedAutomatically=true');
      // Auto-return must be corroborated by the parent identity validation.
      for (var n = 0; n < 100 && find.text('已登录').evaluate().isEmpty; n++) {
        await tick();
      }
      expect(find.text('已登录'), findsOneWidget);
    } else {
      expect(sawWebView, true,
          reason: 'The native login WebView must become ready');
      expect(find.text('微博登录'), findsOneWidget);
      debugPrint(
          'LOGIN_PAGE returnedAutomatically=false; no verified existing login');
      await tester.tap(find.byType(BackButton));
      for (var n = 0;
          n < 20 && find.byType(SessionPage).evaluate().isNotEmpty;
          n++) {
        await tick();
      }
      expect(find.byType(SessionPage), findsNothing);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
