import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

// Isolated HTML fixture: no login request, credentials, or real cookie mutation.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('login identity script returns native booleans on this platform',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final script = await rootBundle.loadString('assets/login_status.js');
      final loaded = Completer<InAppWebViewController>();
      final web = HeadlessInAppWebView(
        initialData: InAppWebViewInitialData(
            data:
                '<!doctype html><html><body>Login detection test</body></html>',
            baseUrl: WebUri('https://m.weibo.cn/')),
        onLoadStop: (controller, _) {
          if (!loaded.isCompleted) loaded.complete(controller);
        },
      );
      try {
        await web.run();
        final controller =
            await loaded.future.timeout(const Duration(seconds: 20));
        for (final authenticated in [false, true]) {
          final result = await controller.callAsyncJavaScript(
            functionBody:
                'const fetch = async () => ({status: 200, json: async () => ({ok: 1, data: {login: $authenticated, uid: "123"}})});\n$script',
            arguments: {
              'origin': 'https://m.weibo.cn',
              'path': '/api/config',
              'mobile': true
            },
          ).timeout(const Duration(seconds: 20));
          expect(result?.error, null);
          expect(result?.value, authenticated);
        }
      } finally {
        await web.dispose();
      }
    });
  });
}
