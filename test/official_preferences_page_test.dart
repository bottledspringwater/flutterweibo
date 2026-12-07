import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/settings/official_preferences_page.dart';
import 'package:flutterweibo/settings/official_preferences_settings.dart';
import 'official_preferences_test.dart' show privacyFixture, watermarkFixture;

void main() {
  testWidgets(
      'settings read on open and manual refresh without polling or write controls',
      (tester) async {
    var reads = 0;
    final settings = OfficialPreferencesSettings(
        owner: () => ('1', 1, 2),
        readCache: (_) async => null,
        writeCache: (_, __) async {},
        getJson: (uri) async {
          reads++;
          return switch (uri.path) {
            '/ajax/statuses/config' => {'ok': 1, 'data': '1'},
            '/ajax/setting/getPrivacy' => privacyFixture(),
            '/ajax/setting/getWatermark' => watermarkFixture(),
            _ => throw StateError('Unexpected route'),
          };
        });
    addTearDown(settings.dispose);
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: OfficialPreferencesPage(settings: settings)));
    await tester.pumpAndSettle();
    expect(reads, 3);
    expect(find.text('Privacy'), findsOneWidget);
    expect(find.text('Watermarks'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.byType(DropdownButton<Object>), findsNothing);
    expect(find.textContaining('所有人'), findsWidgets);
    await tester.pump(const Duration(days: 1));
    expect(reads, 3);
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(reads, 6);
  });
}
