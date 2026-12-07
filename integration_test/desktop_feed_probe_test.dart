// Run with flutter test --no-uninstall to preserve installed app data.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';

// Bounded read-only probe: no credentials, bodies, or identifiers in logs.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('probe desktop timeline', (tester) async {
    await tester.runAsync(() async {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20);
      final seen = <String>{};
      DateTime? previous;
      var cursor = '0';
      try {
        for (var page = 1; page <= 2; page++) {
          final uri = Uri.https('weibo.com', '/ajax/feed/friendstimeline',
              {'count': '20', 'max_id': cursor});
          final cookies = await CookieManager.instance()
              .getCookies(url: WebUri(uri.toString()));
          debugPrint('DESKTOP_PROBE page=$page cookies=${cookies.length}');
          final request =
              await client.getUrl(uri).timeout(const Duration(seconds: 20));
          request.followRedirects = false;
          request.headers.set(
              'Cookie', cookies.map((c) => '${c.name}=${c.value}').join('; '));
          request.headers.set('User-Agent',
              'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36');
          request.headers.set('Referer', 'https://weibo.com/');
          request.headers.set('Accept', 'application/json');
          request.headers.set('X-Requested-With', 'XMLHttpRequest');
          final xsrf = cookies.where((c) => c.name == 'XSRF-TOKEN');
          if (xsrf.isNotEmpty)
            request.headers.set('X-XSRF-TOKEN', xsrf.first.value);
          final response =
              await request.close().timeout(const Duration(seconds: 20));
          final body = await response
              .transform(utf8.decoder)
              .join()
              .timeout(const Duration(seconds: 20));
          debugPrint('DESKTOP_PROBE page=$page http=${response.statusCode}');
          if (response.statusCode != 200) break;
          dynamic decoded;
          try {
            decoded = jsonDecode(body);
          } on FormatException {
            debugPrint('DESKTOP_PROBE json=false');
            break;
          }
          if (decoded is! Map) break;
          final ok = decoded['ok'];
          debugPrint('DESKTOP_PROBE ok=${ok is num ? ok : "nonNumeric"}');
          if (ok != 1) break;
          final data =
              decoded['data'] is Map ? decoded['data'] as Map : decoded;
          final statuses = data['statuses'];
          if (statuses is! List) {
            debugPrint('DESKTOP_PROBE statuses=false');
            break;
          }
          var unknown = 0, inversions = 0, duplicates = 0;
          for (final post in statuses.whereType<Map>()) {
            final id = '${post['idstr'] ?? post['id'] ?? ''}';
            if (id.isNotEmpty && !seen.add(id)) duplicates++;
            final time = parseWeiboTime('${post['created_at'] ?? ''}');
            if (time == null) {
              unknown++;
              continue;
            }
            if (previous != null && time.isAfter(previous)) inversions++;
            previous = time;
          }
          final next = '${data['max_id'] ?? ''}';
          debugPrint(
              'DESKTOP_PROBE page=$page posts=${statuses.length} unknownTimes=$unknown inversions=$inversions duplicates=$duplicates hasNext=${next.isNotEmpty && next != "0" && next != cursor}');
          if (statuses.isEmpty || next.isEmpty || next == '0' || next == cursor)
            break;
          cursor = next;
        }
      } finally {
        client.close(force: true);
      }
    });
  }, timeout: const Timeout(Duration(minutes: 2)));
}
