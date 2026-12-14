import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  testWidgets('topic composer hides ordinary visibility and shows sync option',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: ActionComposer(
        title: 'Topic',
        original: const OriginalPostDraft(),
        store: OriginalPostDraftStore(const FlutterSecureStorage(), '12'),
        sendOriginal: (_) async {},
        showVisibility: false,
        extraOptions: const Text('Sync setting'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Audience'), findsNothing);
    expect(find.text('Sync setting'), findsOneWidget);
    expect(find.byTooltip('Add photos'), findsOneWidget);
  });
}
