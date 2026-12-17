import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';

Future<void> verifyReadingReturn(
    WidgetTester tester, Finder list, ScrollController scroll) async {
  final pill = find.text('回到刚才');
  Future<void> drag(double distance) async {
    await tester.drag(list, Offset(0, distance));
    await tester.pumpAndSettle();
  }

  Future<void> top() async {
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    expect(scroll.offset, scroll.position.minScrollExtent);
    expect(pill, findsOneWidget);
  }

  scroll.jumpTo(119);
  await tester.pumpAndSettle();
  scrollControllerToTop(scroll);
  await tester.pumpAndSettle();
  expect(pill, findsNothing);

  await drag(-1600);
  await drag(-1200);
  final anchor = scroll.offset;
  await drag(260);
  expect(pill, findsNothing);
  await drag(1100);
  expect(pill, findsOneWidget);
  await tester.tap(pill);
  await tester.pumpAndSettle();
  expect(scroll.offset, closeTo(anchor, 8));
  expect(pill, findsNothing);
  await drag(1300);
  expect(pill, findsNothing);
  await drag(-1500);
  await drag(1300);
  expect(pill, findsOneWidget);
  await drag(-800);
  expect(pill, findsNothing);
  final before = scroll.offset;
  await top();
  await tester.tap(pill);
  await tester.pumpAndSettle();
  expect(scroll.offset, closeTo(before, 8));
  expect(pill, findsNothing);
  await top();
  await tester.pump(const Duration(seconds: 7));
  expect(pill, findsOneWidget);
  await tester.pump(const Duration(seconds: 1));
  expect(pill, findsNothing);
  await drag(-2200);
  await drag(700);
  await drag(-200);
  await drag(700);
  expect(pill, findsNothing);
  await drag(-1500);
  await top();
  await tester.pumpWidget(const SizedBox.shrink());
}
