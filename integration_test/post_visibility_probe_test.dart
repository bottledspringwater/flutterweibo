// Read-only: verifies own-post visibility metadata, never modifies or publishes.
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'inbox_identity_diagnostic_test.dart' as probe;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('read own desktop visibility metadata without private output',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    await tester.runAsync(() async {
      final mobile = WebSession(),
          desktop = WebSession(site: WeiboSite.desktop);
      try {
        await mobile.restore();
        await desktop.restore();
        final config = await probe.read(mobile, '/api/config');
        final data = config?['data'];
        expect(data is Map && data['login'] == true, isTrue);
        final uid = '${(data as Map)['uid']}';
        final identity = await probe
            .read(desktop, '/ajax/statuses/config', query: {'type': 'uid'});
        expect('${identity?['data']}', uid);
        final json = await probe.read(desktop, '/ajax/statuses/mymblog',
            query: {'uid': uid, 'page': '1', 'feature': '0'});
        final rows = json?['data'] is Map
            ? json!['data']['list'] ?? json['data']['statuses']
            : json?['statuses'];
        expect(rows, isA<List>());
        var sampled = 0;
        for (final row in (rows as List).whereType<Map>().take(3)) {
          final id = '${row['idstr'] ?? row['id']}';
          final post = await probe
              .read(desktop, '/ajax/statuses/show', query: {'id': id});
          expect(post, isA<Map>());
          final raw = post!;
          expect('${raw['idstr'] ?? raw['id']}', id);
          expect('${raw['user']?['idstr'] ?? raw['user']?['id']}', uid);
          final flags = <String, Object?>{};
          for (final key in [
            'isTop',
            'is_top',
            'showFastRepost',
            'fast_repost',
            'in_audit',
            'after_audit',
            'is_paid',
            'isLongText'
          ]) {
            final value = raw[key];
            if (value == null || value is num || value is bool)
              flags[key] = value;
          }
          debugPrint(
              'POST_VISIBILITY_READ sample=${++sampled} visible=${raw['visible']} flags=$flags');
        }
        expect(sampled, greaterThan(0));
      } finally {
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
