// Bounded, read-only source diagnosis. Preserve installed data with --no-uninstall.
// Logs contain counts and booleans only, never account IDs or post content.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/profile/subscriptions_api.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const sampleName = String.fromEnvironment('SUBSCRIPTION_DIAG_NAME');
  testWidgets('diagnose installed subscription source membership',
      (tester) async {
    final mobile = WebSession(), desktop = WebSession(site: WeiboSite.desktop);
    final mt = WeiboTransport(mobile), dt = WeiboTransport(desktop);
    final account = AccountSession(session: mobile, getJson: mt.getJson);
    SubscriptionStore? store;
    try {
      await tester.runAsync(() async {
        await account.restore();
        expect(account.isLoggedIn, isTrue,
            reason: 'Use the existing session; never re-login automatically');
        final uid = account.uid!;
        store = SubscriptionStore(uid: uid);
        await store!.initialize();
        final api = SubscriptionsApi(
            uid: uid,
            getJson: (uri) => (uri.host == 'weibo.com' ? dt : mt).getJson(uri),
            post: (_, __) async => throw StateError('Read-only diagnosis'));
        final local = store!.users.map((user) => user.id).toSet();
        debugPrint('SUBSCRIPTION_SOURCE selected=${local.length} '
            'includeSpecial=${store!.includeSpecial}');
        for (final target in local.take(5)) {
          FeedCursor? cursor;
          for (var page = 0; page < 3; page++) {
            final result = await api.authorPosts(target, cursor);
            debugPrint('SUBSCRIPTION_SOURCE authorPage=$page '
                'posts=${result.posts.length} '
                'foreign=${result.posts.where((post) => post.authorUid != target).length} '
                'samplePresent=${result.posts.any((post) => sampleName.isNotEmpty && post.author == sampleName)}');
            cursor = result.next;
            if (cursor == null) break;
          }
        }
        if (store!.includeSpecial) {
          FeedCursor? cursor;
          for (var page = 0; page < 2; page++) {
            final result = await api.specialPosts(cursor);
            final matches = result.posts.where(
                (post) => sampleName.isNotEmpty && post.author == sampleName);
            debugPrint('SUBSCRIPTION_SOURCE specialPage=$page '
                'posts=${result.posts.length} samplePresent=${matches.isNotEmpty}');
            for (final post in matches.take(1)) {
              final target = post.authorUid;
              if (target != null) {
                final special = await api.specialStatus(target);
                debugPrint(
                    'SUBSCRIPTION_SOURCE sampleLocal=${local.contains(target)} '
                    'sampleSpecial=$special');
              }
            }
            cursor = result.next;
            if (cursor == null) break;
          }
        }
      });
    } finally {
      store?.dispose();
      account.dispose();
      mt.close();
      dt.close();
      mobile.dispose();
      desktop.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
