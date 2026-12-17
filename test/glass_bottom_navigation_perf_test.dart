import 'dart:async';
import 'dart:ui' show FrameTiming, SemanticsAction, Tristate;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/utils/glass_quality_adapter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/main.dart' show WeiboProbeApp;
import 'package:flutterweibo/navigation/app_theme.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/ui/app_theme_data.dart' show buildAppTheme;

const _destinations = [
  NavigationDestination(
    icon: Icon(Icons.home_outlined),
    selectedIcon: Icon(Icons.home),
    label: 'Home',
  ),
  NavigationDestination(
    icon: Icon(Icons.search_outlined),
    selectedIcon: Icon(Icons.search),
    label: 'Search',
  ),
  NavigationDestination(icon: Icon(Icons.add), label: 'Compose'),
  NavigationDestination(
    icon: Icon(Icons.mail_outline),
    selectedIcon: Icon(Icons.mail),
    label: 'Messages',
  ),
  NavigationDestination(
    icon: Icon(Icons.person_outline),
    selectedIcon: Icon(Icons.person),
    label: 'Profile',
  ),
];

FrameTiming _timingMs(double rasterMs) {
  final rasterUs = (rasterMs * 1000).round();
  return FrameTiming(
    vsyncStart: 0,
    buildStart: 0,
    buildFinish: 1000,
    rasterStart: 1000,
    rasterFinish: 1000 + rasterUs,
    rasterFinishWallTime: 1000 + rasterUs,
  );
}

/// Quality changes land in a post-frame `setState`; a second frame rebuilds.
Future<void> _settleFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

List<FrameTiming> _timingsMs(int count, double rasterMs) =>
    List<FrameTiming>.generate(count, (_) => _timingMs(rasterMs));

