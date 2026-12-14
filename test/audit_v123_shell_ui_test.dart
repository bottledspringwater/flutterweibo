import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/onboarding/welcome_page.dart';
import 'package:flutterweibo/ui/app_pressable.dart';
import 'package:flutterweibo/ui/app_refresh_indicator.dart';
import 'package:material_ui/material_ui.dart';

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

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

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
      await tester.tap(find.text('Skip'));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      expect(find.text('root-home'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      expect(tester.takeException(), isNull);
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
