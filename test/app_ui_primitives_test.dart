import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/ui/app_ui.dart';

Future<void> _mount(
  WidgetTester tester,
  WidgetBuilder builder, {
  bool reduceMotion = false,
  Widget? bottomNavigationBar,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: Scaffold(
        bottomNavigationBar: bottomNavigationBar,
        body: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduceMotion,
            ),
            child: Builder(builder: builder),
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('AMOLED uses pure black page surfaces and layered controls', () {
    final theme = buildAppTheme(Brightness.dark, pureBlack: true);
    final colors = theme.colorScheme;
    for (final surface in [
      colors.surface,
      colors.surfaceDim,
      colors.surfaceContainerLowest,
      theme.scaffoldBackgroundColor,
      theme.appBarTheme.backgroundColor,
    ]) {
      expect(surface, const Color(0xff000000));
    }
    expect(colors.surfaceTint, Colors.transparent);
    expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
    expect(theme.cardTheme.color, const Color(0xff0d0d0d));
    expect(theme.bottomSheetTheme.backgroundColor, const Color(0xff0d0d0d));
    expect(theme.dialogTheme.backgroundColor, const Color(0xff0d0d0d));
    expect(theme.inputDecorationTheme.fillColor, const Color(0xff0d0d0d));
    expect(theme.dividerTheme.color, const Color(0xff2e2e2e));
    expect(buildAppTheme(Brightness.dark).scaffoldBackgroundColor,
        const Color(0xff141414));
    expect(buildAppTheme(Brightness.light, pureBlack: true).colorScheme,
        buildAppTheme(Brightness.light).colorScheme);
  });

  for (final brightness in Brightness.values) {
    test('neutral ${brightness.name} theme uses transparent surface tints', () {
      final theme = buildAppTheme(brightness);
      expect(theme.brightness, brightness);
      final colors = theme.colorScheme;
      expect(colors.surfaceTint, Colors.transparent);
      for (final surface in [
        colors.surface,
        colors.surfaceContainer,
        colors.surfaceContainerHigh,
      ]) {
        expect(surface.r, surface.g);
        expect(surface.g, surface.b);
      }
      expect(colors.surface, isNot(colors.surfaceContainer));
      expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
      expect(theme.cardTheme.surfaceTintColor, Colors.transparent);
      expect(theme.dialogTheme.surfaceTintColor, Colors.transparent);
      expect(theme.bottomSheetTheme.surfaceTintColor, Colors.transparent);
      expect(theme.popupMenuTheme.surfaceTintColor, Colors.transparent);
      expect(theme.dividerTheme.thickness, 0.5);
      expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
      for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
        expect(
          theme.pageTransitionsTheme.builders[platform],
          same(const PageTransitionsTheme().builders[TargetPlatform.iOS]),
        );
      }
      expect(
        theme.pageTransitionsTheme.builders[TargetPlatform.android],
        isA<ZoomPageTransitionsBuilder>(),
      );
    });
  }

  for (final reduceMotion in [false, true]) {
    testWidgets('press feedback and tap with reduceMotion=$reduceMotion', (
      tester,
    ) async {
      var taps = 0;
      await _mount(
        tester,
        (_) => Center(
          child: AppPressable(
            onPressed: () => taps++,
            child: const Text('Press'),
          ),
        ),
        reduceMotion: reduceMotion,
      );

      final feedback = find.descendant(
        of: find.byType(AppPressable),
        matching: find.byType(ScaleTransition),
      );
      final fade = find.descendant(
        of: find.byType(AppPressable),
        matching: find.byType(FadeTransition),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Press')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final scale = tester.widget<ScaleTransition>(feedback);
      final opacity = tester.widget<FadeTransition>(fade);
      expect(scale.scale.value, reduceMotion ? 1 : .97);
      expect(opacity.opacity.value, reduceMotion ? 1 : .85);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.widget<ScaleTransition>(feedback).scale.value, 1);
      expect(taps, 1);
    });
  }

  testWidgets(
      'toast replaces the active and queued messages and runs its action', (
    tester,
  ) async {
    late BuildContext context;
    var actions = 0;
    const barKey = ValueKey('bottom bar');
    await _mount(tester, (innerContext) {
      context = innerContext;
      return const SizedBox.shrink();
    }, bottomNavigationBar: const SizedBox(key: barKey, height: 58));

    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('Previous')));
    messenger.showSnackBar(const SnackBar(content: Text('Queued')));
    await tester.pumpAndSettle();
    showAppToast(context, 'Intermediate');
    showAppToast(
      context,
      'Latest',
      tone: AppToastTone.success,
      actionLabel: 'Undo',
      onAction: () => actions++,
    );
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Latest'), findsOneWidget);
    expect(
      tester.getBottomLeft(find.byType(SnackBar)).dy,
      lessThanOrEqualTo(tester.getTopLeft(find.byKey(barKey)).dy),
    );
    expect(find.text('Previous'), findsNothing);
    expect(find.text('Queued'), findsNothing);
    expect(find.text('Intermediate'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(actions, 1);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('toast action can show a follow-up toast', (tester) async {
    late BuildContext context;
    await _mount(tester, (innerContext) {
      context = innerContext;
      return const SizedBox.shrink();
    });
    showAppToast(
      context,
      'Deleted',
      actionLabel: 'Undo',
      onAction: () => showAppToast(context, 'Restored'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Deleted'), findsNothing);
    expect(find.text('Restored'), findsOneWidget);
  });

  testWidgets('action sheet shows selection and returns a dangerous action', (
    tester,
  ) async {
    late BuildContext context;
    await _mount(tester, (innerContext) {
      context = innerContext;
      return const SizedBox.shrink();
    });
    final result = showAppActionSheet<int>(
      context,
      title: 'Options',
      subtitle: 'Choose one',
      actions: const [
        AppSheetAction(
            value: 1, label: 'Keep', icon: Icons.bookmark, selected: true),
        AppSheetAction(
            value: 2, label: 'Delete', icon: Icons.delete, destructive: true),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('Options'), findsOneWidget);
    expect(find.text('Choose one'), findsOneWidget);
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    final delete = find.text('Delete');
    final colors = Theme.of(tester.element(delete)).colorScheme;
    expect(tester.widget<Text>(delete).style?.color, colors.error);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(await result, 2);
  });

  testWidgets('a long sheet heading fits a short viewport', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(450, 250);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late BuildContext context;
    await _mount(tester, (innerContext) {
      context = innerContext;
      return const SizedBox.shrink();
    });

    final result = showAppBottomSheet<bool>(
      context,
      title: 'Options',
      subtitle: List.filled(12, 'Details').join('\n'),
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('Done'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(await result, isTrue);
  });

  testWidgets('confirmation distinguishes dangerous confirmation and cancel', (
    tester,
  ) async {
    late BuildContext context;
    await _mount(tester, (innerContext) {
      context = innerContext;
      return const SizedBox.shrink();
    });
    Future<bool> show() => showAppConfirmDialog(
          context,
          title: 'Delete?',
          message: 'This removes the item.',
          cancelLabel: 'Cancel',
          confirmLabel: 'Delete',
          destructive: true,
        );
    final canceled = show();
    await tester.pumpAndSettle();
    expect(find.text('This removes the item.'), findsOneWidget);
    final confirm = find.widgetWithText(FilledButton, 'Delete');
    final colors = Theme.of(tester.element(confirm)).colorScheme;
    expect(
      tester.widget<FilledButton>(confirm).style?.backgroundColor?.resolve({}),
      colors.error,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(await canceled, isFalse);

    final confirmed = show();
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(await confirmed, isTrue);
  });

  testWidgets('segmented control slides to the selected option',
      (tester) async {
    var selected = 0;
    await _mount(
      tester,
      (_) => StatefulBuilder(
        builder: (context, setState) => AppSegmentedControl<int>(
          value: selected,
          segments: const {0: 'Latest', 1: 'Popular'},
          onChanged: (value) => setState(() => selected = value),
        ),
      ),
    );
    final thumb = find.descendant(
      of: find.byType(AppSegmentedControl<int>),
      matching: find.byType(AnimatedAlign),
    );
    expect(tester.widget<AnimatedAlign>(thumb).alignment,
        AlignmentDirectional.centerStart);
    await tester.tap(find.text('Popular'));
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(tester.widget<AnimatedAlign>(thumb).alignment,
        AlignmentDirectional.centerEnd);
    expect(find.byIcon(Icons.check), findsNothing);
  });

  testWidgets('the full segment is clickable next to a tall label', (
    tester,
  ) async {
    var selected = 0;
    await _mount(
      tester,
      (_) => AppSegmentedControl<int>(
        value: selected,
        segments: const {0: 'Several\nlines\nof text', 1: 'Short'},
        onChanged: (value) => selected = value,
      ),
    );
    final top = tester.getTopLeft(find.byType(AppSegmentedControl<int>)).dy;
    final shortCenter = tester.getCenter(find.text('Short'));
    await tester.tapAt(Offset(shortCenter.dx, top + 5));
    expect(selected, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('grouped rows render and dispatch row and switch taps',
      (tester) async {
    var rowTaps = 0;
    var enabled = false;
    await _mount(
      tester,
      (_) => StatefulBuilder(
        builder: (context, setState) => AppSection(
          title: 'Preferences',
          children: [
            AppRow(
              icon: Icons.language,
              title: 'Language',
              value: 'English',
              onTap: () => rowTaps++,
            ),
            AppSwitchRow(
              title: 'Notifications',
              value: enabled,
              onChanged: (value) => setState(() => enabled = value),
            ),
          ],
        ),
      ),
    );

    expect(find.text('Preferences'), findsOneWidget);
    expect(find.byIcon(Icons.language), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(tester.widget<Divider>(find.byType(Divider)).thickness, .5);
    await tester.tap(find.text('Language'));
    expect(rowTaps, 1);
    await tester.tap(find.text('Notifications'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tapAt(tester.getCenter(find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('cycle toggle flips between options and respects disabled state',
      (tester) async {
    var order = 0;
    var disabledCalls = 0;
    await _mount(
      tester,
      (_) => StatefulBuilder(
        builder: (context, setState) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppCycleToggle<int>(
              key: const ValueKey('enabled-cycle'),
              value: order,
              options: const [(0, 'Top'), (1, 'Latest')],
              onChanged: (next) => setState(() => order = next),
            ),
            AppCycleToggle<int>(
              key: const ValueKey('disabled-cycle'),
              value: 0,
              options: const [(0, 'Top'), (1, 'Latest')],
              onChanged: null,
            ),
          ],
        ),
      ),
    );

    final enabled = find.byKey(const ValueKey('enabled-cycle'));
    final disabled = find.byKey(const ValueKey('disabled-cycle'));
    expect(find.descendant(of: enabled, matching: find.text('Top')),
        findsOneWidget);
    expect(find.byIcon(Icons.swap_vert_rounded), findsNWidgets(2));

    await tester.tap(enabled);
    await tester.pumpAndSettle();
    expect(order, 1);
    expect(find.descendant(of: enabled, matching: find.text('Latest')),
        findsOneWidget);

    await tester.tap(enabled);
    await tester.pumpAndSettle();
    expect(order, 0);
    expect(find.descendant(of: enabled, matching: find.text('Top')),
        findsOneWidget);

    await tester.tap(disabled);
    await tester.pumpAndSettle();
    expect(disabledCalls, 0);
    expect(find.descendant(of: disabled, matching: find.text('Top')),
        findsOneWidget);
  });

  testWidgets(
      'choice menu button opens anchored popover and only fires on change',
      (tester) async {
    var selected = false;
    var calls = 0;
    await _mount(
      tester,
      (_) => StatefulBuilder(
        builder: (context, setState) => Center(
          child: AppChoiceMenuButton<bool>(
            key: const ValueKey('choice-menu-btn'),
            value: selected,
            displayLabel: selected ? 'Original' : 'All (42)',
            highlighted: selected,
            options: const [
              AppChoiceOption(value: false, label: 'All'),
              AppChoiceOption(value: true, label: 'Original'),
            ],
            onChanged: (next) {
              calls++;
              setState(() => selected = next);
            },
          ),
        ),
      ),
    );

    final btn = find.byKey(const ValueKey('choice-menu-btn'));
    expect(find.descendant(of: btn, matching: find.text('All (42)')),
        findsOneWidget);
    expect(find.byIcon(Icons.arrow_drop_down_rounded), findsOneWidget);

    // Selecting the alternate option invokes onChanged and updates the label.
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Original'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);

    await tester.tap(find.text('Original'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(selected, isTrue);
    expect(find.descendant(of: btn, matching: find.text('Original')),
        findsOneWidget);

    // Re-selecting the current option does not fire onChanged.
    await tester.tap(btn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Original').last);
    await tester.pumpAndSettle();
    expect(calls, 1);

    // Dismissing outside does not change selection.
    await tester.tap(btn);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(selected, isTrue);
  });
}