void main() {
  late bool savedSkipProbe;
  late Duration savedCooldown;
  late int savedWindowSize;
  late int savedDegradeWindows;
  late int savedUpgradeWindows;
  late int savedMonitorThreshold;
  late Duration savedMonitorBudget;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    savedSkipProbe = GlassQualityAdapter.skipStaticProbeForTesting;
    savedCooldown = GlassQualityAdapter.cooldownDuration;
    savedWindowSize = GlassQualityAdapter.windowSize;
    savedDegradeWindows = GlassQualityAdapter.degradeWindowCount;
    savedUpgradeWindows = GlassQualityAdapter.upgradeWindowCount;
    savedMonitorThreshold = GlassPerformanceMonitor.sustainedFrameThreshold;
    savedMonitorBudget = GlassPerformanceMonitor.rasterBudget;

    GlassQualityAdapter.clearSessionCache();
    GlassQualityAdapter.resetMeasurementHoldsForTesting();
    GlassPerformanceMonitor.stop();
    GlassPerformanceMonitor.reset();
  });

  tearDown(() {
    GlassQualityAdapter.skipStaticProbeForTesting = savedSkipProbe;
    GlassQualityAdapter.cooldownDuration = savedCooldown;
    GlassQualityAdapter.windowSize = savedWindowSize;
    GlassQualityAdapter.degradeWindowCount = savedDegradeWindows;
    GlassQualityAdapter.upgradeWindowCount = savedUpgradeWindows;
    GlassQualityAdapter.clearSessionCache();
    GlassQualityAdapter.resetMeasurementHoldsForTesting();
    GlassPerformanceMonitor.stop();
    GlassPerformanceMonitor.reset();
    GlassPerformanceMonitor.sustainedFrameThreshold = savedMonitorThreshold;
    GlassPerformanceMonitor.rasterBudget = savedMonitorBudget;
    LiquidGlassWidgets.respectSystemAccessibility = true;
  });

  testWidgets(
      'cold start caps LiquidGlass at standard with zero premium surfaces or 280ms monitor errors',
      (tester) async {
    GlassQualityAdapter.skipStaticProbeForTesting = true;
    GlassPerformanceMonitor.start();

    await tester.pumpWidget(
      wrapWithAppLiquidGlass(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            bottomNavigationBar: GlassBottomNavigation(
              destinations: _destinations,
              selectedIndex: 0,
              onDestinationSelected: (_) {},
            ),
          ),
        ),
      ),
    );

    final context = tester.element(find.byType(GlassBottomNavigation));
    final scope = GlassAdaptiveScopeData.of(context);
    expect(scope.effectiveQuality, GlassQuality.standard);
    expect(scope.phase.name, AdaptivePhase.runtime.name);
    expect(GlassPerformanceMonitor.activePremiumCount, 0);

    // Simulate 60+ consecutive 280.4 ms emulator raster frames on cold start:
    // because initialQuality is standard (0 active premium surfaces), the
    // performance monitor never emits a FlutterError.
    final report = tester.binding.platformDispatcher.onReportTimings;
    expect(report, isNotNull);
    report!(_timingsMs(80, 280.4));
    await tester.pump();

    expect(GlassPerformanceMonitor.warningEmitted, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'GlassAdaptiveScope steps down under >16ms raster frames and stages frost on step-up/down',
      (tester) async {
    GlassQualityAdapter.skipStaticProbeForTesting = true;
    GlassQualityAdapter.cooldownDuration = Duration.zero;
    GlassQualityAdapter.windowSize = 10;

    final transitions = <(GlassQuality, GlassQuality)>[];
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        adaptiveQuality: true,
        respectSystemAccessibility: true,
        brightnessResolver: Theme.maybeBrightnessOf,
        theme: const GlassThemeData.ios27(),
        adaptiveConfig: GlassAdaptiveScopeConfig(
          initialQuality: appGlassAdaptiveConfig.initialQuality,
          frostStep: appGlassAdaptiveConfig.frostStep,
          allowStepUp: appGlassAdaptiveConfig.allowStepUp,
          onQualityChanged: (from, to) => transitions.add((from, to)),
        ),
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: Scaffold(
            bottomNavigationBar: GlassBottomNavigation(
              destinations: _destinations,
              selectedIndex: 0,
              onDestinationSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    transitions.clear();

    GlassAdaptiveScopeData scopeData() => GlassAdaptiveScopeData.of(
        tester.element(find.byType(GlassBottomNavigation)));

    expect(scopeData().effectiveQuality, GlassQuality.standard);
    expect(GlassPerformanceMonitor.activePremiumCount, 0);

    final report = tester.binding.platformDispatcher.onReportTimings!;

    // 1. Sustained >24 ms (1.5x 16 ms budget) for 2 windows steps standard -> minimal.
    report(_timingsMs(20, 280.4));
    await _settleFrames(tester);
    expect(scopeData().effectiveQuality, GlassQuality.minimal);
    expect(GlassPerformanceMonitor.activePremiumCount, 0);
    expect(transitions, [(GlassQuality.standard, GlassQuality.minimal)]);

    // 2. Sustained <9.6 ms (0.6x 16 ms budget) for 10 windows recovers minimal -> standard.
    report(_timingsMs(100, 5.0));
    await _settleFrames(tester);
    expect(scopeData().effectiveQuality, GlassQuality.standard);
    expect(GlassPerformanceMonitor.activePremiumCount, 0);

    // 3. Another 10 sub-budget windows promotes standard -> frost-free premium first.
    report(_timingsMs(100, 5.0));
    await _settleFrames(tester);
    expect(scopeData().effectiveQuality, GlassQuality.premium);
    expect(scopeData().frostEnabled, isFalse);
    // The plain bottom bar paints no glass, so no premium surface is active.
    expect(GlassPerformanceMonitor.activePremiumCount, 0);

    // 4. Another 10 sub-budget windows enables full iOS 27 frost on premium.
    report(_timingsMs(100, 5.0));
    await _settleFrames(tester);
    expect(scopeData().effectiveQuality, GlassQuality.premium);
    expect(scopeData().frostEnabled, isTrue);

    // 5. Thermal overload (280.4 ms) drops frost first, then steps premium -> standard -> minimal.
    report(_timingsMs(20, 280.4));
    await _settleFrames(tester);
    expect(scopeData().effectiveQuality, GlassQuality.premium);
    expect(scopeData().frostEnabled, isFalse);

    report(_timingsMs(20, 280.4));
    await _settleFrames(tester);
    expect(scopeData().effectiveQuality, GlassQuality.standard);
    expect(GlassPerformanceMonitor.activePremiumCount, 0);

    report(_timingsMs(20, 280.4));
    await _settleFrames(tester);
    expect(scopeData().effectiveQuality, GlassQuality.minimal);
  });

  testWidgets('Android recovers only to standard under light raster load',
      (tester) async {
    GlassQualityAdapter.skipStaticProbeForTesting = true;
    GlassQualityAdapter.cooldownDuration = Duration.zero;
    GlassQualityAdapter.windowSize = 10;
    await tester.pumpWidget(wrapWithAppLiquidGlass(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: GlassBottomNavigation(
          destinations: _destinations,
          selectedIndex: 0,
          onDestinationSelected: (_) {},
        ),
      ),
    )));

    final report = tester.binding.platformDispatcher.onReportTimings!;
    GlassQuality quality() => GlassAdaptiveScopeData.of(
            tester.element(find.byType(GlassBottomNavigation)))
        .effectiveQuality;

    expect(quality(), GlassQuality.standard);
    report(_timingsMs(200, 9));
    await _settleFrames(tester);
    expect(quality(), GlassQuality.standard);
    report(_timingsMs(20, 40));
    await _settleFrames(tester);
    expect(quality(), GlassQuality.minimal);
    report(_timingsMs(200, 5));
    await _settleFrames(tester);
    expect(quality(), GlassQuality.standard);
    expect(GlassPerformanceMonitor.activePremiumCount, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('GlassQualityAdapter unit state machine honours appGlassAdaptiveConfig',
      () {
    GlassQualityAdapter.skipStaticProbeForTesting = true;
    GlassQualityAdapter.cooldownDuration = Duration.zero;
    GlassQualityAdapter.windowSize = 8;

    final changes = <(GlassQuality, GlassQuality)>[];
    final frostChanges = <bool>[];
    final adapter = GlassQualityAdapter(
      minQuality: appGlassAdaptiveConfig.minQuality,
      maxQuality: appGlassAdaptiveConfig.maxQuality,
      targetFrameMs: appGlassAdaptiveConfig.targetFrameMs,
      allowStepUp: appGlassAdaptiveConfig.allowStepUp,
      initialQuality: appGlassAdaptiveConfig.initialQuality,
      frostStep: appGlassAdaptiveConfig.frostStep,
      onQualityChanged: (from, to) => changes.add((from, to)),
      onFrostChanged: frostChanges.add,
    );
    addTearDown(adapter.stop);

    adapter.start();
    expect(adapter.phase, AdaptivePhase.runtime);
    expect(adapter.currentQuality, GlassQuality.standard);
    expect(adapter.usedCachedQuality, isTrue);
    changes.clear();

    // Over-budget frames (32 ms > 24 ms) across 2 windows degrade to minimal.
    adapter.simulateFrameTimings(_timingsMs(16, 32.0));
    expect(adapter.currentQuality, GlassQuality.minimal);
    expect(
        adapter.lastChangeReason, GlassQualityChangeReason.thermalDegradation);
    expect(changes, [(GlassQuality.standard, GlassQuality.minimal)]);
  });

  testWidgets(
      'WeiboProbeApp mounts adaptive LiquidGlass at standard with the monitor idle',
      (tester) async {
    // main() calls initialize(enablePerformanceMonitor: false); the monitor is
    // never started by the app itself, so it cannot latch a 60-frame FlutterError.
    FlutterSecureStorage.setMockInitialValues(
        const {'weibo.onboarding.welcome_seen_v1': 'true'});
    expect(GlassPerformanceMonitor.isRunning, isFalse);

    await tester.pumpWidget(const WeiboProbeApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final barFinder = find.byType(GlassBottomNavigation);
    expect(barFinder, findsOneWidget);
    final barContext = tester.element(barFinder);
    expect(GlassAdaptiveScopeData.maybeOf(barContext), isNotNull);
    expect(GlassTheme.of(barContext).data.style, GlassStyle.ios27);
    expect(GlassPerformanceMonitor.activePremiumCount, 0);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
      'Theme.maybeBrightnessOf resolves light, dark, and pureBlack modes against OS brightness',
      (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final settings = AppTheme();
    addTearDown(settings.dispose);
    await settings.restore();
    await settings.select(ThemeMode.light);

    await tester.pumpWidget(
      wrapWithAppLiquidGlass(
        ListenableBuilder(
          listenable: settings,
          builder: (_, __) => MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildAppTheme(Brightness.light),
            darkTheme:
                buildAppTheme(Brightness.dark, pureBlack: settings.pureBlack),
            themeMode: settings.mode,
            home: Scaffold(
              bottomNavigationBar: GlassBottomNavigation(
                destinations: _destinations,
                selectedIndex: 0,
                onDestinationSelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    BuildContext barContext() =>
        tester.element(find.byType(GlassBottomNavigation));
    Color scaffoldBg() =>
        Theme.of(tester.element(find.byType(Scaffold))).scaffoldBackgroundColor;

    // 1. OS is dark, app is pinned to Light: GlassTheme uses Theme.maybeBrightnessOf
    //    (root GlassThemeData.brightness is null, no per-bar override needed).
    expect(MediaQuery.platformBrightnessOf(barContext()), Brightness.dark);
    expect(GlassTheme.of(barContext()).data.brightness, isNull);
    expect(GlassTheme.brightnessOf(barContext()), Brightness.light);
    expect(scaffoldBg(), const Color(0xfffafafa));

    // 2. OS is light, app switches to Dark (non-AMOLED).
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await settings.select(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(MediaQuery.platformBrightnessOf(barContext()), Brightness.light);
    expect(GlassTheme.brightnessOf(barContext()), Brightness.dark);
    expect(scaffoldBg(), const Color(0xff141414));

    // 3. Pure black (AMOLED) dark mode keeps dark glass optics over #000000 surface.
    await settings.setPureBlack(true);
    await tester.pumpAndSettle();
    expect(GlassTheme.brightnessOf(barContext()), Brightness.dark);
    expect(scaffoldBg(), const Color(0xff000000));

    // 4. System mode + pureBlack tracks OS light -> OS pure-black dark dynamically.
    await settings.select(ThemeMode.system);
    await tester.pumpAndSettle();
    expect(GlassTheme.brightnessOf(barContext()), Brightness.light);
    expect(scaffoldBg(), const Color(0xfffafafa));

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(GlassTheme.brightnessOf(barContext()), Brightness.dark);
    expect(scaffoldBg(), const Color(0xff000000));
  });

  testWidgets(
      'reduced motion, accessibleNavigation, and highContrast degrade glass cleanly while preserving selection/cancel semantics',
      (tester) async {
    GlassQualityAdapter.skipStaticProbeForTesting = true;
    GlassQualityAdapter.cooldownDuration = Duration.zero;
    GlassQualityAdapter.windowSize = 8;

    final calls = <int>[];
    var accept = true;
    final selected = ValueNotifier(0);
    final disableAnimations = ValueNotifier(true);
    final accessibleNav = ValueNotifier(false);
    final highContrast = ValueNotifier(false);
    addTearDown(() {
      selected.dispose();
      disableAnimations.dispose();
      accessibleNav.dispose();
      highContrast.dispose();
    });

    await tester.pumpWidget(
      wrapWithAppLiquidGlass(
        ListenableBuilder(
          listenable: Listenable.merge(
              [selected, disableAnimations, accessibleNav, highContrast]),
          builder: (context, _) => MaterialApp(
            theme: buildAppTheme(Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: disableAnimations.value,
                accessibleNavigation: accessibleNav.value,
                highContrast: highContrast.value,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Center(
                child: GlassBottomNavigation(
                  destinations: _destinations,
                  selectedIndex: selected.value,
                  onDestinationSelected: (index) {
                    calls.add(index);
                    if (accept) {
                      Timer(const Duration(milliseconds: 32), () {
                        selected.value = index;
                      });
                    }
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // The plain bar owns no glass surface, so even when the adaptive scope
    // steps up to premium on fast hardware nothing in the bar becomes premium.
    tester.binding.platformDispatcher.onReportTimings!(_timingsMs(160, 4.0));
    await _settleFrames(tester);
    final scope = GlassAdaptiveScopeData.of(
        tester.element(find.byType(GlassBottomNavigation)));
    expect(scope.effectiveQuality, GlassQuality.premium);
    expect(find.byType(GlassTabBar), findsNothing);
    expect(
        find.descendant(
            of: find.byType(GlassBottomNavigation),
            matching: find.byType(BackdropFilter)),
        findsNothing);
    expect(GlassPerformanceMonitor.activePremiumCount, 0);

    GlassBottomNavigation bar() => tester
        .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation));

    // A tap reports once; the bar mirrors the parent's delayed response.
    await tester.tap(find.bySemanticsLabel('Search'));
    await tester.pump();
    expect(bar().selectedIndex, 0);
    await tester.pump(const Duration(milliseconds: 40));
    expect(bar().selectedIndex, 1);
    expect(calls, [1]);

    // Dragging out of the bar never commits a selection.
    final touch = await tester
        .startGesture(tester.getCenter(find.bySemanticsLabel('Messages')));
    await tester.pump(const Duration(milliseconds: 80));
    await touch.moveBy(const Offset(0, -140));
    await tester.pump();
    await touch.up();
    await tester.pumpAndSettle();
    expect(calls, [1]);
    expect(bar().selectedIndex, 1);

    // A rejected host selection leaves the previous tab selected.
    accept = false;
    await tester.tap(find.bySemanticsLabel('Profile'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(bar().selectedIndex, 1);
    expect(calls, [1, 4]);

    // Reduced-motion and accessible-navigation flags leave the bar working.
    accept = true;
    disableAnimations.value = false;
    accessibleNav.value = true;
    await tester.pump();
    expect(find.byType(GlassTabBar), findsNothing);

    // Screen-reader semantic tap commits without a pointer gesture.
    final semanticsHandle = tester.ensureSemantics();
    try {
      tester.semantics.performAction(
        find.semantics.byLabel('Messages'),
        SemanticsAction.tap,
      );
      await tester.pump(const Duration(milliseconds: 40));
      expect(calls.last, 3);
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('Messages'))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
    } finally {
      semanticsHandle.dispose();
    }

    // High contrast keeps the same flat, shader-free bar.
    highContrast.value = true;
    await tester.pump();
    expect(find.byType(GlassTabBar), findsNothing);
    expect(find.byType(GlassBottomNavigation), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
