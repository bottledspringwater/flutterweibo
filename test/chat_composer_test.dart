import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/messages/chat_composer.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  Widget app(Widget child, {double scale = 1}) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Scaffold(
          body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Align(alignment: Alignment.bottomCenter, child: child))));

  testWidgets('attachments stay behind plus and only the selected action runs',
      (tester) async {
    final input = TextEditingController();
    addTearDown(input.dispose);
    var photos = 0, files = 0, sends = 0;
    await tester.pumpWidget(app(ChatComposer(
        controller: input,
        enabled: true,
        canSend: false,
        onChanged: (_) {},
        onPickPhoto: () async {
          photos++;
        },
        onPickFile: () async {
          files++;
        },
        onSend: () async {
          sends++;
        })));
    expect(find.byIcon(Icons.image_outlined), findsNothing);
    expect(find.byIcon(Icons.attach_file), findsNothing);
    await tester.tap(find.byTooltip('Add attachment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photo'));
    await tester.pumpAndSettle();
    expect(photos, 1);
    expect(files, 0);
    expect(sends, 0);
    await tester.tap(find.byTooltip('Add attachment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('File'));
    await tester.pumpAndSettle();
    expect(photos, 1);
    expect(files, 1);
    expect(sends, 0);
  });

  testWidgets(
      'busy input, attachment and send controls cannot trigger operations',
      (tester) async {
    final input = TextEditingController(text: 'Keep my draft');
    addTearDown(input.dispose);
    await tester.pumpWidget(app(ChatComposer(
        controller: input,
        enabled: false,
        canSend: true,
        sending: true,
        onChanged: (_) {},
        onPickPhoto: () async => fail('disabled photo'),
        onPickFile: () async => fail('disabled file'),
        onSend: () async => fail('disabled send'))));
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(
        tester
            .widget<IconButton>(find.byKey(const Key('chat-attachment-menu')))
            .onPressed,
        isNull);
    expect(
        tester.widget<IconButton>(find.byKey(const Key('chat-send'))).onPressed,
        isNull);
    expect(input.text, 'Keep my draft');
  });

  testWidgets(
      'narrow large-text composer preserves editing width and grows upwards',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final input = TextEditingController();
    addTearDown(input.dispose);
    final emoji = EmojiCatalogStore();
    addTearDown(emoji.dispose);
    await tester.pumpWidget(app(
        EmojiScope(
            store: emoji,
            child: ChatComposer(
                controller: input,
                enabled: true,
                canSend: true,
                onChanged: (_) {},
                onPickPhoto: () async {},
                onPickFile: () async {},
                onSend: () async {})),
        scale: 2));
    final field = find.byType(TextField),
        shell = find.byKey(const Key('chat-input-shell'));
    final before = tester.getRect(shell);
    expect(tester.getSize(field).width, greaterThanOrEqualTo(140));
    expect(tester.getRect(find.byTooltip('Weibo emoji')).right,
        lessThanOrEqualTo(before.right));
    await tester.enterText(field, 'line one\nline two\nline three\nline four');
    await tester.pump();
    final after = tester.getRect(shell);
    expect(after.height, greaterThan(before.height));
    expect(after.bottom, closeTo(before.bottom, 1));
    expect(tester.takeException(), isNull);
  });
}
