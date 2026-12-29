import 'dart:async';
import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show InAppWebViewController;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web
    show
        Cookie,
        InAppWebViewPlatform,
        PlatformInAppWebViewController,
        PlatformInAppWebViewWidget,
        PlatformInAppWebViewWidgetCreationParams;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/main.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'package:flutterweibo/messages/notifications/notification_scheduler.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/onboarding/welcome_page.dart';
import 'package:flutterweibo/session/session_page.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/ui/app_pressable.dart';
import 'package:flutterweibo/ui/app_refresh_indicator.dart';
import 'package:material_ui/material_ui.dart';

import 'web_session_test.dart' show MemoryCookieStore;

class _Probe extends StatefulWidget {
  const _Probe({required this.onInit, required this.onDispose});

  final VoidCallback onInit, onDispose;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 80, height: 40);
}

class _EmptyCookieStore extends MemoryCookieStore {
  _EmptyCookieStore() {
    cookies = [];
  }
}

class _DelayedEmptyCookieStore extends _EmptyCookieStore {
  final ready = Completer<void>();

  @override
  Future<List<web.Cookie>> read(InAppWebViewController? controller) async {
    await ready.future;
    return super.read(controller);
  }
}

class _TestDelivery implements NotificationDelivery {
  bool isGranted = false;
  bool allowRequest = true;
  int requestCalls = 0;

  @override
  Future<bool> granted() async => isGranted;

  @override
  Future<bool> requestPermission() async {
    requestCalls++;
    if (allowRequest) isGranted = true;
    return allowRequest;
  }

  @override
  Future<bool> sendTestNotification() async => isGranted;

  @override
  Future<void> show(NotificationNotice notice) async {}

  @override
  Future<void> cancel(int id) async {}
}

class _TestScheduler implements NotificationScheduler {
  final reconciled = <NotificationPreferences>[];

  @override
  Future<void> initialize() async {}

  @override
  Future<void> reconcile(NotificationPreferences prefs) async {
    reconciled.add(prefs);
  }
}

class _TestLoginWebPlatform extends web.InAppWebViewPlatform {
  @override
  web.PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    web.PlatformInAppWebViewWidgetCreationParams params,
  ) =>
      _TestLoginWebView(params);
}

class _TestLoginWebView extends web.PlatformInAppWebViewWidget {
  _TestLoginWebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox();

  @override
  T controllerFromPlatform<T>(web.PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}
}

