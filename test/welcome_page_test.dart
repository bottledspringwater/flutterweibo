import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/notifications/notification_platform.dart';
import 'package:flutterweibo/onboarding/welcome_page.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:material_ui/material_ui.dart';

const _zhDelegates = [
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

void main() {
  setUp(() {
    AppPreferencesStore.instance.resetForTest();
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    AppPreferencesStore.instance.resetForTest();
  });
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
      'WelcomePage hides auto-start row on Pixel/non-OEM Android and shows battery row',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
    const channel = MethodChannel('weibo/notification_settings');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'ignoringBatteryOptimizations' => false,
        'hasAutoStartSettings' => false,
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: _zhDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: WelcomePage(
        isLoggedIn: () => false,
        onLogin: () async {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('后台电量无限制'), findsOneWidget);
    expect(find.text('允许后台自动启动'), findsNothing);
  });

  testWidgets(
      'WelcomePage OEM auto-start requires resume after OEM launch and persists across reopens',
      (tester) async {
    var openCount = 0;
    var launchResult = false;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: _zhDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: WelcomePage(
        isLoggedIn: () => false,
        onLogin: () async {},
        hasAutoStartSettings: () async => true,
        openAutoStartSettings: () async {
          openCount++;
          return launchResult;
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('允许后台自动启动'), findsOneWidget);
    expect(find.text('已查看'), findsNothing);

    // AppDetails fallback (false) must NOT mark auto-start completed on resume.
    await tester.tap(find.text('允许后台自动启动'));
    await tester.pumpAndSettle();
    expect(openCount, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('已查看'), findsNothing);
    expect(await WelcomeOnboarding.isAutoStartOpened(), isFalse);

    // OEM launch (true) must NOT flip synchronously on tap; only on resumed.
    launchResult = true;
    await tester.tap(find.text('允许后台自动启动'));
    await tester.pumpAndSettle();
    expect(openCount, 2);
    expect(find.text('已查看'), findsNothing);
    expect(await WelcomeOnboarding.isAutoStartOpened(), isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('已查看'), findsOneWidget);
    expect(find.text('已打开系统自启动设置'), findsOneWidget);
    expect(await WelcomeOnboarding.isAutoStartOpened(), isTrue);

    // Reopening from Settings retains persisted auto-start completion.
    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('reopen'),
      locale: const Locale('zh'),
      localizationsDelegates: _zhDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: WelcomePage(
        fromSettings: true,
        isLoggedIn: () => true,
        onLogin: () async {},
        hasAutoStartSettings: () async => true,
        openAutoStartSettings: () async => true,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('已查看'), findsOneWidget);
  });

  testWidgets(
      'WelcomePage login row shows spinner while opening and disables tap when logged in',
      (tester) async {
    var loggedIn = false;
    var loginCalls = 0;
    final gate = Completer<void>();

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: _zhDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: WelcomePage(
        isLoggedIn: () => loggedIn,
        onLogin: () async {
          loginCalls++;
          await gate.future;
          loggedIn = true;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('登录微博账号'));
    await tester.pump();
    expect(loginCalls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Tapping again while login is in flight does not start a second flow.
    await tester.tap(find.text('登录微博账号'));
    await tester.pump();
    expect(loginCalls, 1);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('已登录'), findsOneWidget);

    // Tapping once signed in must NOT re-trigger onLogin.
    await tester.tap(find.text('登录微博账号'));
    await tester.pumpAndSettle();
    expect(loginCalls, 1);
  });

  testWidgets(
      'WelcomePage notification row checks app preference and opens system settings on denial',
      (tester) async {
    var osGranted = true;
    var appEnabled = false;
    var requestCalls = 0;
    var enableCalls = 0;
    var openSettingsCalls = 0;

    // Android 10-12: OS granted == true, app enabled == false -> still shows 去设置.
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: _zhDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: WelcomePage(
        isLoggedIn: () => false,
        onLogin: () async {},
        checkNotificationPermission: () async => osGranted,
        requestNotificationPermission: () async {
          requestCalls++;
          return osGranted;
        },
        checkNotificationEnabled: () async => appEnabled,
        enableNotifications: () async {
          enableCalls++;
          appEnabled = true;
        },
        openNotificationSettings: () async => openSettingsCalls++,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('允许发送通知，以便及时收到私信与特别关注提醒'), findsOneWidget);
    expect(find.text('已开启'), findsNothing);

    await tester.tap(find.text('开启消息通知'));
    await tester.pumpAndSettle();
    expect(requestCalls, 1);
    expect(enableCalls, 1);
    expect(openSettingsCalls, 0);
    expect(find.text('已开启'), findsOneWidget);

    // Android 13+ permanent denial: request returns false -> falls back to system settings,
    // and enables automatically on resumed once OS permission is granted.
    osGranted = false;
    appEnabled = false;
    requestCalls = 0;
    enableCalls = 0;
    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('denied'),
      locale: const Locale('zh'),
      localizationsDelegates: _zhDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: WelcomePage(
        isLoggedIn: () => false,
        onLogin: () async {},
        checkNotificationPermission: () async => osGranted,
        requestNotificationPermission: () async {
          requestCalls++;
          return osGranted;
        },
        checkNotificationEnabled: () async => appEnabled,
        enableNotifications: () async {
          enableCalls++;
          appEnabled = true;
        },
        openNotificationSettings: () async => openSettingsCalls++,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('开启消息通知'));
    await tester.pumpAndSettle();
    expect(requestCalls, 1);
    expect(enableCalls, 0);
    expect(openSettingsCalls, 1);
    expect(find.text('已开启'), findsNothing);

    osGranted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(enableCalls, 1);
    expect(find.text('已开启'), findsOneWidget);
  });

  testWidgets(
      'WelcomeOnboarding preserves in-progress onboarding across login and fromSettings back pop does not mutate seen state',
      (tester) async {
    // Fresh install starts onboarding and marks in-progress.
    expect(
      await WelcomeOnboarding.shouldShow(
        isLoggedIn: false,
        hasLocalCredentials: false,
      ),
      isTrue,
    );
    // Logging in mid-onboarding must NOT suppress remaining onboarding steps on next launch.
    expect(
      await WelcomeOnboarding.shouldShow(
        isLoggedIn: true,
        hasLocalCredentials: true,
      ),
      isTrue,
    );

    // Reopening from Settings (fromSettings: true) pops on system back without marking seen.
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => WelcomePage(
              fromSettings: true,
              isLoggedIn: () => true,
              onLogin: () async {},
            ),
          )),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to FlutterWeibo'), findsOneWidget);

    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    expect(await nav.maybePop(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(
      await WelcomeOnboarding.shouldShow(
        isLoggedIn: true,
        hasLocalCredentials: true,
      ),
      isTrue,
    );

    await WelcomeOnboarding.markSeen();
    expect(
      await WelcomeOnboarding.shouldShow(
        isLoggedIn: true,
        hasLocalCredentials: true,
      ),
      isFalse,
    );

    // Pre-v1.18 upgrading user with local credentials (even offline) skips first-run wizard.
    FlutterSecureStorage.setMockInitialValues({});
    expect(
      await WelcomeOnboarding.shouldShow(
        isLoggedIn: false,
        hasLocalCredentials: true,
      ),
      isFalse,
    );
    expect(
      await WelcomeOnboarding.shouldShow(
        isLoggedIn: false,
        hasLocalCredentials: false,
      ),
      isFalse,
    );
  });

  test('NotificationPlatform auto-start channel semantics', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('weibo/notification_settings');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Object? nextHasResult = true;
    Object? nextOpenResult = 'oem';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'hasAutoStartSettings') {
        if (nextHasResult is Exception) throw nextHasResult;
        return nextHasResult;
      }
      if (call.method == 'openAutoStartSettings') {
        return nextOpenResult;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    expect(await NotificationPlatform.hasAutoStartSettings(), isTrue);
    nextHasResult = false;
    expect(await NotificationPlatform.hasAutoStartSettings(), isFalse);
    nextHasResult = PlatformException(code: 'err');
    expect(await NotificationPlatform.hasAutoStartSettings(), isFalse);

    expect(await NotificationPlatform.openAutoStartSettings(), isTrue);
    nextOpenResult = true;
    expect(await NotificationPlatform.openAutoStartSettings(), isTrue);
    nextOpenResult = 'app_details';
    expect(await NotificationPlatform.openAutoStartSettings(), isFalse);
    nextOpenResult = 'none';
    expect(await NotificationPlatform.openAutoStartSettings(), isFalse);
    nextOpenResult = null;
    expect(await NotificationPlatform.openAutoStartSettings(), isFalse);

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(await NotificationPlatform.hasAutoStartSettings(), isFalse);
    expect(await NotificationPlatform.openAutoStartSettings(), isFalse);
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
            getJson: (_) async => {
              'ok': 1,
              'data': {'cards': []}
            },
            readHistory: () => store.history('1'),
          ),
          detailApi: detailApi,
        ),
      ));
      await until(() =>
          find.text('刚刚点开的新微博', findRichText: true).evaluate().isNotEmpty);

      const third = WeiboPost(id: '103', author: '作者C', text: '最新浏览第三条');
      await store.record('1', third);
      await until(
          () => find.text('最新浏览第三条', findRichText: true).evaluate().isNotEmpty);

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
            getJson: (_) async => {
              'ok': 1,
              'data': {'cards': []}
            },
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
