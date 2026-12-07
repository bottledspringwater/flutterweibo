import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/settings/background_blur_settings.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/ui/background_blur_shield.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const recentsChannel = MethodChannel('weibo/recents_privacy');
  final recentsRequests = <bool>[];
  setUp(() async {
    recentsRequests.clear();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(recentsChannel,
        (call) async {
      expect(call.method, 'setRecentsPrivacy');
      recentsRequests.add(call.arguments as bool);
      return null;
    });
    FlutterSecureStorage.setMockInitialValues({});
    await BackgroundBlurSettings.load();
  });

  tearDown(() {
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(recentsChannel, null);
  });

  for (final enabled in [false, true]) {
    testWidgets('background shield with setting $enabled', (tester) async {
      final binding = tester.binding;
      addTearDown(() =>
          binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(BackgroundBlurSettings.enabled.value, isFalse);
      await BackgroundBlurSettings.setEnabled(enabled);
      await tester.pumpWidget(MaterialApp(
        builder: (_, child) => BackgroundBlurShield(child: child!),
        home: const Scaffold(body: Text('Content')),
      ));
      final blur = find.byType(BackdropFilter);
      expect(blur, findsNothing);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
        await tester.pump();
        expect(blur, enabled ? findsOneWidget : findsNothing);
      }
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(blur, findsNothing);
      expect(find.text('Content'), findsOneWidget);
    });
  }

  testWidgets('settings search finds the persistent background blur toggle',
      (tester) async {
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ClientShell(
        feedBuilder: (_, scroll) => ListView(controller: scroll),
        onFeedSelected: (_) {},
        accountStatus: '',
        authenticated: true,
        onLogin: () {},
        onSearch: (_, __) {},
        onProfile: () {},
        onClearSession: () async {},
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('我的')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();

    final row = find.widgetWithText(AppSwitchRow, '后台多任务模糊');
    for (final keyword in [
      '后台',
      '模糊',
      '多任务',
      '隐私',
      'blur',
      'privacy',
      'switcher',
      'recents',
    ]) {
      await tester.enterText(find.byType(TextField), keyword);
      await tester.pumpAndSettle();
      expect(row, findsOneWidget);
      expect(find.text('外观与显示'), findsOneWidget);
    }
    expect(tester.widget<AppSwitchRow>(row).value, isFalse);
    await tester.tap(find.text('后台多任务模糊'));
    await tester.pumpAndSettle();
    expect(tester.widget<AppSwitchRow>(row).value, isTrue);
    await BackgroundBlurSettings.load();
    expect(BackgroundBlurSettings.enabled.value, isTrue);
    expect(recentsRequests, [false, true, true]);
  });
}
