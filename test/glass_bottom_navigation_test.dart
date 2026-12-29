import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/ui/system_long_press.dart';

void main() {
  testWidgets('bar is a plain flush icon-only strip without glass or labels', (
    tester,
  ) async {
    await _pumpBar(tester, count: 4, onSelected: (_) {});

    expect(find.byType(GlassTabBar), findsNothing);
    final bar = tester.getRect(find.byType(GlassBottomNavigation));
    expect(bar.width, 800);
    expect(bar.height, 50);
    expect(bar.bottom, 600);
    for (final label in _labels.take(4)) {
      expect(find.text(label), findsNothing, reason: label);
      expect(find.byTooltip(label), findsOneWidget, reason: label);
    }
    expect(find.byType(Icon), findsNWidgets(4));
  });

  testWidgets('only tabs receive taps and selected tabs can be tapped again', (
    tester,
  ) async {
    final activations = <int>[];
    await _pumpBar(tester, count: 4, onSelected: activations.add);

    final home = find.bySemanticsLabel('Home');
    expect(
        tester.getSemantics(home).flagsCollection.isSelected, Tristate.isTrue);
    await tester.tapAt(tester.getCenter(home));
    await tester.tapAt(tester.getCenter(home));
    final inbox = find.bySemanticsLabel('消息');
    await tester.tapAt(tester.getCenter(inbox));
    await tester.pumpAndSettle();
    expect(activations, [0, 0, 1]);
    expect(
        tester.getSemantics(inbox).flagsCollection.isSelected, Tristate.isTrue);
  });

  testWidgets('six tabs fit equally and keep the unread badge', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(300, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpBar(tester, count: 6, onSelected: (_) {});

    expect(tester.getSize(find.byType(GlassBottomNavigation)).width, 300);
    final tabWidth = tester.getSize(find.bySemanticsLabel(_labels.first)).width;
    expect(tabWidth, 50);
    for (final label in _labels.skip(1)) {
      expect(
        tester.getSize(find.bySemanticsLabel(label)).width,
        closeTo(tabWidth, 0.01),
      );
    }
    expect(find.byType(Badge), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging across the bar does not select a destination', (
    tester,
  ) async {
    final activations = <int>[];
    await _pumpBar(tester, count: 4, onSelected: activations.add);

    await tester.dragFrom(
      tester.getCenter(find.bySemanticsLabel('Home')),
      const Offset(190, 0),
    );
    await tester.pumpAndSettle();
    expect(activations, isEmpty);
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Home'))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
  });

  testWidgets('long-press destinations ignore taps and fire the hold callback',
      (tester) async {
    final activations = <int>[];
    final holds = <int>[];
    final hints = <int>[];
    await _pumpBar(
      tester,
      count: 4,
      onSelected: activations.add,
      onLongPress: {2: () => holds.add(2)},
      onLongPressShortTap: {2: () => hints.add(2)},
    );
    final compose = tester.getCenter(find.bySemanticsLabel(_labels[2]));
    await tester.tapAt(compose);
    await tester.pumpAndSettle();
    expect(activations, isEmpty);
    expect(holds, isEmpty);
    expect(hints, [2]);
    await tester.longPressAt(compose);
    await tester.pumpAndSettle();
    expect(activations, isEmpty);
    expect(holds, [2]);
    expect(hints, [2]);
  });

  testWidgets(
      'long-press destination reads SystemLongPressTimeout and ignores short holds or drags',
      (tester) async {
    const channel = MethodChannel('weibo/device_info');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'longPressTimeoutMs' ? 400 : null,
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      SystemLongPressTimeout.resetForTest();
    });

    await SystemLongPressTimeout.load();
    expect(SystemLongPressTimeout.current, const Duration(milliseconds: 400));

    final activations = <int>[];
    final holds = <int>[];
    final hints = <int>[];
    await _pumpBar(
      tester,
      count: 4,
      onSelected: activations.add,
      onLongPress: {2: () => holds.add(2)},
      onLongPressShortTap: {2: () => hints.add(2)},
    );
    final compose = tester.getCenter(find.bySemanticsLabel(_labels[2]));

    // 250ms press and release triggers short-tap hint only (threshold is 400ms).
    final quick = await tester.startGesture(compose);
    await tester.pump(const Duration(milliseconds: 250));
    expect(holds, isEmpty);
    await quick.up();
    await tester.pumpAndSettle();
    expect(holds, isEmpty);
    expect(hints, [2]);

    // Dragging >30px cancels long press and does not trigger hint.
    final drag = await tester.startGesture(compose);
    await tester.pump(const Duration(milliseconds: 60));
    await drag.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 360));
    await drag.up();
    await tester.pumpAndSettle();
    expect(holds, isEmpty);
    expect(hints, [2]);

    // 410ms hold (matching mocked 400ms system timeout) fires long-press.
    final hold = await tester.startGesture(compose);
    await tester.pump(const Duration(milliseconds: 410));
    expect(holds, [2]);
    await hold.up();
    await tester.pumpAndSettle();
    expect(activations, isEmpty);
    expect(hints, [2]);
  });

  testWidgets('bar follows the app theme colors', (tester) async {
    await _pumpBar(
      tester,
      count: 5,
      mode: ThemeMode.dark,
      onSelected: (_) {},
    );
    final context = tester.element(find.byType(GlassBottomNavigation));
    final decoration = tester
        .widget<DecoratedBox>(find
            .descendant(
                of: find.byType(GlassBottomNavigation),
                matching: find.byType(DecoratedBox))
            .first)
        .decoration as BoxDecoration;
    expect(
      decoration.color,
      Theme.of(context).scaffoldBackgroundColor.withValues(alpha: .82),
    );
    expect(Theme.of(context).brightness, Brightness.dark);
  });
}

const _labels = ['Home', '消息', '发现', '搜索', '订阅', '超话'];

Future<void> _pumpBar(
  WidgetTester tester, {
  required int count,
  required ValueChanged<int> onSelected,
  ThemeMode mode = ThemeMode.light,
  Map<int, VoidCallback> onLongPress = const {},
  Map<int, VoidCallback> onLongPressShortTap = const {},
}) async {
  var index = 0;
  await tester.pumpWidget(
    MaterialApp(
      themeMode: mode,
      darkTheme: ThemeData.dark(),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: StatefulBuilder(
            builder: (context, setState) => GlassBottomNavigation(
              destinations: [
                for (var i = 0; i < count; i++)
                  NavigationDestination(
                    icon: i == 1
                        ? const Badge(child: Icon(Icons.mail_outline))
                        : const Icon(Icons.circle_outlined),
                    selectedIcon: i == 1
                        ? const Badge(child: Icon(Icons.mail))
                        : const Icon(Icons.circle),
                    label: _labels[i],
                  ),
              ],
              onLongPress: onLongPress,
              onLongPressShortTap: onLongPressShortTap,
              selectedIndex: index,
              onDestinationSelected: (value) {
                onSelected(value);
                setState(() => index = value);
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
