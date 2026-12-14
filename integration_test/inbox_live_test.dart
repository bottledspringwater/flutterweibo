import 'package:flutterweibo/l10n/ui_text.dart';
// Run with --no-uninstall: never delete or replace a real login for this test.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/main.dart' as app;
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final observed = <MessageKind, int>{};
  testWidgets(
      'live inbox matches rows from the selected source, including zero',
      (tester) async {
    await tester.runAsync(() async {
      final mobile = WebSession();
      final desktop = WebSession(site: WeiboSite.desktop);
      final mt = WeiboTransport(mobile);
      final dt = WeiboTransport(desktop);
      final account = AccountSession(session: mobile, getJson: mt.getJson);
      try {
        await account.restore();
        for (final kind in MessageKind.values) {
          final expectedBySource = <String, List<String>?>{};
          Future<Map<String, dynamic>> capture(Uri uri) async {
            final isMobile = uri.host == 'm.weibo.cn';
            final json = await (isMobile ? mt : dt).getJson(uri);
            if (uri.path.endsWith('/config')) return json;
            final data = json['data'];
            final key = isMobile
                ? 'data'
                : switch (kind) {
                    MessageKind.comments => 'comments',
                    MessageKind.reposts => 'statuses',
                    MessageKind.likes => 'attitudes',
                  };
            final rows = data is List
                ? data
                : data is Map
                    ? data[key]
                    : null;
            expectedBySource[isMobile ? 'mobile' : 'desktop'] = rows is List
                ? [
                    for (final row in rows)
                      if (row is Map &&
                          (kind != MessageKind.reposts ||
                              row['retweeted_status'] is Map &&
                                  (row['retweeted_status'] as Map).isNotEmpty))
                        '${row['idstr'] ?? row['id'] ?? row['mid']}:${row['user']['idstr'] ?? row['user']['id']}'
                  ]
                : null;
            return json;
          }

          final api = MessagesApi(
              getJson: capture,
              getDesktopJson: capture,
              expectedUid: () => account.uid);
          final first = await api.fetch(kind, 1);
          expect(expectedBySource[first.source], isNotNull,
              reason: 'Must observe an actual message list, not assume empty');
          expect(first.items.map((e) => e.id).toList(),
              expectedBySource[first.source]);
          observed[kind] = first.items.length;
          debugPrint(
              'INBOX_LIVE kind=${kind.name} source=${first.source} first=${first.items.length} more=${first.hasMore}');
          if (first.hasMore) {
            final second = await api.fetch(kind, 2, cursor: first.nextCursor);
            expect(expectedBySource[second.source], isNotNull);
            expect(second.items.map((e) => e.id).toList(),
                expectedBySource[second.source]);
            debugPrint(
                'INBOX_LIVE kind=${kind.name} source=${second.source} second=${second.items.length}');
          }
        }
      } finally {
        account.dispose();
        mt.close();
        dt.close();
        mobile.dispose();
        desktop.dispose();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 4)));

  testWidgets(
      'actual app renders the observed inbox or its legitimate empty state',
      (tester) async {
    expect(observed.length, MessageKind.values.length);
    app.main();
    await tester.pump();
    await tester.tap(find.text('消息'));
    await tester.pumpAndSettle();
    for (final kind in MessageKind.values) {
      await tester.tap(find.text(translateUi(kind.label, const Locale('zh'))));
      await tester.pump();
      final rows = find.descendant(
          of: find.byType(MessagesPage), matching: find.byType(ListTile));
      for (var i = 0; i < 240; i++) {
        if (rows.evaluate().isNotEmpty ||
            find.text('本次尚未读取到消息').evaluate().isNotEmpty ||
            find.text('重试').evaluate().isNotEmpty) break;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump();
      }
      expect(find.text('重试'), findsNothing);
      if (observed[kind] == 0) {
        expect(find.text('本次尚未读取到消息'), findsOneWidget);
      } else {
        expect(rows, findsWidgets);
      }
      debugPrint(
          'INBOX_UI kind=${kind.name} visibleRows=${rows.evaluate().length} empty=${observed[kind] == 0}');
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, timeout: const Timeout(Duration(minutes: 4)));
}
