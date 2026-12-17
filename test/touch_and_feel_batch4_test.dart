import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/navigation/tab_swipe_pages.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/account_library_page.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: home,
    );

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('tab curve follows the 620 spring between exact endpoints', () {
    expect(snappySpringDuration, const Duration(milliseconds: 260));
    expect(snappySpringCurve.transform(0), 0);
    expect(snappySpringCurve.transform(1), 1);
    final spring =
        SpringSimulation(SnappyPageScrollPhysics.defaultSpring, 0, 1, 0);
    var last = 0.0;
    for (var i = 1; i < 100; i++) {
      final x = snappySpringCurve.transform(i / 100);
      expect(x, greaterThan(last));
      expect(x, closeTo(spring.x(.26 * i / 100), 1e-8));
      last = x;
    }
  });
  for (final brightness in Brightness.values) {
    testWidgets('badge and segmented track in $brightness', (tester) async {
      final theme =
          buildAppTheme(brightness, pureBlack: brightness == Brightness.dark);
      final colors = theme.colorScheme;
      await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
              body: Column(children: [
            const AppBadge(label: 'Public'),
            AppSegmentedControl<int>(
                value: 0, segments: const {0: 'A', 1: 'B'}, onChanged: (_) {})
          ]))));
      Iterable<BoxDecoration> boxes(Finder root) => tester
          .widgetList<DecoratedBox>(
              find.descendant(of: root, matching: find.byType(DecoratedBox)))
          .map((w) => w.decoration)
          .whereType<BoxDecoration>();
      final badge = boxes(find.byType(AppBadge)).first;
      expect(badge.borderRadius, BorderRadius.circular(appBadgeRadius));
      expect(badge.color, colors.secondaryContainer);
      final track = boxes(find.byType(AppSegmentedControl<int>));
      expect(
          track.first.border,
          appIsAmoled(colors)
              ? Border.fromBorderSide(appSurfaceBorder(colors))
              : null);
      expect(track.first.color, colors.surfaceContainer);
      expect(
          track.map((b) => b.color),
          contains(brightness == Brightness.dark
              ? colors.surfaceContainerHighest
              : colors.surfaceContainerLowest));
    });
  }
  testWidgets('disclosure respects parent state and local toggles',
      (tester) async {
    bool? requested;
    Future<void> show(bool? expanded) => tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AppDisclosure(
                title: 'Show',
                expanded: expanded,
                onExpandedChanged: (v) => requested = v,
                children: const [Text('Detail')]))));
    await show(false);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(requested, true);
    expect(find.text('Detail'), findsNothing);
    await show(true);
    expect(find.text('Detail'), findsOneWidget);
    await show(null);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text('Detail'), findsOneWidget);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text('Detail'), findsNothing);
  });
  testWidgets('accessible navigation jumps without echoing selection',
      (tester) async {
    final selections = <int>[];
    Widget pager(int selected) => _app(MediaQuery(
          data: const MediaQueryData(accessibleNavigation: true),
          child: SwipeableTabPages<int>(
            tabs: const [0, 1, 2],
            selected: selected,
            onSelected: selections.add,
            pageBuilder: (_, index) => Text('Page $index'),
          ),
        ));
    await tester.pumpWidget(pager(0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(pager(2));
    final controller =
        tester.widget<PageView>(find.byType(PageView)).controller!;
    expect(controller.page, 2);
    expect(controller.position.isScrollingNotifier.value, isFalse);
    await tester.pumpAndSettle();
    expect(selections, isEmpty);
  });

  testWidgets('library tap and swipe each produce one selection',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var count = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.arguments == 'HapticFeedbackType.selectionClick') count++;
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    Future<Map<String, dynamic>> get(Uri uri) async =>
        uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': 42}
            : {
                'ok': 1,
                'data': {'status': [], 'list': []}
              };
    await tester.pumpWidget(_app(AccountLibraryPage(
        uid: '42',
        api: AccountLibraryApi(getJson: get),
        detailApi: PostDetailApi(getJson: get),
        onLogin: () {})));
    await tester.pumpAndSettle();
    final tabs = find.byType(HomeStyleTabs<AccountLibraryTab>);
    final pages = find.byType(SwipeableTabPages<AccountLibraryTab>);
    expect(pages, findsOneWidget);
    await tester.tap(find.text('我的点赞'));
    await tester.pumpAndSettle();
    expect(tester.widget<HomeStyleTabs<AccountLibraryTab>>(tabs).selected,
        AccountLibraryTab.likes);
    expect(count, 1);
    await tester.drag(pages, const Offset(650, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<HomeStyleTabs<AccountLibraryTab>>(tabs).selected,
        AccountLibraryTab.favorites);
    expect(count, 2);
  });
  testWidgets('home tap tracks the spring without visiting the middle board',
      (tester) async {
    final built = <int>{};
    final selected = <int?>[];
    await tester.pumpWidget(_app(ClientShell(
        feedBuilder: (id, scroll) {
          built.add(id);
          return ListView(controller: scroll);
        },
        onFeedSelected: selected.add,
        accountStatus: '',
        authenticated: true,
        onLogin: () {},
        onSearch: (_, __) {},
        onProfile: () {},
        onClearSession: () async {})));
    await tester.pumpAndSettle();
    expect(built, {3});
    await tester.tap(find.byKey(const ValueKey('home-tab-recommended')));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final controller = tester
        .widget<PageView>(find.byKey(const ValueKey('home-board-pages')))
        .controller!;
    expect(controller.page, closeTo(2 * snappySpringCurve.transform(.25), .01));
    expect(
        tester
            .widget<HomeStyleTabs<String>>(
                find.byType(HomeStyleTabs<String>).first)
            .page!
            .value,
        closeTo(controller.page!, .001));
    await tester.pumpAndSettle();
    expect(controller.page, 2);
    expect(built, {3, 0});
    expect(selected, isNot(contains(2)));
    expect(selected.where((id) => id == 0), hasLength(1));
  });
}
