import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';

void main() {
  var retries = 0;
  var logins = 0;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    retries = logins = 0;
  });

  Widget app({bool restoring = false, bool unavailable = false}) => MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: ClientShell(
          feedBuilder: (_, __) => const SizedBox.expand(),
          onFeedSelected: (_) {},
          accountStatus: restoring
              ? '恢复中'
              : unavailable
                  ? '暂时不可用'
                  : '访客',
          authenticated: false,
          accountRestoring: restoring,
          accountUnavailable: unavailable,
          onRetryVerify: () => retries++,
          onLogin: () => logins++,
          onSearch: (_, __) {},
          onProfile: () {},
          onClearSession: () async {},
          notificationFeedBuilder: (_, __, ___, ____) =>
              const SizedBox.expand(),
        ),
      );

  Future<void> openMe(WidgetTester tester, Widget widget) async {
    await tester.pumpWidget(widget);
    await tester.pumpAndSettle();
    expect(retries, 0);
    await tester.tap(find.descendant(
        of: find.byType(GlassBottomNavigation),
        matching: find.bySemanticsLabel('我的')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('restoring replaces login with progress', (tester) async {
    await openMe(tester, app(restoring: true));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('登录微博'), findsNothing);
  });

  testWidgets('retry and web login have separate actions', (tester) async {
    await openMe(tester, app(unavailable: true));
    final retry = find.widgetWithText(FilledButton, '重试验证');
    final web = find.widgetWithText(TextButton, '通过网页登录');
    final before = retries;
    await tester.tap(retry);
    expect(retries, before + 1);
    expect(logins, 0);
    await tester.tap(web);
    expect(logins, 1);
  });

  testWidgets('automatic retry runs once even after failed restoration',
      (tester) async {
    await openMe(tester, app(unavailable: true));
    expect(retries, 1);
    await tester.pumpWidget(app(restoring: true));
    await tester.pumpWidget(app(unavailable: true));
    await tester.pumpWidget(app(unavailable: true));
    await tester.pumpAndSettle();
    expect(retries, 1);
  });

  testWidgets('guest login opens web login', (tester) async {
    await openMe(tester, app());
    await tester.tap(find.widgetWithText(FilledButton, '登录微博'));
    expect(logins, 1);
  });
}
