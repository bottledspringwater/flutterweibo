// Run with --no-uninstall. No login, cookie deletion or social writes.
// A successful diagnostic run does not by itself verify comment availability.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

void record(String stage, Map<String, Object?> facts) =>
    debugPrint('COMMENT_INIT ${jsonEncode({'stage': stage, ...facts})}');

Map<String, Object?> shape(Map<String, dynamic> json) {
  final data = json['data'];
  final rows = data is List
      ? data
      : data is Map
          ? data['comments'] ?? data['data']
          : null;
  return {
    'ok': json['ok'] is num || json['ok'] is bool ? json['ok'] : null,
    'errorCode': json['error_code'] is num ? json['error_code'] : null,
    'dataFalse': data == false,
    'rows': rows is List ? rows.length : null,
    'login': data is Map && data['login'] is bool ? data['login'] : null,
  };
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('record cold native comments before loading any website',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      var authenticated = false;
      for (final site in WeiboSite.values) {
        final store = NativeSessionCookieStore(site: site);
        final nativeBefore = await store.read(null);
        // Keep platform secure backup enabled by using the production default.
        final session = WebSession(site: site);
        final transport = WeiboTransport(session);
        try {
          await session.restore();
          record('restore', {
            'site': site.name,
            'nativeCookiesBefore': nativeBefore.length,
            'usableCookiesAfter': session.cookieCount,
            'restoreFailed': session.restoreFailed,
            'persistenceFailed': session.persistenceFailed,
          });
          if (!session.hasCookies || session.restoreFailed) continue;
          final identity = await transport.getJson(site == WeiboSite.mobile
              ? Uri.https(site.host, '/api/config')
              : Uri.https(site.host, '/ajax/statuses/config', {'type': 'uid'}));
          final data = identity['data'];
          final loggedIn = site == WeiboSite.mobile
              ? data is Map && [true, 1, '1'].contains(data['login'])
              : RegExp(r'^[1-9]\d*$').hasMatch('$data');
          authenticated |= loggedIn;
          record('identity', {
            'site': site.name,
            'http': transport.lastStatusCode,
            'authenticated': loggedIn,
            ...shape(identity),
          });
          if (!loggedIn) continue;
          final json = await transport.getJson(site == WeiboSite.mobile
              ? Uri.https(site.host, '/message/cmt', {'page': '1'})
              : Uri.https(site.host, '/ajax/message/cmt'));
          record('native-before-webpage', {
            'site': site.name,
            'http': transport.lastStatusCode,
            ...shape(json),
          });
        } finally {
          transport.close();
          session.dispose();
        }
      }
      expect(authenticated, isTrue,
          reason: 'A saved authenticated App session is required; '
              'this probe never signs in or clears credentials.');
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
