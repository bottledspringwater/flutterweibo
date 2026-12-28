import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/composer_preferences.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';

void main() {
  setUp(() => ComposerPreferences.resetForTest());

  for (final repost in [false, true]) {
    testWidgets('interaction quote placement repost=$repost and icon toolbar',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          home: ActionComposer(
              title: 'Compose',
              interaction: true,
              quote: const ComposerQuote(
                  author: 'Alice',
                  text: 'Quoted body',
                  avatar: 'https://example.org/avatar.jpg',
                  image: 'https://example.org/photo.jpg'),
              quoteBelow: repost,
              allowEmpty: repost,
              send: (text) async {})));
      await tester.pump();
      final field = find.byType(TextField);
      final quote = find.byKey(const ValueKey('composer-quote'));
      expect(
          tester.getTopLeft(quote).dy,
          repost
              ? greaterThan(tester.getBottomLeft(field).dy)
              : lessThan(tester.getTopLeft(field).dy));
      expect(
          find.byKey(const ValueKey('composer-quote-photo')), findsOneWidget);
      expect(find.byKey(const ValueKey('composer-quote-avatar')), findsNothing);
      expect(find.text('Add photos'), findsNothing);
      expect(find.byIcon(Icons.alternate_email), findsOneWidget);
      await tester.enterText(field, 'hello');
      await tester.pump();
      if (repost) {
        final toolbar = find.byKey(const ValueKey('composer-toolbar'));
        expect(tester.getBottomLeft(quote).dy,
            closeTo(tester.getTopLeft(toolbar).dy, 2));
        tester.view.viewInsets = const FakeViewPadding(bottom: 280);
        addTearDown(tester.view.resetViewInsets);
        await tester.pump();
        expect(tester.getBottomLeft(quote).dy,
            closeTo(tester.getTopLeft(toolbar).dy, 2));
      }
      expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('composer-send')))
              .onPressed,
          isNotNull);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('toolbar stays above keyboard on a small screen', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(MaterialApp(
        home: ActionComposer(
            title: 'Reply',
            interaction: true,
            quote:
                const ComposerQuote(author: 'Alice', text: 'Original comment'),
            send: (text) async {})));
    await tester.pump();
    expect(tester.getBottomRight(find.byKey(const Key('composer-send'))).dy,
        lessThanOrEqualTo(520));
    await tester.enterText(find.byType(TextField), 'reply');
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
  for (final edit in [false, true]) {
    testWidgets('post editor shares the icon toolbar (edit=$edit)',
        (tester) async {
      final emoji = EmojiCatalogStore();
      addTearDown(emoji.dispose);
      await tester.pumpWidget(EmojiScope(
          store: emoji,
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates
            ],
            home: ActionComposer(
              title: 'Compose',
              initialText: edit ? 'Existing post' : '',
              original: edit ? null : const OriginalPostDraft(),
              store: edit
                  ? null
                  : OriginalPostDraftStore(const FlutterSecureStorage(), '7'),
              send: edit ? (_) async {} : null,
              sendOriginal: edit ? null : (_) async {},
            ),
          )));
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration!.border, InputBorder.none);
      expect(field.decoration!.filled, isFalse);
      final send = find.byKey(const Key('composer-send'));
      final photo = find.ancestor(
        of: find.byIcon(Icons.add_photo_alternate_outlined),
        matching: find.byType(IconButton),
      );
      expect(photo, edit ? findsNothing : findsOneWidget);
      expect(find.byIcon(Icons.alternate_email), findsOneWidget);
      expect(find.byIcon(Icons.tag), findsOneWidget);
      expect(find.byTooltip('Weibo emoji'), findsOneWidget);
      expect(
          tester.getCenter(find.byKey(const ValueKey('composer-counter'))).dy,
          tester.getCenter(find.byIcon(Icons.alternate_email)).dy);
      expect(tester.getBottomLeft(send).dy,
          lessThan(tester.getTopLeft(find.byType(TextField)).dy));
    });
  }

  Future<void> open(WidgetTester tester, ActionComposer composer) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => composer),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a staged photo can be sent as original', (tester) async {
    final directory = Directory.systemTemp.createTempSync('composer-original-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final photo = File('${directory.path}/photo.gif')
      ..writeAsBytesSync(base64Decode(
          'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7'));
    const picker = MethodChannel('plugins.flutter.io/image_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (_) async => [photo.path]);
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    OriginalPostDraft? sent;
    await open(
      tester,
      ActionComposer(
        title: 'Compose',
        original: const OriginalPostDraft(),
        sendOriginal: (draft) async {
          sent = draft;
        },
      ),
    );
    final toggle = find.byKey(const ValueKey('composer-original-photo-toggle'));
    expect(toggle, findsNothing);
    await tester.tap(find.byTooltip('Add photos'));
    final label = find.text('Original (0.04 KB)');
    for (var i = 0; i < 200 && label.evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
    expect(toggle, findsOneWidget);
    expect(label, findsOneWidget);
    expect(
        find.descendant(
            of: toggle, matching: find.byIcon(Icons.radio_button_unchecked)),
        findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(
        find.descendant(of: toggle, matching: find.byIcon(Icons.check_circle)),
        findsOneWidget);
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(sent?.originalPhotos, isTrue);
    expect(sent?.photos, hasLength(1));
    expect(find.byType(ActionComposer), findsNothing);
  });

  testWidgets('close and back confirm before discarding unsaved input',
      (tester) async {
    await open(tester,
        ActionComposer(title: 'Reply', interaction: true, send: (_) async {}));
    await tester.enterText(find.byType(TextField), 'Keep this reply');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Keep this reply'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);
  });

  for (final fail in [false, true]) {
    testWidgets('close waits for draft persistence (failure=$fail)',
        (tester) async {
      final save = Completer<void>();
      await open(
          tester,
          ActionComposer(
            title: 'New post',
            original: const OriginalPostDraft(),
            store: OriginalPostDraftStore(const FlutterSecureStorage(), '7'),
            sendOriginal: (_) async {},
            onDraftChanged: (_) => save.future,
          ));
      await tester.enterText(find.byType(TextField), 'Draft');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(ActionComposer), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      if (fail) {
        save.completeError(StateError('disk full'));
      } else {
        save.complete();
      }
      await tester.pumpAndSettle();
      if (fail) {
        expect(find.text('Discard your changes?'), findsOneWidget);
        await tester.tap(find.text('Keep editing'));
        await tester.pumpAndSettle();
        expect(find.text('Draft'), findsOneWidget);
      } else {
        expect(find.byType(ActionComposer), findsNothing);
      }
    });
  }

  testWidgets('back waits when a draft is edited and then reverted',
      (tester) async {
    final original = Completer<void>();
    final revert = Completer<void>();
    await open(
        tester,
        ActionComposer(
          title: 'New post',
          original: const OriginalPostDraft(text: 'Start'),
          store: OriginalPostDraftStore(const FlutterSecureStorage(), '7'),
          sendOriginal: (_) async {},
          onDraftChanged: (draft) =>
              draft.text == 'Changed' ? original.future : revert.future,
        ));
    final field = find.byType(TextField);
    await tester.enterText(field, 'Changed');
    await tester.enterText(field, 'Start');
    await tester.pump();
    original.complete();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    revert.completeError(StateError('disk full'));
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
  });

  testWidgets('a synchronous draft write failure still prompts on close',
      (tester) async {
    await open(
        tester,
        ActionComposer(
          title: 'New post',
          original: const OriginalPostDraft(),
          store: OriginalPostDraftStore(const FlutterSecureStorage(), '7'),
          sendOriginal: (_) async {},
          onDraftChanged: (_) => throw StateError('disk full'),
        ));
    await tester.enterText(find.byType(TextField), 'Draft');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
  });
}
