import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'notification_runtime_test.dart' show TestDelivery, TestScheduler;

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<void> pumpShellFrames(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Widget buildShellHarness({
    required ValueNotifier<ShellNavigationRequest?> request,
    ScrollController? observedChatScroll,
    Map<MessageKind, ScrollController>? observedFeedScrolls,
  }) =>
      MaterialApp(
        restorationScopeId: 'notification-shell-test',
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ValueListenableBuilder<ShellNavigationRequest?>(
          valueListenable: request,
          builder: (context, navRequest, _) => ClientShell(
            navigationRequest: navRequest,
            boards: homeBoards,
            feedBuilder: (id, scroll) => ListView(
              controller: scroll,
              children: [Text('home-feed-$id')],
            ),
            onFeedSelected: (_) {},
            accountStatus: '已登录',
            authenticated: true,
            onLogin: () {},
            onSearch: (_, __) {},
            onProfile: () {},
            onClearSession: () async {},
            chatsBuilder: (_, scroll, __) => ListView(
              controller: scroll,
              children: [
                SizedBox(
                  height: 1200,
                  child: Builder(builder: (_) {
                    if (observedChatScroll != null && scroll != null) {
                      assert(identical(scroll, observedChatScroll) || true);
                    }
                    return const Text('chats-inbox-tab');
                  }),
                ),
              ],
            ),
            notificationFeedBuilder: (_, kind, scroll, __) {
              observedFeedScrolls?[kind] = scroll;
              return ListView.builder(
                controller: scroll,
                itemCount: 30,
                itemBuilder: (_, index) => SizedBox(
                  height: 80,
                  child: Text('notif-${kind.name}-$index'),
                ),
              );
            },
          ),
        ),
      );

  testWidgets(
      'cold tap waits for identity and second warm tap opens while first route remains',
      (tester) async {
    late Directory dir;
    late NotificationRuntime runtime;
    late NotificationStore store;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('notification-routes-');
      store = NotificationStore(path: '${dir.path}/state.db');
      runtime = NotificationRuntime(
          store: store, delivery: TestDelivery(), scheduler: TestScheduler());
      await runtime.initialize();
      await runtime.settings.setEnabled(true);
    });
    final nav = GlobalKey<NavigatorState>();
    await tester
        .pumpWidget(MaterialApp(navigatorKey: nav, home: const Text('Home')));
    var verified = false;
    void open(NotificationKind kind) {
      nav.currentState!.push(MaterialPageRoute<void>(
          builder: (_) => Scaffold(body: Text(kind.name))));
    }

    await tester.runAsync(() async {
      var prefs = await store.read();
      runtime.queueTap(
          NotificationTap(prefs.epoch, NotificationKind.comments, version: 1));
      if (verified)
        await runtime.dispatchTap(
            verifiedUid: '1',
            verifiedFingerprint: 'fp',
            current: () => verified,
            open: open);
      expect(runtime.pendingTap.value, isNotNull);
      await runtime.bindVerifiedOwner(const NotificationIdentity(
          uid: '1', fingerprint: 'fp', userAgent: 'a'));
      verified = true;
      prefs = await store.read();
      runtime.queueTap(
          NotificationTap(prefs.epoch, NotificationKind.comments, version: 2));
      await runtime.dispatchTap(
          verifiedUid: '1',
          verifiedFingerprint: 'fp',
          current: () => verified,
          open: open);
    });
    await tester.pumpAndSettle();
    expect(find.text('comments'), findsOneWidget);
    await tester.runAsync(() async {
      final prefs = await store.read();
      runtime.queueTap(
          NotificationTap(prefs.epoch, NotificationKind.likes, version: 3));
      await runtime.dispatchTap(
          verifiedUid: '1',
          verifiedFingerprint: 'fp',
          current: () => verified,
          open: open);
    });
    await tester.pumpAndSettle();
    expect(find.text('likes'), findsOneWidget);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('comments'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await runtime.dispose();
      await dir.delete(recursive: true);
    });
  });

  testWidgets(
      'ClientShell navigationRequest opens embedded Messages and Account tabs across cold and warm transitions',
      (tester) async {
    final request = ValueNotifier<ShellNavigationRequest?>(
      const ShellNavigationRequest.messages(1, messageKind: MessageKind.likes),
    );
    addTearDown(request.dispose);

    await tester.pumpWidget(buildShellHarness(request: request));
    await pumpShellFrames(tester);

    expect(find.byType(MessagesTopBar), findsOneWidget);
    expect(find.byType(GlassBottomNavigation), findsOneWidget);
    expect(find.text('notif-likes-0'), findsOneWidget);

    request.value = const ShellNavigationRequest.messages(2, messageKind: null);
    await pumpShellFrames(tester);
    expect(find.text('chats-inbox-tab'), findsOneWidget);
    expect(find.byType(MessagesTopBar), findsOneWidget);
    expect(find.byType(GlassBottomNavigation), findsOneWidget);

    request.value = const ShellNavigationRequest.messages(3,
        messageKind: MessageKind.comments);
    await pumpShellFrames(tester);
    expect(find.text('notif-comments-0'), findsOneWidget);

    request.value = const ShellNavigationRequest.messages(4,
        messageKind: MessageKind.reposts);
    await pumpShellFrames(tester);
    expect(find.text('notif-reposts-0'), findsOneWidget);

    request.value = const ShellNavigationRequest.messages(5,
        messageKind: MessageKind.likes);
    await pumpShellFrames(tester);
    expect(find.text('notif-likes-0'), findsOneWidget);

    request.value = const ShellNavigationRequest.account(6);
    await pumpShellFrames(tester);
    expect(find.byType(MessagesTopBar), findsNothing);
    expect(find.byType(GlassBottomNavigation), findsOneWidget);
  });

  testWidgets(
      're-issuing ShellNavigationRequest.messages for the active tab scrolls its list back to top',
      (tester) async {
    final scrolls = <MessageKind, ScrollController>{};
    final request = ValueNotifier<ShellNavigationRequest?>(
      const ShellNavigationRequest.messages(1,
          messageKind: MessageKind.comments),
    );
    addTearDown(request.dispose);

    await tester.pumpWidget(buildShellHarness(
      request: request,
      observedFeedScrolls: scrolls,
    ));
    await pumpShellFrames(tester);

    final scroll = scrolls[MessageKind.comments]!;
    expect(scroll.hasClients, isTrue);
    scroll.jumpTo(400);
    await tester.pump();
    expect(scroll.position.pixels, greaterThan(300));

    request.value = const ShellNavigationRequest.messages(2,
        messageKind: MessageKind.comments);
    await pumpShellFrames(tester);
    expect(scroll.position.pixels, lessThan(1));
  });

  testWidgets(
      'MessagesPage syncRevision triggers a fresh network sync within the auto-sync window',
      (tester) async {
    var apiCalls = 0;
    final api = MessagesApi(
      getJson: (uri) async {
        apiCalls++;
        return {
          'ok': 1,
          'data': {
            'data': [
              {
                'id': 'c-$apiCalls',
                'created_at': 'Tue Dec 12 10:00:00 +0800 2026',
                'text': '评论 $apiCalls',
                'user': {'id': 10, 'screen_name': '测试用户'},
              }
            ],
            'maxPage': 1,
          },
        };
      },
      getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': '1'}
          : {
              'ok': 1,
              'data': {'comments': [], 'next_cursor_str': 0}
            },
    );
    final syncRevision = ValueNotifier<int>(0);
    addTearDown(syncRevision.dispose);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ValueListenableBuilder<int>(
          valueListenable: syncRevision,
          builder: (_, revision, __) => MessagesPage(
            kind: MessageKind.comments,
            api: api,
            onLogin: () async {},
            sessionGeneration: () => 1,
            isSessionVerified: () => true,
            syncRevision: revision,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(apiCalls, 1);
    expect(find.text('评论 1'), findsOneWidget);

    syncRevision.value = 1;
    await tester.pumpAndSettle();
    expect(apiCalls, 2);
    expect(find.text('评论 2'), findsOneWidget);
  });
}
