// Read-only shape probe. Preserve the installed login with --no-uninstall.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'inbox_identity_diagnostic_test.dart' as probe;

void report(Object? value, String path, [int depth = 0]) {
  if (depth > 5) return;
  if (value is Map) {
    for (final entry in value.entries) {
      final key = '${entry.key}';
      if (!RegExp(r'^[a-zA-Z_]+$').hasMatch(key)) continue;
      if (RegExp(r'count|total|attitude|repost|comment|like|popular')
          .hasMatch(key)) {
        final v = entry.value;
        debugPrint(
            'PROFILE_FIELD $path.$key type=${v.runtimeType}${v is num ? ' value=$v' : ''}');
      }
      if (entry.value is Map || entry.value is List)
        report(entry.value, '$path.$key', depth + 1);
    }
  } else if (value is List) {
    for (final item in value.take(8)) {
      report(item, '$path[]', depth + 1);
    }
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'inspect authenticated profile counter fields without personal output',
      (tester) async {
    await tester.runAsync(() async {
      final mobile = WebSession();
      final desktop = WebSession(site: WeiboSite.desktop);
      try {
        await mobile.restore();
        await desktop.restore();
        final config = await probe.read(mobile, '/api/config');
        final data = config?['data'];
        final uid = data is Map ? '${data['uid'] ?? ''}' : '';
        expect(RegExp(r'^[1-9]\d*$').hasMatch(uid), true,
            reason: 'Mobile identity must be available for profile probe');
        for (final path in ['/api/container/getIndex', '/api/users/show']) {
          final json = await probe.read(mobile, path,
              query: path.endsWith('getIndex')
                  ? {'type': 'uid', 'value': uid}
                  : {'uid': uid});
          debugPrint(
              'PROFILE mobile path=$path ok=${json?['ok']} http=${json?['http']}');
          report(json?['data'], 'mobile');
        }
        final json = await probe
            .read(desktop, '/ajax/profile/info', query: {'uid': uid});
        debugPrint('PROFILE desktop ok=${json?['ok']} http=${json?['http']}');
        report(json?['data'], 'desktop');
      } finally {
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
