import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/settings/official_profile_page.dart';
import 'package:flutterweibo/settings/official_profile_settings.dart';
import 'official_profile_test.dart' show profileFixture;

Widget _app(Widget home) => MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates
    ],
    home: home);

void main() {
  testWidgets(
      'editing a biography does not write until Save and preserves other fields',
      (tester) async {
    final json = profileFixture();
    final writes = <Map<String, dynamic>>[];
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async =>
            uri.path == '/ajax/statuses/config' ? {'ok': 1, 'data': '1'} : json,
        guardedPostJson: (_, fields, beforeSend) async {
          beforeSend();
          writes.add(Map.of(fields));
          (json['data'] as Map)['description'] = fields['description'];
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await tester.pumpWidget(_app(OfficialProfilePage(settings: settings)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-edit-description')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'After');
    expect(writes, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.byKey(const ValueKey('profile-edit-description')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'After');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(writes, [
      {'description': 'After', 'desc_empty': false}
    ]);
    expect(find.text('After'), findsOneWidget);
  });

  testWidgets(
      'an account switch hides an open draft and cannot save it to the next account',
      (tester) async {
    (String, int, int)? owner = ('1', 1, 2);
    var writes = 0;
    final settings = OfficialProfileSettings(
        owner: () => owner,
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': owner!.$1}
            : profileFixture(),
        guardedPostJson: (_, __, beforeSend) async {
          beforeSend();
          writes++;
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await tester.pumpWidget(_app(OfficialProfilePage(settings: settings)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-edit-description')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Private draft');
    owner = ('2', 3, 4);
    settings.accountChanged();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Save'), findsNothing);
    expect(writes, 0);
  });
  testWidgets('a rejected biography retains its draft for an explicit retry',
      (tester) async {
    final json = profileFixture();
    var writes = 0;
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async =>
            uri.path == '/ajax/statuses/config' ? {'ok': 1, 'data': '1'} : json,
        guardedPostJson: (_, fields, beforeSend) async {
          beforeSend();
          writes++;
          if (writes == 1) return {'ok': 0, 'msg': 'Please try again'};
          (json['data'] as Map)['description'] = fields['description'];
          return {'ok': 1};
        });
    addTearDown(settings.dispose);
    await tester.pumpWidget(_app(OfficialProfilePage(settings: settings)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-edit-description')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Keep this draft');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(writes, 1);
    ScaffoldMessenger.of(tester
            .element(find.byKey(const ValueKey('profile-edit-description'))))
        .clearSnackBars();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-edit-description')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Keep this draft');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(writes, 2);
    expect(find.text('Keep this draft'), findsOneWidget);
  });

  testWidgets(
      'an unconfirmed save keeps the draft but requires refresh before retry',
      (tester) async {
    var writes = 0;
    final settings = OfficialProfileSettings(
        owner: () => ('1', 1, 2),
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : profileFixture(),
        guardedPostJson: (_, __, beforeSend) async {
          beforeSend();
          writes++;
          throw StateError('offline after send');
        });
    addTearDown(settings.dispose);
    await tester.pumpWidget(_app(OfficialProfilePage(settings: settings)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-edit-description')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Unconfirmed draft');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(writes, 1);
    ScaffoldMessenger.of(tester
            .element(find.byKey(const ValueKey('profile-edit-description'))))
        .clearSnackBars();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-edit-description')),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-edit-description')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Unconfirmed draft');
    expect(writes, 1);
  });
}
