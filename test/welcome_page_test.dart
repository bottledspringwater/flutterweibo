import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/onboarding/welcome_page.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:material_ui/material_ui.dart';
import 'dart:io';

void main() {
  testWidgets('WelcomePage shows notification step and requests permission',
      (tester) async {
    var loggedIn = false;
    var notificationsGranted = false;
    var requested = 0;

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: WelcomePage(
        isLoggedIn: () => loggedIn,
        onLogin: () async => loggedIn = true,
        checkNotificationPermission: () async => notificationsGranted,
        requestNotificationPermission: () async {
          requested++;
          notificationsGranted = true;
          return true;
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('欢迎使用 FlutterWeibo'), findsOneWidget);
    expect(find.text('登录微博账号'), findsOneWidget);
    expect(find.text('开启消息通知'), findsOneWidget);
    expect(find.text('跳过'), findsOneWidget);
    expect(find.text('开始使用'), findsOneWidget);

    await tester.tap(find.text('开启消息通知'));
    await tester.pumpAndSettle();
    expect(requested, 1);
    expect(find.text('已开启'), findsOneWidget);
  });

  testWidgets('WelcomePage localizes cleanly in English', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: WelcomePage(
        isLoggedIn: () => false,
        onLogin: () async {},
        checkNotificationPermission: () async => false,
        requestNotificationPermission: () async => false,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to FlutterWeibo'), findsOneWidget);
    expect(find.text('Allow notifications'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.text('Get started'), findsOneWidget);
  });

  testWidgets(
      'ReadingHistoryPage and SearchPage Local tab live-refresh when new post is recorded',
      (tester) async {
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 60 && !ready(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
      expect(ready(), isTrue);
    }

    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('weibo-history-live-');
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      addTearDown(() async {
        await store.close();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      const first = WeiboPost(id: '101', author: '作者A', text: '旧的历史微博');
      const second = WeiboPost(id: '102', author: '作者B', text: '刚刚点开的新微博');
      await store.record('1', first);

      final detailApi =
          PostDetailApi(getJson: (_) async => {'ok': 1, 'data': {}});

      // 1. Embedded ReadingHistoryPage (我的 -> 历史) renders compact single-row toolbar
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: ReadingHistoryPage(
            store: store, uid: '1', api: detailApi, embedded: true),
      ));
      await until(
          () => find.text('旧的历史微博', findRichText: true).evaluate().isNotEmpty);
      expect(find.text('刚刚点开的新微博', findRichText: true), findsNothing);
      expect(find.byType(AppBar), findsNothing);
      expect(find.byTooltip('含媒体'), findsOneWidget);
      expect(find.text('选择'), findsOneWidget);
      expect(find.byTooltip('清空浏览历史？'), findsOneWidget);

      await store.record('1', second);
      await until(() =>
          find.text('刚刚点开的新微博', findRichText: true).evaluate().isNotEmpty);

      // Media filter toggle works inline inside compact toolbar.
      await tester.tap(find.byTooltip('含媒体'));
      await tester.pump();
      expect(find.text('没有匹配的微博'), findsOneWidget);
      await tester.tap(find.byTooltip('全部'));
      await tester.pump();
      expect(find.text('刚刚点开的新微博', findRichText: true), findsOneWidget);

      // 2. SearchPage with readHistory live-refreshes on revision bump
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: SearchPage(
          initialKind: SearchKind.history,
          readingHistoryRevision: store.historyRevision,
          api: SearchApi(
            getJson: (_) async => {'ok': 1, 'data': {'cards': []}},
            readHistory: () => store.history('1'),
          ),
          detailApi: detailApi,
        ),
      ));
      await until(() =>
          find.text('刚刚点开的新微博', findRichText: true).evaluate().isNotEmpty);

      const third = WeiboPost(id: '103', author: '作者C', text: '最新浏览第三条');
      await store.record('1', third);
      await until(() =>
          find.text('最新浏览第三条', findRichText: true).evaluate().isNotEmpty);

      // 3. Default global SearchPage without readHistory omits the Local tab.
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: SearchPage(
          api: SearchApi(
            getJson: (_) async => {'ok': 1, 'data': {'cards': []}},
          ),
          detailApi: detailApi,
        ),
      ));
      await tester.pump();
      expect(find.text('本地'), findsNothing);
      expect(find.text('综合'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
