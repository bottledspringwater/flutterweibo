import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'dart:async';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/navigation/app_theme.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('theme survives a fresh settings instance with persisted preferences',
      () async {
    final settings = AppTheme();
    await settings.restore();
    expect(settings.mode, ThemeMode.system);
    for (final mode in [ThemeMode.dark, ThemeMode.light, ThemeMode.system]) {
      await settings.select(mode);
      final restarted = AppTheme();
      await restarted.restore();
      expect(restarted.mode, mode);
      restarted.dispose();
    }
    settings.dispose();
  });

  test('late restore cannot overwrite a user selection', () async {
    final read = Completer<String?>();
    final settings = AppTheme(read: () => read.future, write: (_) async {});
    final restore = settings.restore();
    await settings.select(ThemeMode.dark);
    read.complete('light');
    await restore;
    expect(settings.mode, ThemeMode.dark);
    settings.dispose();
  });

  test('invalid saved theme falls back to system', () async {
    final settings = AppTheme(read: () async => 'unknown', write: (_) async {});
    await settings.restore();
    expect(settings.mode, ThemeMode.system);
    settings.dispose();
  });

  test('failed rapid saves roll back to the last persisted mode', () async {
    final first = Completer<void>();
    final settings = AppTheme(
        read: () async => 'light',
        write: (value) {
          if (value == 'dark') return first.future;
          return Future.error(StateError('storage unavailable'));
        });
    await settings.restore();
    final dark = settings.select(ThemeMode.dark);
    final darkFailure = expectLater(dark, throwsStateError);
    final system = settings.select(ThemeMode.system);
    final systemFailure = expectLater(system, throwsStateError);
    expect(settings.mode, ThemeMode.system);
    first.completeError(StateError('storage unavailable'));
    await Future.wait([darkFailure, systemFailure]);
    expect(settings.mode, ThemeMode.light);
    settings.dispose();
  });

  test('pure black survives restart and defaults to off', () async {
    final settings = AppTheme();
    await settings.restore();
    expect(settings.pureBlack, isFalse);
    for (final enabled in [true, false]) {
      await settings.setPureBlack(enabled);
      final restarted = AppTheme();
      await restarted.restore();
      expect(restarted.pureBlack, enabled);
      expect(restarted.mode, ThemeMode.system);
      restarted.dispose();
    }
    settings.dispose();
  });

  test('late restore cannot overwrite either appearance choice', () async {
    final modeRead = Completer<String?>();
    final blackRead = Completer<String?>();
    final settings = AppTheme(
      read: () => modeRead.future,
      write: (_) async {},
      readPureBlack: () => blackRead.future,
      writePureBlack: (_) async {},
    );
    final restore = settings.restore();
    await settings.select(ThemeMode.dark);
    await settings.setPureBlack(true);
    modeRead.complete('light');
    blackRead.complete('false');
    await restore;
    expect(settings.mode, ThemeMode.dark);
    expect(settings.pureBlack, isTrue);
    settings.dispose();
  });

  test('failed save restores the last persisted enabled preference', () async {
    final settings = AppTheme(
      readPureBlack: () async => 'true',
      writePureBlack: (_) async => throw StateError('disk'),
    );
    await settings.restore();
    await expectLater(settings.setPureBlack(false), throwsStateError);
    expect(settings.mode, ThemeMode.system);
    expect(settings.pureBlack, isTrue);
    settings.dispose();
  });

  Widget app(AppTheme settings) => ListenableBuilder(
        listenable: settings,
        builder: (_, __) => MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          theme: buildAppTheme(Brightness.light),
          darkTheme:
              buildAppTheme(Brightness.dark, pureBlack: settings.pureBlack),
          themeMode: settings.mode,
          home: ClientShell(
            themeMode: settings.mode,
            onThemeChanged: settings.select,
            pureBlackDark: settings.pureBlack,
            onPureBlackChanged: settings.setPureBlack,
            feedBuilder: (_, __) => Builder(
                builder: (context) => Text(Theme.of(context).brightness.name,
                    key: const Key('effective-theme'))),
            onFeedSelected: (_) {},
            accountStatus: '',
            authenticated: false,
            onLogin: () {},
            onSearch: (_, __) {},
            onProfile: () {},
            onClearSession: () async {},
          ),
        ),
      );

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tapAt(tester.getCenter(_bottomTab('我的')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'settings choice persists and system mode tracks platform brightness',
      (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final settings = AppTheme();
    await settings.restore();
    await tester.pumpWidget(app(settings));
    await tester.pumpAndSettle();
    await openSettings(tester);
    expect(find.text('主题仅在本次使用期间生效'), findsNothing);
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(settings.mode, ThemeMode.dark);
    expect(Theme.of(tester.element(find.text('外观模式'))).brightness,
        Brightness.dark);
    await tester.pumpWidget(const SizedBox());
    final restarted = AppTheme();
    await restarted.restore();
    await tester.pumpWidget(app(restarted));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('effective-theme')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('effective-theme'))).data,
        'dark');
    await openSettings(tester);
    await tester.tap(find.descendant(
        of: find.byType(AppSegmentedControl<ThemeMode>),
        matching: find.text('跟随系统')));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.text('外观模式'))).brightness,
        Brightness.light);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.text('外观模式'))).brightness,
        Brightness.dark);
    settings.dispose();
    restarted.dispose();
  });

  for (final mode in ThemeMode.values) {
    testWidgets('pure black switch from ${mode.name}', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final settings = AppTheme();
      await settings.select(mode);
      await tester.pumpWidget(app(settings));
      await tester.pumpAndSettle();
      await openSettings(tester);

      final label = find.text('AMOLED 纯黑暗色');
      Color background() =>
          Theme.of(tester.element(label)).scaffoldBackgroundColor;
      if (mode == ThemeMode.dark) {
        expect(background(), const Color(0xff141414));
      }
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(settings.pureBlack, isTrue);
      final expectedMode =
          mode == ThemeMode.system ? ThemeMode.system : ThemeMode.dark;
      expect(settings.mode, expectedMode);
      expect(
        tester
            .widget<AppSegmentedControl<ThemeMode>>(
              find.byType(AppSegmentedControl<ThemeMode>),
            )
            .value,
        expectedMode,
      );

      if (mode == ThemeMode.system) {
        expect(background(), const Color(0xfffafafa));
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        await tester.pumpAndSettle();
      }
      expect(background(), const Color(0xff000000));
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(background(), const Color(0xff141414));
      await tester.pumpWidget(const SizedBox());
      settings.dispose();
    });
  }

  testWidgets('failed pure black toggle restores both controls and shows toast',
      (tester) async {
    var savedMode = 'light';
    final settings = AppTheme(
      read: () async => savedMode,
      write: (value) async => savedMode = value,
      writePureBlack: (_) async => throw StateError('disk'),
    );
    await settings.restore();
    await tester.pumpWidget(app(settings));
    await tester.pumpAndSettle();
    await openSettings(tester);

    final label = find.text('AMOLED 纯黑暗色');
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(find.text('主题设置未能保存，请重试'), findsOneWidget);
    expect(settings.mode, ThemeMode.light);
    expect(settings.pureBlack, isFalse);
    expect(savedMode, 'light');
    expect(
      tester
          .widget<AppSwitchRow>(
            find.ancestor(of: label, matching: find.byType(AppSwitchRow)),
          )
          .value,
      isFalse,
    );
    expect(
      tester
          .widget<AppSegmentedControl<ThemeMode>>(
            find.byType(AppSegmentedControl<ThemeMode>),
          )
          .value,
      ThemeMode.light,
    );
    await tester.pumpWidget(const SizedBox());
    settings.dispose();
  });

  testWidgets('theme save failure is visible and selection rolls back',
      (tester) async {
    final settings = AppTheme(
        read: () async => 'light',
        write: (_) async => throw StateError('disk'));
    await settings.restore();
    await tester.pumpWidget(app(settings));
    await tester.pumpAndSettle();
    await openSettings(tester);
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(settings.mode, ThemeMode.light);
    expect(find.text('主题设置未能保存，请重试'), findsOneWidget);
    expect(
        tester
            .widget<AppSegmentedControl<ThemeMode>>(
                find.byType(AppSegmentedControl<ThemeMode>))
            .value,
        ThemeMode.light);
    settings.dispose();
  });
}

// The glass renderer paints two label layers but exposes one semantic tab.
Finder _bottomTab(String label) => find.descendant(
    of: find.byType(GlassBottomNavigation),
    matching: find.bySemanticsLabel(label));
