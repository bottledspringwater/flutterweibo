// Preserve login with --no-uninstall. Logs shapes/counts only, never values.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

Object shape(Object? value, [int depth = 0]) {
  if (value == null) return 'null';
  if (value is List)
    return {
      'length': value.length,
      if (value.isNotEmpty && depth < 3) 'first': shape(value.first, depth + 1)
    };
  if (value is Map && depth < 3)
    return {
      for (final key in [
        'ok',
        'data',
        'comments',
        'statuses',
        'list',
        'items',
        'cards',
        'maxPage',
        'max_id',
        'total_number',
        'user',
        'status',
        'id',
        'mid',
        'text',
        'retweeted_status'
      ])
        if (value.containsKey(key)) key: shape(value[key], depth + 1)
    };
  return value.runtimeType.toString();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('inspect received message response shapes', (tester) async {
    await tester.runAsync(() async {
      final session = WebSession();
      final transport = WeiboTransport(session);
      final desktop = WebSession(site: WeiboSite.desktop);
      final desktopTransport = WeiboTransport(desktop);
      try {
        final api = MessagesApi(
            getDesktopJson: desktopTransport.getJson,
            getJson: (uri) async {
              final json = await transport.getJson(uri);
              debugPrint(
                  'MESSAGE_SHAPE path=${uri.path} ok=${json['ok'] == 1} dataFalse=${json['data'] == false} shape=${shape(json)}');
              return json;
            });
        for (final kind in MessageKind.values) {
          final page = await api.fetch(kind, 1);
          debugPrint(
              'MESSAGE_PARSED kind=${kind.name} count=${page.items.length} hasMore=${page.hasMore}');
        }
      } finally {
        desktopTransport.close();
        desktop.dispose();
        transport.close();
        session.dispose();
      }
    });
  });
}
