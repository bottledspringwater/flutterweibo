import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/settings/official_blocking.dart';
import 'package:flutterweibo/settings/official_blocking_page.dart';
import 'package:flutterweibo/ui/app_ui.dart';

void main() {
  testWidgets(
      'keyword add dialog submits explicit selected ranges and displays the reread entry',
      (tester) async {
    var created = false;
    Map<String, dynamic>? sent;
    final settings = OfficialBlockingSettings(
      owner: () => ('7', 1, 1),
      getJson: (uri) async {
        if (uri.host == 'm.weibo.cn')
          return {
            'ok': 1,
            'data': {'uid': '7', 'login': true}
          };
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '7'};
        return {
          'ok': 1,
          'card_group': [
            if (created) {'title_sub': 'hello', 'desc': '互动'}
          ],
          'next_cursor': 0
        };
      },
      postJson: (uri, body) async {
        sent = body;
        created = true;
        return {'ok': 1};
      },
    );
    addTearDown(settings.dispose);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: OfficialBlockingPage(
          settings: settings, kind: OfficialBlockingKind.keywords),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Weibo muted keyword'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.tap(find.text('Feed posts'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Hide'));
    await tester.pumpAndSettle();
    expect(sent, {'value': 'hello', 'status': 0, 'comment': 1});
    expect(find.text('hello'), findsOneWidget);
    expect(find.text('互动'), findsOneWidget);
  });

  testWidgets(
      'failed keyword creation keeps text and selected ranges for manual retry',
      (tester) async {
    var attempts = 0;
    var created = false;
    final sent = <Map<String, dynamic>>[];
    final settings = OfficialBlockingSettings(
      owner: () => ('7', 1, 1),
      getJson: (uri) async {
        if (uri.host == 'm.weibo.cn')
          return {
            'ok': 1,
            'data': {'uid': '7', 'login': true}
          };
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '7'};
        return {
          'ok': 1,
          'card_group': [
            if (created) {'title_sub': 'hello', 'desc': '互动'}
          ],
          'next_cursor': 0
        };
      },
      postJson: (uri, body) async {
        attempts++;
        sent.add(body);
        if (attempts == 1) throw StateError('offline');
        created = true;
        return {'ok': 1};
      },
    );
    addTearDown(settings.dispose);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: OfficialBlockingPage(
          settings: settings, kind: OfficialBlockingKind.keywords),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Weibo muted keyword'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.tap(find.text('Feed posts'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Hide'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'hello');
    expect(
        tester
            .widgetList<AppCheckboxRow>(find.byType(AppCheckboxRow))
            .map((w) => w.value),
        [false, true]);
    expect(attempts, 1);
    await tester.tap(find.widgetWithText(FilledButton, 'Hide'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(sent, [
      {'value': 'hello', 'status': 0, 'comment': 1},
      {'value': 'hello', 'status': 0, 'comment': 1}
    ]);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('hello'), findsOneWidget);
  });

  testWidgets(
      'short official directories auto-page and stop until retry after failure',
      (tester) async {
    final pages = <int>[];
    var fail = true;
    var writes = 0;
    final settings = OfficialBlockingSettings(
      owner: () => ('7', 1, 1),
      getJson: (uri) async {
        if (uri.host == 'm.weibo.cn') {
          return {
            'ok': 1,
            'data': {'uid': '7', 'login': true}
          };
        }
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '7'};
        final page = int.parse(uri.queryParameters['page']!);
        pages.add(page);
        if (page == 2 && fail) throw StateError('network');
        return {
          'ok': 1,
          'card_group': [
            {'mid': '${10 + page}', 'title_sub': 'Post $page', 'desc1': 'scope'}
          ],
          'next_cursor': page == 1 ? 2 : 0
        };
      },
      postForm: (_, __) async {
        writes++;
        return {'ok': 1};
      },
    );
    addTearDown(settings.dispose);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: OfficialBlockingPage(
          settings: settings, kind: OfficialBlockingKind.posts),
    ));
    await tester.pumpAndSettle();
    expect(pages, [1, 2]);
    expect(find.text('Post 1'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(pages, [1, 2]);
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(pages, [1, 2, 2]);
    expect(find.text('Post 2'), findsOneWidget);
    await tester.tap(find.text('Unblock').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, 0);
    await tester.tap(find.text('Unblock').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Unblock'));
    await tester.pumpAndSettle();
    expect(writes, 1);
    expect(find.text('Post 1'), findsOneWidget);
    expect(find.text("Couldn't confirm the change. Refresh to check."),
        findsOneWidget);
  });
}
