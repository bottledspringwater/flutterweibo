import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/navigation/deferred_tab_page.dart';

Widget host(Widget page) => MaterialApp(home: Scaffold(body: page));

void main() {
  testWidgets('waits for session readiness before caching a new owner page',
      (tester) async {
    final calls = <int>[];
    Widget app(int owner, bool ready) => host(DeferredTabPage(
          owner: owner,
          ready: ready,
          create: () async {
            calls.add(owner);
            return Text('account $owner');
          },
        ));
    await tester.pumpWidget(app(1, true));
    await tester.pumpAndSettle();
    expect(find.text('account 1'), findsOneWidget);
    await tester.pumpWidget(app(2, false));
    await tester.pump();
    expect(calls, [1]);
    expect(find.text('account 1'), findsNothing);
    await tester.pumpWidget(app(2, true));
    await tester.pumpAndSettle();
    expect(calls, [1, 2]);
    expect(find.text('account 2'), findsOneWidget);
    await tester.pumpWidget(app(2, true));
    await tester.pumpAndSettle();
    expect(calls, [1, 2]);
  });

  testWidgets(
      'late page creation for an old account cannot replace current content',
      (tester) async {
    final earlier = Completer<Widget?>();
    Widget app(int owner) => host(DeferredTabPage(
        owner: owner,
        ready: true,
        create: () => owner == 1
            ? earlier.future
            : Future.value(const Text('current account'))));
    await tester.pumpWidget(app(1));
    await tester.pump();
    await tester.pumpWidget(app(2));
    await tester.pumpAndSettle();
    earlier.complete(const Text('old account'));
    await tester.pumpAndSettle();
    expect(find.text('old account'), findsNothing);
    expect(find.text('current account'), findsOneWidget);
  });
  testWidgets(
      'pending construction is retried after a session transition with the same owner',
      (tester) async {
    final pending = Completer<Widget?>();
    var calls = 0;
    Widget app(bool ready) => host(DeferredTabPage(
        owner: 1,
        ready: ready,
        create: () {
          calls++;
          return calls == 1
              ? pending.future
              : Future.value(const Text('ready page'));
        }));
    await tester.pumpWidget(app(true));
    await tester.pump();
    await tester.pumpWidget(app(false));
    await tester.pump();
    pending.complete(null);
    await tester.pump();
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('ready page'), findsOneWidget);
  });

  testWidgets('a completed same-account page keeps its state during a recheck',
      (tester) async {
    Widget app(bool ready) => host(DeferredTabPage(
        owner: 1, ready: ready, create: () async => const TextField()));
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'keep input');
    await tester.pumpWidget(app(false));
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(find.text('keep input'), findsOneWidget);
  });
}
