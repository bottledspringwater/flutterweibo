import 'package:flutterweibo/settings/official_blocking_page.dart';
import 'package:flutterweibo/settings/official_profile_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/settings/official_blocking.dart';
import 'package:flutterweibo/settings/official_preferences_settings.dart';
import 'package:flutterweibo/settings/official_profile_settings.dart';
import 'package:flutterweibo/settings/official_settings_page.dart';
import 'official_preferences_test.dart' show privacyFixture, watermarkFixture;
import 'official_profile_test.dart' show profileFixture;

void main() {
  testWidgets(
      'official settings routes read their own directory without writes',
      (tester) async {
    final reads = <String>[];
    var writes = 0;
    Future<Map<String, dynamic>> getJson(Uri uri) async {
      reads.add(uri.path);
      return switch (uri.path) {
        '/api/config' => {
            'ok': 1,
            'data': {'login': true, 'uid': '1'}
          },
        '/ajax/statuses/config' => {'ok': 1, 'data': '1'},
        '/ajax/setting/getPrivacy' => privacyFixture(),
        '/ajax/setting/getWatermark' => watermarkFixture(),
        '/ajax/setting/getFilteredWords' => {'ok': 1, 'card_group': []},
        '/ajax/setting/getFilteredStatus' => {
            'ok': 1,
            'card_group': [],
            'next_cursor': 0
          },
        '/ajax/setting/getBasicInfo' => profileFixture(),
        _ => throw StateError('Unexpected read: $uri'),
      };
    }

    Future<Map<String, dynamic>> postJson(Uri uri, Map<String, dynamic> fields,
        void Function() beforeSend) async {
      beforeSend();
      writes++;
      throw StateError('Opening settings must not write');
    }

    final preferences = OfficialPreferencesSettings(
        owner: () => ('1', 1, 2),
        getJson: getJson,
        readCache: (_) async => null,
        writeCache: (_, __) async {});
    final blocking = OfficialBlockingSettings(
        owner: () => ('1', 1, 2), getJson: getJson, guardedPostJson: postJson);
    final profile = OfficialProfileSettings(
        owner: () => ('1', 1, 2), getJson: getJson, guardedPostJson: postJson);
    addTearDown(preferences.dispose);
    addTearDown(blocking.dispose);
    addTearDown(profile.dispose);
    for (final (page, paths) in <(Widget, List<String>)>[
      (
        OfficialSettingsPage(preferences: preferences),
        ['/ajax/setting/getPrivacy', '/ajax/setting/getWatermark']
      ),
      (
        OfficialBlockingPage(
            settings: blocking, kind: OfficialBlockingKind.keywords),
        ['/ajax/setting/getFilteredWords']
      ),
      (
        OfficialBlockingPage(
            settings: blocking, kind: OfficialBlockingKind.posts),
        ['/ajax/setting/getFilteredStatus']
      ),
      (OfficialProfilePage(settings: profile), ['/ajax/setting/getBasicInfo']),
    ]) {
      reads.clear();
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: page,
      ));
      await tester.pumpAndSettle();
      expect(reads, containsAll(paths));
      expect(reads, contains('/ajax/statuses/config'));
      expect(writes, 0);
      if (page is OfficialSettingsPage) {
        expect(find.text('Weibo privacy & watermarks'), findsOneWidget);
        expect(find.text('Weibo muted keywords'), findsNothing);
      }
    }
  });
}
