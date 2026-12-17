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

  const mobile =
      TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android});
  for (final scale in [0.85, 1.0]) {
    testWidgets(
        'composer centers one line and grows upward at text scale $scale',
        (tester) async {
      final input = TextEditingController(text: 'One line');
      final emoji = EmojiCatalogStore();
      addTearDown(input.dispose);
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
            onRecordVoice: (_) async {},
            onSend: () async {},
          ),
        ),
        scale: scale,
      ));

      final shell = find.byKey(const Key('chat-input-shell'));
      final attachment = find.byKey(const Key('chat-attachment-menu'));
      final send = find.byKey(const Key('chat-send'));
      final emojiButton = find.widgetWithIcon(
          IconButton, Icons.sentiment_satisfied_alt_outlined);
      final before = tester.getRect(shell);
      expect(find.widgetWithIcon(IconButton, Icons.mic_none_rounded),
          findsNothing);
      expect(before.height, closeTo(44, 0.5));
      expect(tester.getRect(attachment).left, 12);
      expect(tester.getRect(send).left - before.right, 6);
      for (final action in [attachment, send]) {
        final rect = tester.getRect(action);
        expect(rect.height, closeTo(44, 0.5));
        expect(rect.center.dy, closeTo(before.center.dy, 0.5));
        expect(rect.bottom, closeTo(before.bottom, 0.5));
      }
      final editable =
          find.descendant(of: shell, matching: find.byType(EditableText));
      expect(tester.getCenter(editable).dy, closeTo(before.center.dy, 1));
      expect(tester.widget<IconButton>(emojiButton).tooltip, 'Weibo emoji');
      expect(tester.getSize(emojiButton).height, closeTo(42, 0.5));
      final emojiBottom = tester.getRect(emojiButton).bottom;

      var previousTop = before.top;
      for (final draft in ['one\ntwo\nthree', 'one\ntwo\nthree\nfour']) {
        await tester.enterText(find.byType(TextField), draft);
        await tester.pump();
        final after = tester.getRect(shell);
        expect(after.top, lessThan(previousTop));
        previousTop = after.top;
        expect(after.bottom, closeTo(before.bottom, 1));
        for (final action in [attachment, send]) {
          expect(tester.getRect(action).bottom, closeTo(after.bottom, 1));
        }
        expect(tester.getRect(emojiButton).bottom, closeTo(emojiBottom, 1));
        expect(tester.takeException(), isNull);
      }
    }, variant: mobile);
  }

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
        onRecordVoice: (_) async {},
        onSend: () async {
          sends++;
        })));
    expect(find.byIcon(Icons.image_outlined), findsNothing);
    expect(find.byIcon(Icons.attach_file), findsNothing);
    expect(find.byIcon(Icons.mic_none_rounded), findsNothing);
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
    await tester.tap(find.byTooltip('Add attachment'));
    await tester.pumpAndSettle();
    expect(find.text('Photo'), findsOneWidget);
    expect(find.text('File'), findsOneWidget);
    expect(find.text('Record voice'), findsOneWidget);
    await tester.tap(find.text('Record voice'));
    await tester.pumpAndSettle();
    expect(find.text('Record voice'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets('plus menu shows voice option when only onRecordVoice is set',
      (tester) async {
    final input = TextEditingController();
    addTearDown(input.dispose);
    await tester.pumpWidget(app(ChatComposer(
      controller: input,
      enabled: true,
      canSend: false,
      onChanged: (_) {},
      onRecordVoice: (_) async {},
    )));
    expect(find.byKey(const Key('chat-attachment-menu')), findsOneWidget);
    expect(find.byIcon(Icons.mic_none_rounded), findsNothing);
    await tester.tap(find.byTooltip('Add attachment'));
    await tester.pumpAndSettle();
    expect(find.text('Record voice'), findsOneWidget);
    expect(find.text('Photo'), findsNothing);
    expect(find.text('File'), findsNothing);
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
