import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Widget shell() {
    Future<Map<String, dynamic>> get(Uri uri) async => {
          'ok': 1,
          'data': uri.path == '/ajax/side/hotSearch'
              ? {
                  'realtime': [
                    {'word': 'Hot topic', 'rank': 0}
                  ]
                }
              : {'cards': []},
        };
    return MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 24),
          viewPadding: const EdgeInsets.only(top: 24),
        ),
        child: child!,
      ),
      home: ClientShell(
        feedBuilder: (_, scroll) => ListView(controller: scroll),
        onFeedSelected: (_) {},
        accountStatus: 'Guest',
        authenticated: false,
        onLogin: () {},
        onSearch: (_, __) {},
        onProfile: () {},
        onClearSession: () async {},
        searchBuilder: (_, controller, hot) => SearchPage(
          api: SearchApi(getJson: get),
          detailApi: PostDetailApi(getJson: get),
          embedded: true,
          tabController: controller,
          showHotSearch: hot,
        ),
      ),
    );
  }

  testWidgets('root search uses one search toolbar above hot topics',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.descendant(
      of: find.byType(GlassBottomNavigation),
      matching: find.bySemanticsLabel('Search'),
    )));
    await tester.pumpAndSettle();

    expect(find.byType(AppBar), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AppBar), matching: find.byType(TextField)),
        findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(BackButton), findsNothing);
    final field = tester.getRect(find.byType(TextField));
    final scopes = tester.getRect(find.byType(HomeStyleTabs<SearchKind>));
    expect(scopes.top, greaterThanOrEqualTo(24));
    expect(field.bottom, lessThan(scopes.top));
    expect(tester.getTopLeft(find.text('Hot topic')).dy,
        greaterThan(field.bottom));

    await tester.enterText(find.byType(TextField), 'kept query');
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.descendant(
      of: find.byType(GlassBottomNavigation),
      matching: find.bySemanticsLabel('Search'),
    )));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'kept query');
  });

  testWidgets(
      'embedded search keeps the fixed shell bar with a legacy preference',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.show_bottom_bar': 'false'});
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final bar = find.byType(GlassBottomNavigation);
    await tester.tapAt(tester.getCenter(find.descendant(
      of: bar,
      matching: find.bySemanticsLabel('Search'),
    )));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(AppBar), matching: find.byType(TextField)),
        findsOneWidget);
    expect(find.byIcon(Icons.menu), findsNothing);
    expect(tester.widget<GlassBottomNavigation>(bar).selectedIndex, 1);
  });

  testWidgets('compact banner supports small screens and large text submission',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <Uri>[];
    Future<Map<String, dynamic>> get(Uri uri) async {
      requests.add(uri);
      return {'ok': 1, 'statuses': [], 'total_number': 0};
    }

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
        child: child!,
      ),
      home: SearchPage(
        api: SearchApi(getJson: get),
        detailApi: PostDetailApi(getJson: get),
        initialKind: SearchKind.following,
      ),
    ));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(AppBar), matching: find.byType(TextField)),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField), 'compact');
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['q'], 'compact');
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    await tester.enterText(find.byType(TextField), 'keyboard');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['q'], 'keyboard');
  });

  testWidgets('profile search retains back navigation and advanced filters',
      (tester) async {
    final requests = <Uri>[];
    Future<Map<String, dynamic>> get(Uri uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {'list': [], 'total': 0, 'since_id': '-1'}
      };
    }

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => SearchPage(
                      api: SearchApi(getJson: get, profileUid: '42'),
                      detailApi: PostDetailApi(getJson: get),
                      showHotSearch: true,
                    ),
                  )),
                  child: const Text('Open profile search'),
                ),
              )),
    ));
    await tester.tap(find.text('Open profile search'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AppBar), matching: find.byType(TextField)),
        findsOneWidget);
    expect(find.byTooltip('Search scope'), findsNothing);
    await tester.enterText(find.byType(TextField), 'unsubmitted');
    await tester.pump();
    expect(find.byTooltip('Clear'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.text('With images'), findsNothing);
    await tester.tap(find.text('Advanced search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('With images'));
    await tester.tap(find.text('Start date'));
    await tester.pumpAndSettle();
    final datePicker =
        tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    final date = datePicker.initialDate!;
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Start date'), findsOneWidget);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(requests.last.path, '/ajax/statuses/searchProfile');
    expect(requests.last.queryParameters['uid'], '42');
    expect(requests.last.queryParameters['haspic'], '1');
    expect(requests.last.queryParameters['starttime'],
        '${date.millisecondsSinceEpoch ~/ 1000}');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Open profile search'), findsOneWidget);
  });
}
