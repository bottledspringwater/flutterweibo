import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/identity/identity_display_settings.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('membership is shown by default and selection survives restart',
      () async {
    final settings = IdentityDisplaySettings();
    await settings.restore();
    expect(settings.showMembership, isTrue);
    await settings.setShowMembership(false);
    final restarted = IdentityDisplaySettings();
    await restarted.restore();
    expect(restarted.showMembership, isFalse);
    await restarted.setShowMembership(true);
    final again = IdentityDisplaySettings();
    await again.restore();
    expect(again.showMembership, isTrue);
    settings.dispose();
    restarted.dispose();
    again.dispose();
  });

  test('invalid or unreadable preferences retain the default', () async {
    for (final read in <Future<String?> Function()>[
      () async => 'invalid',
      () async => throw StateError('storage'),
    ]) {
      final settings = IdentityDisplaySettings(read: read);
      await settings.restore();
      expect(settings.showMembership, isTrue);
      settings.dispose();
    }
  });

  test('late restore cannot overwrite a manual selection', () async {
    final saved = Completer<String?>();
    final settings =
        IdentityDisplaySettings(read: () => saved.future, write: (_) async {});
    final restore = settings.restore();
    await settings.setShowMembership(false);
    saved.complete('true');
    await restore;
    expect(settings.showMembership, isFalse);
    settings.dispose();
  });

  test('rapid writes are serialized and a failed latest save rolls back',
      () async {
    final first = Completer<void>();
    final writes = <String>[];
    final settings = IdentityDisplaySettings(write: (value) async {
      writes.add(value);
      if (writes.length == 1) {
        await first.future;
      } else {
        throw StateError('disk');
      }
    });
    final off = settings.setShowMembership(false);
    final on = settings.setShowMembership(true);
    final failure = expectLater(on, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    expect(writes, ['false']);
    expect(settings.showMembership, isTrue);
    first.complete();
    await off;
    await failure;
    expect(writes, ['false', 'true']);
    expect(settings.showMembership, isFalse);
    settings.dispose();
  });

  test('a failed stale write cannot undo a later successful selection',
      () async {
    final first = Completer<void>();
    var count = 0;
    final settings = IdentityDisplaySettings(write: (_) async {
      if (++count == 1) await first.future;
    });
    final off = settings.setShowMembership(false);
    final failure = expectLater(off, throwsStateError);
    final on = settings.setShowMembership(true);
    first.completeError(StateError('disk'));
    await failure;
    await on;
    expect(settings.showMembership, isTrue);
    settings.dispose();
  });

  Widget localized(IdentityDisplaySettings settings, Widget child,
          {String language = 'en'}) =>
      IdentityDisplayScope(
          settings: settings,
          child: MaterialApp(
              locale: Locale(language),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates
              ],
              home: child));

  testWidgets('one preference updates all names without removing verification',
      (tester) async {
    final settings = IdentityDisplaySettings(write: (_) async {});
    final identities = [
      UserIdentity.fromJson({'mbtype': 12, 'mbrank': 3}),
      UserIdentity.fromJson({'mbtype': 12, 'mbrank': 7, 'svip': 1}),
      UserIdentity.fromJson({'mbtype': 12, 'mbrank': 9, 'svip': 2}),
      UserIdentity.fromJson({'mbtype': 12, 'mbrank': 10}),
    ];
    await tester.pumpWidget(localized(
        settings,
        Scaffold(
            body: Column(children: [
          for (final identity in identities)
            UserName(name: 'Name', identity: identity),
          UserName(
              name: 'Verified',
              identity: UserIdentity.fromJson({
                'mbtype': 12,
                'mbrank': 7,
                'svip': 1,
                'verified': true,
                'verified_type': 0
              }))
        ]))));
    await tester.pumpAndSettle();
    expect(find.byTooltip('VIP 3'), findsOneWidget);
    expect(find.byTooltip('SVIP 7'), findsNWidgets(2));
    expect(find.byTooltip('Member'), findsOneWidget);
    expect(find.byTooltip('VIP 10'), findsOneWidget);
    await settings.setShowMembership(false);
    await tester.pump();
    expect(find.byTooltip('VIP 3'), findsNothing);
    expect(find.byTooltip('SVIP 7'), findsNothing);
    expect(find.byTooltip('Member'), findsNothing);
    expect(find.byTooltip('VIP 10'), findsNothing);
    expect(find.byTooltip('Verified account'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(identities.first.membership, Membership.vip);
    await settings.setShowMembership(true);
    await tester.pump();
    expect(find.byTooltip('SVIP 7'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    settings.dispose();
  });

  Widget shell() => ClientShell(
      feedBuilder: (_, __) => const SizedBox(),
      onFeedSelected: (_) {},
      accountStatus: '',
      authenticated: false,
      onLogin: () {},
      onSearch: (_, __) {},
      onProfile: () {},
      onClearSession: () async {});

  Future<void> openSettings(WidgetTester tester, String myLabel) async {
    await tester.tapAt(tester.getCenter(_bottomTab(myLabel)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'settings switch is localized, persistent and restored before display',
      (tester) async {
    final settings = IdentityDisplaySettings();
    await settings.restore();
    await tester.pumpWidget(localized(settings, shell(), language: 'zh'));
    await tester.pumpAndSettle();
    await openSettings(tester, '我的');
    await tester.enterText(find.byType(TextField), '会员');
    await tester.pumpAndSettle();

    final toggle = find.widgetWithText(AppSwitchRow, '显示会员标识');
    await tester.scrollUntilVisible(toggle, 230,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<AppSwitchRow>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(settings.showMembership, isFalse);
    await tester.pumpWidget(const SizedBox());
    final restarted = IdentityDisplaySettings();
    await restarted.restore();
    await tester.pumpWidget(localized(restarted, shell()));
    await tester.pumpAndSettle();
    await openSettings(tester, 'Me');
    await tester.enterText(find.byType(TextField), 'membership');
    await tester.pumpAndSettle();

    final restored =
        find.widgetWithText(AppSwitchRow, 'Show membership badges');
    await tester.scrollUntilVisible(restored, 230,
        scrollable: find.byType(Scrollable).first);
    expect(tester.widget<AppSwitchRow>(restored).value, isFalse);
    await tester.pumpWidget(const SizedBox());
    settings.dispose();
    restarted.dispose();
  });

  testWidgets('settings save failure is visible and switch rolls back',
      (tester) async {
    final settings =
        IdentityDisplaySettings(write: (_) async => throw StateError('disk'));
    await tester.pumpWidget(localized(settings, shell(), language: 'zh'));
    await tester.pumpAndSettle();
    await openSettings(tester, '我的');
    await tester.enterText(find.byType(TextField), '会员');
    await tester.pumpAndSettle();

    final toggle = find.widgetWithText(AppSwitchRow, '显示会员标识');
    await tester.scrollUntilVisible(toggle, 230,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(settings.showMembership, isTrue);
    expect(tester.widget<AppSwitchRow>(toggle).value, isTrue);
    expect(find.text('保存失败，请重试。'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    settings.dispose();
  });
}

// The glass renderer paints two label layers but exposes one semantic tab.
Finder _bottomTab(String label) => find.descendant(
    of: find.byType(GlassBottomNavigation),
    matching: find.bySemanticsLabel(label));
