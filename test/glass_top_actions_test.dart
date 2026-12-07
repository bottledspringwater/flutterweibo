import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (name, brightness, pureBlack, tint, foreground) in [
    ('light', Brightness.light, false, Color(0xffeaeaea), Color(0xff1c1c1c)),
    ('dark', Brightness.dark, false, Color(0xff2b2b2b), Color(0xffeeeeee)),
    ('AMOLED', Brightness.dark, true, Colors.black, Color(0xffeeeeee)),
  ]) {
    testWidgets('compact $name glass uses the theme and keeps actions separate',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final taps = <String>[];
      await _pump(
          tester, buildAppTheme(brightness, pureBlack: pureBlack), taps);

      final surfaces = tester.widgetList<GlassContainer>(
        find.byType(GlassContainer),
      );
      expect(surfaces, hasLength(3));
      final circleSurface = find.descendant(
        of: find.byType(GlassCircleButton),
        matching: find.byType(GlassContainer),
      );
      expect(tester.widget<GlassContainer>(circleSurface).shape,
          isA<LiquidOval>());
      for (final surface in surfaces) {
        expect(surface.quality, GlassQuality.standard);
        expect(surface.settings?.glassColor, tint.withValues(alpha: .78));
      }
      expect(tester.getSize(find.byType(GlassCircleButton)),
          const Size.square(40));
      expect(tester.getSize(find.byType(GlassActionGroup)).height, 40);
      expect(tester.getSize(find.byType(GlassPillButton)).height, 40);
      expect(find.byType(VerticalDivider), findsOneWidget);

      for (final label in ['Back', 'Switch account', 'Share', 'More options']) {
        final control = find.bySemanticsLabel(label);
        expect(
            tester.getSemantics(control),
            matchesSemantics(
              label: label,
              tooltip: label,
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              isFocusable: true,
              hasTapAction: true,
              hasFocusAction: true,
            ));
        await tester.tap(find.byTooltip(label));
        await tester.pumpAndSettle();
      }
      expect(taps, ['back', 'account', 'share', 'more']);
      expect(IconTheme.of(tester.element(find.byIcon(Icons.share))).color,
          foreground);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (transparency, motion) in [(true, false), (false, true)]) {
    testWidgets(
        'glass uses opaque surfaces with transparency=$transparency '
        'and motion=$motion', (tester) async {
      await _pump(tester, buildAppTheme(Brightness.dark, pureBlack: true), [],
          reduceTransparency: transparency, reduceMotion: motion);
      expect(find.byType(GlassContainer), findsNothing);
      final circle = find.descendant(
        of: find.byType(GlassCircleButton),
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.color == Colors.black,
        ),
      );
      expect(circle, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dark media overlay keeps light icons over a light theme',
      (tester) async {
    await _pump(tester, buildAppTheme(Brightness.light), [], darkOverlay: true);
    expect(IconTheme.of(tester.element(find.byIcon(Icons.share))).color,
        Colors.white);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pump(
  WidgetTester tester,
  ThemeData theme,
  List<String> taps, {
  bool reduceTransparency = false,
  bool reduceMotion = false,
  bool darkOverlay = false,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    builder: (context, child) => GlassAdaptiveScope(
      initialQuality: GlassQuality.premium,
      child: child!,
    ),
    home: GlassAccessibilityScope(
      reduceTransparency: reduceTransparency,
      reduceMotion: reduceMotion,
      child: Scaffold(
        body: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassCircleButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => taps.add('back'),
                darkOverlay: darkOverlay,
              ),
              GlassPillButton(
                label: 'Switch account',
                icon: Icons.arrow_drop_down_rounded,
                onPressed: () => taps.add('account'),
                darkOverlay: darkOverlay,
              ),
              GlassActionGroup(
                darkOverlay: darkOverlay,
                actions: [
                  GlassTopAction(
                    tooltip: 'Share',
                    icon: const Icon(Icons.share),
                    onPressed: () => taps.add('share'),
                  ),
                  GlassTopAction(
                    tooltip: 'More options',
                    icon: const Icon(Icons.more_horiz),
                    onPressed: () => taps.add('more'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  ));
}
