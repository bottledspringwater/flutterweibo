// Preserve the installed session: run with --no-uninstall.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/account_session.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('real profile metrics render without placeholder totals',
      (tester) async {
    final mobile = WebSession();
    final desktop = WebSession(site: WeiboSite.desktop);
    final mt = WeiboTransport(mobile), dt = WeiboTransport(desktop);
    final account = AccountSession(session: mobile, getJson: mt.getJson);
    Future<Map<String, dynamic>> getJson(Uri uri) =>
        (uri.host == 'weibo.com' ? dt : mt).getJson(uri);
    try {
      await tester.runAsync(account.restore);
      expect(account.uid, isNotNull);
      final api = ProfileApi(getJson: getJson);
      final profile = (await tester.runAsync(() => api.fetch(account.uid!)))!;
      final total =
          await tester.runAsync(() => api.fetchEngagement(account.uid!));
      expect(total, isNotNull, reason: 'Require real aggregate field');
      await tester.pumpWidget(
          MaterialApp(home: ProfilePage(uid: account.uid!, getJson: getJson)));
      final target = find.bySemanticsLabel('转评赞 $total');
      for (var i = 0; i < 200 && target.evaluate().isEmpty; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)));
        await tester.pump();
      }
      expect(target, findsOneWidget);
      expect(
          find.bySemanticsLabel(
              '粉丝 ${profile.followersDisplay ?? profile.followers ?? '—'}'),
          findsOneWidget);
      expect(find.bySemanticsLabel('关注 ${profile.following ?? '—'}'),
          findsOneWidget);
      debugPrint('PROFILE_LIVE mobile counts and desktop aggregate rendered');
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      account.dispose();
      mt.close();
      dt.close();
      mobile.dispose();
      desktop.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
