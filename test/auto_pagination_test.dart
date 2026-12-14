import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/widgets/auto_pagination.dart';

void main() {
  testWidgets('short pages fill the viewport and repeated progress stops',
      (tester) async {
    var requests = 0;
    var count = 1;
    await tester.pumpWidget(
        MaterialApp(home: StatefulBuilder(builder: (context, update) {
      return Scaffold(
          body: AutoPagination(
        enabled: true,
        progress: count,
        onLoadMore: () async {
          requests++;
          if (requests == 1) update(() => count = 2);
        },
        child: ListView(
            children: [for (var i = 0; i < count; i++) Text('row $i')]),
      ));
    })));
    await tester.pumpAndSettle();
    expect(requests, 2);
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(requests, 3);
  });

  testWidgets('scroll near the end loads once while request is pending',
      (tester) async {
    var requests = 0;
    final pending = Completer<void>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AutoPagination(
      enabled: true,
      progress: 1,
      onLoadMore: () {
        requests++;
        return pending.future;
      },
      child: ListView(children: [
        for (var i = 0; i < 30; i++) SizedBox(height: 80, child: Text('$i'))
      ]),
    ))));
    await tester.pumpAndSettle();
    expect(requests, 0);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(requests, 1);
    pending.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('disabled pagination never requests another page',
      (tester) async {
    var requests = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AutoPagination(
      enabled: false,
      progress: 1,
      onLoadMore: () async {
        requests++;
      },
      child: ListView(children: const [Text('empty or failed page')]),
    ))));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(requests, 0);
  });
  testWidgets('hidden lists pause and resume automatic loading',
      (tester) async {
    var requests = 0;
    Widget tree(bool visible) => MaterialApp(
            home: Scaffold(
                body: TickerMode(
          enabled: visible,
          child: AutoPagination(
            enabled: true,
            progress: 1,
            onLoadMore: () async {
              requests++;
            },
            child: ListView(children: const [Text('short page')]),
          ),
        )));
    await tester.pumpWidget(tree(false));
    await tester.pumpAndSettle();
    expect(requests, 0);
    await tester.pumpWidget(tree(true));
    await tester.pumpAndSettle();
    expect(requests, 1);
  });

  testWidgets('a failed page waits for retry and keeps existing content',
      (tester) async {
    var requests = 0;
    var busy = false;
    var failed = false;
    var more = true;
    late StateSetter update;
    Future<void> load() async {
      update(() => busy = true);
      await Future<void>.value();
      requests++;
      update(() {
        busy = false;
        failed = requests == 1;
        more = failed;
      });
    }

    await tester.pumpWidget(
        MaterialApp(home: StatefulBuilder(builder: (context, setState) {
      update = setState;
      return Scaffold(
          body: AutoPagination(
        enabled: !busy && !failed && more,
        progress: 1,
        onLoadMore: load,
        child: ListView(children: [
          const Text('existing content'),
          PaginationFooter(
              loading: busy,
              hasMore: more,
              error: failed ? 'connection interrupted' : null,
              onLoadMore: load,
              onRetry: load),
        ]),
      ));
    })));
    await tester.pumpAndSettle();
    expect(requests, 1);
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.text('existing content'), findsOneWidget);
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    expect(requests, 2);
    expect(find.text('connection interrupted'), findsNothing);
    expect(find.text('existing content'), findsOneWidget);
  });

  testWidgets('auto pagination caps consecutive automatic loads at 2 until user scrolls',
      (tester) async {
    var requests = 0;
    var cursor = 1;
    late StateSetter update;
    await tester.pumpWidget(
        MaterialApp(home: StatefulBuilder(builder: (context, setState) {
      update = setState;
      return Scaffold(
          body: AutoPagination(
        enabled: true,
        progress: cursor,
        onLoadMore: () async {
          requests++;
          update(() => cursor++);
        },
        child: ListView(children: const [Text('filtered empty page')]),
      ));
    })));
    await tester.pumpAndSettle();
    expect(requests, AutoPagination.maxConsecutiveAutoLoads);
    expect(requests, 2);

    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    // Scrolling resets the auto-load budget for at most 2 more consecutive loads.
    expect(requests, 4);
  });

  testWidgets('PaginationFooter renders and copies diagnosticTag without crashing',
      (tester) async {
    var retried = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PaginationFooter(
          loading: false,
          hasMore: true,
          error: '请求失败',
          diagnosticTag: '[desktop] HTTP 432 · rateLimited · /ajax/profile/info',
          onLoadMore: () {},
          onRetry: () => retried = true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('[desktop] HTTP 432 · rateLimited · /ajax/profile/info'),
        findsOneWidget);
    await tester.tap(
        find.text('[desktop] HTTP 432 · rateLimited · /ajax/profile/info'));
    await tester.pumpAndSettle();
    expect(retried, isFalse);

    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    expect(retried, isTrue);
  });
}