const _zhDelegates = [
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

void main() {
  setUp(() {
    AppPreferencesStore.instance.resetForTest();
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() => AppPreferencesStore.instance.resetForTest());

  group('AppRefreshController reset epoch', () {
    test('a stale refresh finishing after reset() does not clobber state', () async {
      final controller = AppRefreshController();
      final first = Completer<void>();
      final firstRun = controller.runRefresh(() => first.future);
      expect(controller.isRefreshing, isTrue);

      controller.reset();
      expect(controller.isRefreshing, isFalse);

      final second = Completer<void>();
      final secondRun = controller.runRefresh(() => second.future);
      expect(controller.isRefreshing, isTrue);

      first.complete();
      await firstRun;
      // The stale run must neither clear the new in-flight refresh nor
      // record a completion for the new owner.
      expect(controller.isRefreshing, isTrue);

      second.complete();
      await secondRun;
      expect(controller.isRefreshing, isFalse);
    });

    test('a stale refresh does not arm the cooldown after reset()', () async {
      final controller = AppRefreshController();
      var fallbacks = 0;
      controller.setFallback(() async => fallbacks++);
      final gate = Completer<void>();
      final stale = controller.runRefresh(() => gate.future);
      controller.reset();
      gate.complete();
      await stale;
      await controller.trigger();
      expect(fallbacks, 1);
    });
  });

  group('WelcomePage finish', () {
    testWidgets('double tap on skip pops the welcome route only once',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Text('root-home'),
      ));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(navigator.push(MaterialPageRoute<void>(
        builder: (_) => WelcomePage(
          isLoggedIn: () => false,
          onLogin: () async {},
          checkNotificationPermission: () async => false,
          requestNotificationPermission: () async => false,
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.text('Skip'), findsOneWidget);

      await tester.tap(find.text('Skip'));
      await tester.tap(find.text('Skip'), warnIfMissed: false);
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      expect(find.text('root-home'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'fresh install opens WelcomePage without guest shell prompts and enables app notifications',
        (tester) async {
      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('welcome-e2e-');
        addTearDown(() async {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });
        final delivery = _TestDelivery();
        final scheduler = _TestScheduler();
        final runtime = NotificationRuntime(
          store: NotificationStore(path: '${dir.path}/state.db'),
          delivery: delivery,
          scheduler: scheduler,
        );
        await runtime.initialize();
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await runtime.dispose();
        });

        final session = WebSession(store: _EmptyCookieStore());
        final desktop =
            WebSession(site: WeiboSite.desktop, store: _EmptyCookieStore());
        addTearDown(session.dispose);
        addTearDown(desktop.dispose);

        await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: _zhDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FeedProbePage(
            session: session,
            desktopSession: desktop,
            notifications: runtime,
          ),
        ));
        for (var i = 0;
            i < 40 && find.byType(WelcomePage).evaluate().isEmpty;
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.byType(WelcomePage), findsOneWidget);
        // Premature guest shell and guest login prompt must not mount behind WelcomePage.
        expect(find.byType(ClientShell), findsNothing);
        expect(find.text('登录后可查看关注的人发的微博'), findsNothing);
        expect(find.text('切换账号失败，请重试或重新登录'), findsNothing);

        await tester.tap(find.text('开启消息通知'));
        for (var i = 0;
            i < 40 && find.text('已开启').evaluate().isEmpty;
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(delivery.requestCalls, greaterThanOrEqualTo(1));
        expect(runtime.settings.preferences?.enabled, isTrue);

        await tester.tap(find.text('开始使用'));
        for (var i = 0;
            i < 40 && find.byType(ClientShell).evaluate().isEmpty;
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(find.byType(WelcomePage), findsNothing);
        expect(find.byType(ClientShell), findsOneWidget);
        expect(scheduler.reconciled, isNotEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    });

    testWidgets(
        'guard prevents duplicate WelcomePage routes and suppresses error toast while welcome is open',
        (tester) async {
      final previousWeb = web.InAppWebViewPlatform.instance;
      web.InAppWebViewPlatform.instance = _TestLoginWebPlatform();
      if (previousWeb != null) {
        addTearDown(() => web.InAppWebViewPlatform.instance = previousWeb);
      }

      final session = WebSession(store: _EmptyCookieStore());
      final desktop =
          WebSession(site: WeiboSite.desktop, store: _EmptyCookieStore());
      addTearDown(session.dispose);
      addTearDown(desktop.dispose);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: _zhDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: FeedProbePage(session: session, desktopSession: desktop),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsOneWidget);

      // Tap login inside WelcomePage -> pushes SessionPage; backing out offline
      // must NOT display "切换账号失败" over WelcomePage or push a duplicate WelcomePage.
      await tester.tap(find.text('登录微博账号'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(find.byType(SessionPage), findsOneWidget);
      expect(find.byType(WelcomePage), findsNothing);

      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pop(false);
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsOneWidget);
      expect(find.text('切换账号失败，请重试或重新登录'), findsNothing);

      // Finish onboarding, then reopen from Settings twice -> only one WelcomePage,
      // and system back pops without mutating seen state.
      await tester.tap(find.text('跳过'));
      await tester.pumpAndSettle();
      expect(find.byType(ClientShell), findsOneWidget);

      final shell = tester.widget<ClientShell>(find.byType(ClientShell));
      shell.onOpenSetupWizard!();
      shell.onOpenSetupWizard!();
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsOneWidget);

      expect(await nav.maybePop(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'maybeShowWelcome never pushes over an active non-current route during restore',
        (tester) async {
      final store = _DelayedEmptyCookieStore();
      final session = WebSession(store: store);
      final desktop =
          WebSession(site: WeiboSite.desktop, store: _EmptyCookieStore());
      addTearDown(session.dispose);
      addTearDown(desktop.dispose);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: _zhDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: FeedProbePage(session: session, desktopSession: desktop),
      ));
      await tester.pump();

      // Push an active foreground route (simulating SessionPage/route in flight)
      // before local restore completes.
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(nav.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('active-login-route')),
      )));
      await tester.pumpAndSettle();
      expect(find.text('active-login-route'), findsOneWidget);

      store.ready.complete();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.text('active-login-route'), findsOneWidget);
      expect(find.byType(WelcomePage), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('AppPressable', () {
    testWidgets('first press does not remount the child state', (tester) async {
      var inits = 0, disposes = 0;
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: AppPressable(
            onPressed: () {},
            child: _Probe(onInit: () => inits++, onDispose: () => disposes++),
          ),
        ),
      ));
      expect(inits, 1);
      final gesture = await tester.startGesture(tester.getCenter(find.byType(_Probe)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(inits, 1);
      expect(disposes, 0);
    });

    testWidgets('custom long-press branch is accessible and keyboard activatable',
        (tester) async {
      final handle = tester.ensureSemantics();
      var taps = 0, longPresses = 0;
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: AppPressable(
            onPressed: () => taps++,
            onLongPress: () => longPresses++,
            longPressDuration: const Duration(milliseconds: 900),
            child: const Text('Custom'),
          ),
        ),
      ));

      final node = tester.getSemantics(find.text('Custom'));
      final data = node.getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.hasAction(SemanticsAction.longPress), isTrue);
      expect(data.flagsCollection.isButton, isTrue);

      tester.semantics.tap(find.semantics.byLabel('Custom'));
      await tester.pump();
      expect(taps, 1);
      tester.semantics.longPress(find.semantics.byLabel('Custom'));
      await tester.pump();
      expect(longPresses, 1);

      // Keyboard activation requires focus.
      final focusable = find.descendant(
        of: find.byType(AppPressable),
        matching: find.byType(FocusableActionDetector),
      );
      expect(focusable, findsOneWidget);
      Focus.of(tester.element(find.text('Custom'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(taps, 2);
      handle.dispose();
    });
  });

  group('ClientShell board sheet', () {
    testWidgets('closing the board panel from didUpdateWidget defers the pop',
        (tester) async {
      var request = 0;
      late StateSetter update;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: StatefulBuilder(builder: (context, setState) {
          update = setState;
          return ClientShell(
            feedBuilder: (id, scroll) => ListView(
              controller: scroll,
              children: [const SizedBox(height: kToolbarHeight), Text('feed-$id')],
            ),
            onFeedSelected: (_) {},
            accountStatus: '已登录',
            authenticated: true,
            homeNavigationRequest: request,
            boards: homeBoards,
            onLogin: () {},
            onSearch: (_, __) {},
            onProfile: () {},
            onClearSession: () async {},
          );
        }),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-feed-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-board-panel')), findsOneWidget);

      update(() => request++);
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('home-board-panel')), findsNothing);
      expect(find.byType(ClientShell), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
