import 'package:flutterweibo/l10n/ui_text.dart';
// Use --no-uninstall. Existing app cookies only; no login or interaction writes.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/session/account_session.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('saved app session renders the three real comment categories',
      (tester) async {
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    final mobile = WebSession();
    final desktop = WebSession(site: WeiboSite.desktop);
    final mt = WeiboTransport(mobile);
    final dt = WeiboTransport(desktop);
    final account = AccountSession(session: mobile, getJson: mt.getJson);
    final results = <CommentCategory, MessagePage>{};
    try {
      await tester.runAsync(() async {
        await account.restore();
        expect(account.isLoggedIn, isTrue,
            reason: 'Existing app login required');
        // Read actual desktop identity independently, without supplying a UID.
        final identity = await dt.getJson(
            Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
        expect('${identity['data']}' == account.uid, isTrue,
            reason: 'Only the app account is used');
      });
      final api = _ObservedCommentsApi(results,
          getJson: mt.getJson,
          getDesktopJson: dt.getJson,
          expectedUid: () => account.uid);
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: MessagesPage(
              kind: MessageKind.comments,
              api: api,
              onLogin: () async {
                fail('This test must not sign in');
              },
              sessionGeneration: () =>
                  mobile.generation + desktop.generation)));
      for (final category in CommentCategory.values) {
        await tester
            .tap(find.text(translateUi(category.label, const Locale('zh'))));
        await tester.runAsync(() async {
          final deadline = DateTime.now().add(const Duration(seconds: 45));
          while (!results.containsKey(category) &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
          expect(results.containsKey(category), isTrue,
              reason: '${category.name} native request must complete');
        });
        await tester.pumpAndSettle();
        // The lazy list only mounts visible rows. Count the API result
        // separately and verify a row or the empty state is rendered.
        expect(find.byType(ListTile),
            results[category]!.items.isEmpty ? findsNothing : findsWidgets);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('重试'), findsNothing);
        debugPrint('COMMENT_CATEGORIES rendered=${category.name} '
            'count=${results[category]!.items.length}');
      }
      await tester.runAsync(() async {
        for (final category in CommentCategory.values) {
          final first = results[category]!;
          if (!first.hasMore) continue;
          final next = await api.fetch(MessageKind.comments, 2,
              commentCategory: category, cursor: first.nextCursor);
          debugPrint('COMMENT_CATEGORIES category=${category.name} '
              'page=2 count=${next.items.length} more=${next.hasMore}');
        }
      });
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

class _ObservedCommentsApi extends MessagesApi {
  _ObservedCommentsApi(this.results,
      {required super.getJson,
      required super.getDesktopJson,
      super.expectedUid});
  final Map<CommentCategory, MessagePage> results;
  @override
  Future<MessagePage> fetch(MessageKind kind, int page,
      {String? cursor,
      CommentCategory commentCategory = CommentCategory.received,
      MentionCategory mentionCategory = MentionCategory.posts}) async {
    final result = await super.fetch(kind, page,
        cursor: cursor,
        commentCategory: commentCategory,
        mentionCategory: mentionCategory);
    if (page == 1) results[commentCategory] = result;
    debugPrint('COMMENT_CATEGORIES category=${commentCategory.name} '
        'source=${result.source} count=${result.items.length} more=${result.hasMore}');
    return result;
  }
}
