// Native acceptance using existing app data, never target history or a send.
// Opt in: --dart-define=ALLOW_EXISTING_SERVICE_CACHE_CHECK=true --no-uninstall.
// User deferred actual opening acceptance on 2026-11-29; run only after a new
// explicit request for that device check, not as routine completion work.
import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/message_cache.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'inbox_identity_diagnostic_test.dart' as probe;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'existing native service cache opens and resumes without history transport',
      (tester) async {
    web.PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    final session = WebSession();
    ReadingStore? reading;
    AppLifecycleListener? lifecycle;
    try {
      final data = await tester.runAsync(() async {
        await session.restore();
        final config = await probe.read(session, '/api/config');
        expect(config?['data']?['login'], true);
        final owner = '${config!['data']['uid']}';
        reading = ReadingStore()..owner.value = owner;
        final cache = MessageCache(reading: reading);
        final chats = await cache.conversations(owner, false).read();
        final chat = chats.singleWhere((c) => !c.group && c.id == '2016713117');
        final saved = await cache.thread(owner, chat).read();
        expect(saved, isNotEmpty);
        return (owner: owner, cache: cache, chat: chat, count: saved.length);
      });
      expect(data, isNotNull);
      var historyReads = 0;
      final api = ChatApi(
          uid: data!.owner,
          sendText: (_, __) async => throw StateError('No send'),
          getJson: (_) async {
            historyReads++;
            throw StateError('Native acceptance forbids target history');
          });
      final resumed = Completer<void>();
      final navigator = GlobalKey<NavigatorState>();
      var paused = false;
      lifecycle = AppLifecycleListener(onPause: () {
        paused = true;
      }, onResume: () {
        if (paused && !resumed.isCompleted) resumed.complete();
      });
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigator,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: Builder(
            builder: (context) => Scaffold(
                    body: Center(
                        child: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                          builder: (_) => ChatThread(
                              api: api, chat: data.chat, cache: data.cache))),
                  child: const Text('打开客服'),
                )))),
      ));
      Future<void> opened() async {
        await tester.tap(find.text('打开客服'));
        await tester.pumpAndSettle();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 500)));
        await tester.pumpAndSettle();
        // The cached boundary is at the old end and may be offscreen. Assert
        // actual visible message rendering, not an offscreen footer label.
        expect(find.byType(EmojiText), findsWidgets);
        expect(historyReads, 0);
      }

      await opened();
      debugPrint(
          'SERVICE_CACHE_NATIVE opened cached=${data.count} historyReads=$historyReads READY_FOR_BACKGROUND');
      final didResume = await tester.runAsync(() async {
        await resumed.future.timeout(const Duration(minutes: 2));
        return true;
      });
      // runAsync reports exceptions and returns null. Do not print a successful
      // resume or continue navigation after a native lifecycle timeout.
      expect(didResume, isTrue,
          reason: 'Native pause and resume did not finish');
      await tester.pumpAndSettle();
      expect(historyReads, 0);
      debugPrint('SERVICE_CACHE_NATIVE resumed historyReads=$historyReads');
      // material_ui owns the app's back button, so flutter_test.pageBack's
      // stock Flutter widget-type lookup does not apply to this host.
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      await opened();
      expect(historyReads, 0);
      debugPrint('SERVICE_CACHE_NATIVE reopened historyReads=$historyReads');
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      lifecycle?.dispose();
      reading?.dispose();
      session.dispose();
    }
  },
      timeout: const Timeout(Duration(minutes: 4)),
      skip: !const bool.fromEnvironment('ALLOW_EXISTING_SERVICE_CACHE_CHECK'));
}
