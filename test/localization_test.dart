import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/l10n/app_language.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  test('original image label and user text arguments', () {
    expect(translateUi(Copy.viewOriginal, const Locale('zh')), '查看原图');
    expect(translateUi(Copy.viewOriginal, const Locale('en')), 'View original');
    final english = lookupAppLocalizations(const Locale('en'));
    expect(english.viewRepliesCount(1), 'View 1 reply');
    expect(english.viewRepliesCount(2), 'View 2 replies');
    expect(
        translateUi(
            const FeedException(Copy.unableToRestoreLogin).displayMessage,
            const Locale('en')),
        "Couldn't restore your login.");

    expect(
        translateUi(Copy.replyTo, const Locale('en'), ['设置']), 'Reply to 设置');
  });
  test('saved preference restores and manual choice wins a late restore',
      () async {
    String? stored = 'en';
    final language =
        AppLanguage(read: () async => stored, write: (v) async => stored = v);
    await language.restore();
    expect(language.locale, const Locale('en'));
    await language.select('zh');
    expect(stored, 'zh');
    final reloaded = AppLanguage(read: () async => stored, write: (_) async {});
    await reloaded.restore();
    expect(reloaded.locale, const Locale('zh'));
    await reloaded.select('system');
    expect(reloaded.locale, isNull);
    final read = Completer<String?>();
    final racing = AppLanguage(read: () => read.future, write: (_) async {});
    final restore = racing.restore();
    await racing.select('zh');
    read.complete('en');
    await restore;
    expect(racing.selection, 'zh');
  });
  test('failed save restores previous language', () async {
    final language = AppLanguage(
        read: () async => null, write: (_) async => throw StateError('disk'));
    await expectLater(language.select('en'), throwsStateError);
    expect(language.selection, 'system');
  });
  testWidgets('const labels update in place when locale changes',
      (tester) async {
    Widget app(Locale locale) => MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: const Scaffold(
            body: Column(children: [
          UiText(Copy.settings),
          Text('设置', key: ValueKey('user-content'))
        ])));
    await tester.pumpWidget(app(const Locale('zh')));
    expect(find.text('设置'), findsNWidgets(2));
    await tester.pumpWidget(app(const Locale('en')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
  });
  testWidgets('settings switches language on an open route at phone width',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await AppLanguage.instance.select('zh');
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final shellKey = GlobalKey();
    await tester.pumpWidget(ListenableBuilder(
        listenable: AppLanguage.instance,
        builder: (context, _) => MaterialApp(
              locale: AppLanguage.instance.locale,
              supportedLocales: const [Locale('zh'), Locale('en')],
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates
              ],
              home: ClientShell(
                  key: shellKey,
                  feedBuilder: (id, scroll) => ListView(
                      controller: scroll, children: const [Text('设置')]),
                  onFeedSelected: (_) {},
                  accountStatus: '已登录',
                  authenticated: true,
                  accountName: '设置',
                  onLogin: () {},
                  onSearch: (_, __) {},
                  onProfile: () {},
                  onClearSession: () async {}),
            )));
    await tester.pumpAndSettle();
    final state = shellKey.currentState;
    await tester.tapAt(tester.getCenter(_bottomTab('我的')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    final language = find.text('界面语言');
    await tester.scrollUntilVisible(language, 120,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(language), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(language);
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(find.text('App language'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(shellKey.currentState, same(state));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsWidgets); // Username is not translated.
    expect(_bottomTab('Me'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await AppLanguage.instance.select('system');
  });
  testWidgets(
      'system language changes live and a manual selection overrides it',
      (tester) async {
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    Widget app({Locale? locale}) => MaterialApp(
          locale: locale,
          supportedLocales: const [Locale('zh'), Locale('en')],
          localeResolutionCallback: (system, _) => resolveAppLocale(system),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          home: const Scaffold(body: UiText(Copy.settings)),
        );
    tester.binding.platformDispatcher.localesTestValue = [
      const Locale('zh', 'TW')
    ];
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    tester.binding.platformDispatcher.localesTestValue = [
      const Locale('en', 'US')
    ];
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    await tester.pumpWidget(app(locale: const Locale('zh')));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    tester.binding.platformDispatcher.localesTestValue = [const Locale('fr')];
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('English counts use compact western units', (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('en')],
        home: Builder(builder: (context) => Text(uiCount(context, '16.1万')))));
    expect(find.text('161K'), findsOneWidget);
  });

  test('parameterized messages preserve embedded user names', () {
    expect(translateUi(CopyMessage(Copy.replyTo, ['设置']), const Locale('en')),
        'Reply to 设置');
    expect(
        translateUi(CopyMessage(Copy.todayAt, ['08:30']), const Locale('en')),
        'Today 08:30');
    expect(translateUi(formatWeiboTime('12分钟前'), const Locale('en')),
        '12 min ago');
    expect(translateUi('未提供的新错误', const Locale('en')), '未提供的新错误');
  });
  test('notification fallback text keeps its origin through cache and merges',
      () {
    const system =
        MessageEntry(id: '1', author: '设置', text: '赞了你的微博', systemText: true);
    final restored = MessageEntry.fromCache(system.toCache());
    expect(restored.systemText, isTrue);
    expect(restored.retainingDeletedContent(system).systemText, isTrue);
    const user = MessageEntry(id: '2', author: '设置', text: '赞了你的微博');
    expect(MessageEntry.fromCache(user.toCache()).systemText, isFalse);
    final oldCache = system.toCache()..remove('systemText');
    expect(MessageEntry.fromCache(oldCache).systemText, isFalse);
  });

  testWidgets(
      'English settings localize bottom tab tap row, support search, and drop stale 1.6 fallback',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ClientShell(
        feedBuilder: (id, scroll) => ListView(controller: scroll),
        onFeedSelected: (_) {},
        accountStatus: 'Signed in',
        authenticated: true,
        accountName: 'Alice',
        onLogin: () {},
        onSearch: (_, __) {},
        onProfile: () {},
        onClearSession: () async {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tapAt(tester.getCenter(_bottomTab('Me')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    final searchField = find.byType(TextField);
    expect(searchField, findsOneWidget);

    // Search for the localized bottom tab tap setting in English.
    await tester.enterText(searchField, 'active bottom');
    await tester.pumpAndSettle();
    expect(find.text('Tapping active bottom tab'), findsOneWidget);
    expect(
        find.text('Single tap to top, double tap to refresh'), findsOneWidget);
    expect(find.text('轻点当前底栏图标'), findsNothing);
    expect(find.text('单击回顶，双击刷新'), findsNothing);
    expect(find.text('仅双击回顶'), findsNothing);

    // Open chooser sheet and switch to double-tap only.
    await tester.tap(find.text('Tapping active bottom tab'));
    await tester.pumpAndSettle();
    expect(find.text('Double tap to top only'), findsOneWidget);
    await tester.tap(find.text('Double tap to top only'));
    await tester.pumpAndSettle();
    expect(find.text('Double tap to top only'), findsOneWidget);

    // Search for Detail action bar position using its localized English label.
    await tester.enterText(searchField, 'Post detail action');
    await tester.pumpAndSettle();
    expect(find.text('Post detail action bar'), findsOneWidget);

    // Search for About & open-source licenses and verify no stale hardcoded 'v1.6' fallback.
    await tester.enterText(searchField, 'About');
    await tester.pumpAndSettle();
    expect(find.text('About & open-source licenses'), findsOneWidget);
    expect(find.text('v1.6'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('English ARB copy uses ASCII half-width punctuation only', () {
    final arb = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync())
        as Map<String, dynamic>;
    final disallowed = RegExp(
        r'[\u2018\u2019\u201C\u201D\u2026\u2013\u2014\u2212\uFF00-\uFFEF\u3000-\u303F]');
    final violations = <String>[];
    for (final entry in arb.entries) {
      if (entry.key.startsWith('@') || entry.value is! String) continue;
      if (disallowed.hasMatch(entry.value as String)) {
        violations.add('${entry.key}: ${entry.value}');
      }
    }
    expect(violations, isEmpty,
        reason:
            'East-Asian-ambiguous or full-width punctuation found in app_en.arb');
  });
  test('UI copy and ARB files contain no Unicode emoji characters', () {
    bool isForbiddenUiEmoji(int cp) =>
        (cp >= 0x1F000 && cp <= 0x1FAFF) ||
        (cp >= 0x2300 && cp <= 0x27BF) ||
        (cp >= 0x2900 && cp <= 0x2BFF) ||
        cp == 0xFE0F ||
        cp == 0x20E3 ||
        cp == 0x200D ||
        cp == 0x203C ||
        cp == 0x2049 ||
        cp == 0x2122 ||
        cp == 0x2139 ||
        cp == 0x3030 ||
        cp == 0x303D ||
        cp == 0x3297 ||
        cp == 0x3299;

    final violations = <String>[];
    for (final path in ['lib/l10n/app_zh.arb', 'lib/l10n/app_en.arb']) {
      final arb =
          jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
      for (final entry in arb.entries) {
        if (entry.key.startsWith('@') || entry.value is! String) continue;
        final text = entry.value as String;
        for (final rune in text.runes) {
          if (isForbiddenUiEmoji(rune)) {
            violations.add(
                '$path:${entry.key}: U+${rune.toRadixString(16).toUpperCase()}');
          }
        }
      }
    }

    final escapePattern = RegExp(r'\\u(?:\{([0-9a-fA-F]+)\}|([0-9a-fA-F]{4}))');
    final libFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in libFiles) {
      final rel = file.path.replaceAll('\\', '/');
      if (rel.startsWith('lib/emoji/') ||
          rel.startsWith('lib/l10n/app_localizations')) {
        continue;
      }
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final trimmed = lines[i].trimLeft();
        if (trimmed.startsWith('//') ||
            trimmed.startsWith('/*') ||
            trimmed.startsWith('*')) {
          continue;
        }
        for (final rune in lines[i].runes) {
          if (isForbiddenUiEmoji(rune)) {
            violations.add(
                '$rel:${i + 1}: U+${rune.toRadixString(16).toUpperCase()}');
          }
        }
        for (final match in escapePattern.allMatches(lines[i])) {
          final hex = match.group(1) ?? match.group(2)!;
          final cp = int.parse(hex, radix: 16);
          if (cp != 0x200D && isForbiddenUiEmoji(cp)) {
            violations.add('$rel:${i + 1}: \\u$hex');
          }
        }
      }
    }

    expect(violations, isEmpty,
        reason: 'UI copy should use Material/Cupertino icons instead of emoji');
  });
}

// The glass renderer paints two label layers but exposes one semantic tab.
Finder _bottomTab(String label) => find.descendant(
    of: find.byType(GlassBottomNavigation),
    matching: find.bySemanticsLabel(label));
