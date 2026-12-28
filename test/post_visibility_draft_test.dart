import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('followers audience survives saving and reopening a draft', () async {
    FlutterSecureStorage.setMockInitialValues({});
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            channel, (_) async => Directory.systemTemp.path);
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    const storage = FlutterSecureStorage();
    await OriginalPostDraftStore(storage, '7').save(const OriginalPostDraft(
        text: '尚未发布', visibility: PostVisibility.followers));
    final restored = await OriginalPostDraftStore(storage, '7').load();
    expect(restored.text, '尚未发布');
    expect(restored.visibility, PostVisibility.followers);
  });
  testWidgets(
      'selecting followers and a rejected publish retain audience and input',
      (tester) async {
    final sent = <OriginalPostDraft>[];
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: ActionComposer(
        title: 'Write a post',
        store: OriginalPostDraftStore(const FlutterSecureStorage(), '7'),
        original: const OriginalPostDraft(text: 'Draft text'),
        sendOriginal: (draft) async {
          sent.add(draft);
          throw const FeedException('Not allowed');
        },
      ),
    ));
    Finder sheetOption(String label) => find.descendant(
        of: find.byType(BottomSheet), matching: find.text(label));
    await tester.tap(find.byTooltip('Audience'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    for (final option in ['Public', 'Followers', 'Friends circle', 'Only me']) {
      expect(sheetOption(option), findsOneWidget);
    }
    await tester.tap(sheetOption('Followers'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Audience'));
    await tester.pumpAndSettle();
    await tester.tap(sheetOption('Public'));
    await tester.pumpAndSettle();
    expect(find.text('Anyone can see this post after you publish it.'),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(sent.single.visibility, PostVisibility.followers);
    expect(sent.single.text, 'Draft text');
    expect(find.widgetWithText(TextField, 'Draft text'), findsOneWidget);
    expect(find.text('Followers'), findsOneWidget);
    expect(find.text('Not allowed'), findsOneWidget);
  });
}
