import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_media_page.dart';
import 'package:flutterweibo/reading/reading_text_settings.dart';

void main() {
  testWidgets('reading preview changes independently of system-scaled controls',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final settings = ReadingTextSettings();
    addTearDown(settings.dispose);
    await settings.initialize();

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(2),
        ),
        child: ReadingTextScope(settings: settings, child: child!),
      ),
      home: ReadingMediaPage(settings: settings),
    ));
    final sample = find.textContaining('A quiet morning');
    double scalingAt(Finder finder) {
      final widget = tester.widget<RichText>(
        find.descendant(of: finder, matching: find.byType(RichText)).first,
      );
      return widget.textScaler.scale(10);
    }

    expect(scalingAt(sample), 20);
    await tester.tap(find.text('Reading text size'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.ensureVisible(find.text('Extra large'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Extra large'));
    await tester.pumpAndSettle();
    expect(scalingAt(sample), 14.5);
    expect(scalingAt(find.text('Extra large')), 20);
    expect(tester.takeException(), isNull);

    final reopened = ReadingTextSettings();
    addTearDown(reopened.dispose);
    await reopened.initialize();
    expect(reopened.value, ReadingTextSize.extraLarge);
  });
}
