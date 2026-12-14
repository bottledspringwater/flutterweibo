// Run with flutter test --no-uninstall to preserve installed app data.
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/cookie_backup.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';

// Run once to seed, cold boot device, run again to verify. Isolated storage keys
// and a synthetic cookie only; never replaces or clears the user's login.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('secure cookie survives device cold boot', (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      for (final site in WeiboSite.values) {
        final backup =
            SecureCookieBackup(site, keyPrefix: 'weibo.test.restart');
        final saved = await backup.read();
        if (const String.fromEnvironment('COOKIE_TEST_PHASE',
                defaultValue: 'seed') ==
            'seed') {
          await backup.write([
            Cookie(
                name: '__weibo_restart_probe',
                value: 'synthetic',
                domain: site.host,
                path: '/',
                isSecure: true,
                isHttpOnly: true)
          ]);
          expect((await backup.read()).length, 1);
          debugPrint(
              'SECURE_RESTART site=${site.name} phase=seed success=true');
        } else {
          expect(saved.any((cookie) => cookie.name == '__weibo_restart_probe'),
              isTrue,
              reason: 'Saved test Cookie missing after cold boot');
          final session = WebSession(site: site, backup: backup);
          try {
            await session.restore();
            expect(session.restoreFailed, isFalse);
            expect(
                session.snapshot.cookieHeader
                    .contains('__weibo_restart_probe=synthetic'),
                isTrue);
            expect(session.persistenceFailed, isFalse);
            debugPrint(
                'SECURE_RESTART site=${site.name} phase=restore success=true');
          } finally {
            session.dispose();
            await CookieManager.instance().deleteCookie(
                url: WebUri(site.origin),
                name: '__weibo_restart_probe',
                domain: site.host,
                path: '/');
            await backup.clear();
          }
        }
      }
    });
  });
}
