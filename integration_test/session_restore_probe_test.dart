// Run with flutter test --no-uninstall to preserve installed app data.
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('compare native cookie restore before and after WebView',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final session = WebSession();
      final transport = WeiboTransport(session);
      Future<void> report(String stage) async {
        await session.restore();
        debugPrint('RESTORE_PROBE stage=$stage cookies=${session.cookieCount}');
        if (session.hasCookies) {
          final json =
              await transport.getJson(Uri.https('m.weibo.cn', '/api/config'));
          final data = json['data'];
          debugPrint(
              'RESTORE_PROBE stage=$stage login=${data is Map && data['login'] == true}');
        }
      }

      final done = Completer<void>();
      final web = HeadlessInAppWebView(
        initialUrlRequest: URLRequest(url: WebUri('https://m.weibo.cn/')),
        onLoadStop: (controller, url) {
          if (url?.host == 'm.weibo.cn' && !done.isCompleted) done.complete();
        },
      );
      try {
        await report('before');
        await web.run();
        await done.future.timeout(const Duration(seconds: 25));
        await report('after');
      } finally {
        await web.dispose();
        transport.close();
        session.dispose();
      }
    });
  });
}
