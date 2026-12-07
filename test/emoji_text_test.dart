import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recent emoji are unique, newest first, and survive reopening',
      () async {
    final dir = await Directory.systemTemp.createTemp('weibo-emoji-recent-');
    final store = EmojiCatalogStore(supportDirectory: () async => dir);
    final reopened = EmojiCatalogStore(supportDirectory: () async => dir);
    try {
      await store.recordUse('[微笑]');
      await store.recordUse('[哈哈]');
      await store.recordUse('[微笑]');
      await store.recordUse('[宇航员]');
      await reopened.initialize();
      expect(reopened.recentTokens, ['[微笑]', '[哈哈]']);
    } finally {
      store.dispose();
      reopened.dispose();
      await dir.delete(recursive: true);
    }
  });

  testWidgets('the composer inserts at the selection and sends the shortcode',
      (tester) async {
    final store = EmojiCatalogStore(
        supportDirectory: () async => throw const FileSystemException());
    addTearDown(store.dispose);
    await tester.runAsync(store.initialize);
    final changes = <String>[];
    final sent = <String>[];
    await tester.pumpWidget(EmojiScope(
      store: store,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                    onPressed: () =>
                        Navigator.of(context).push<void>(MaterialPageRoute(
                      builder: (_) => ActionComposer(
                        title: '评论',
                        initialText: '前后',
                        onTextChanged: changes.add,
                        send: (text) async => sent.add(text),
                      ),
                    )),
                    child: const Text('打开评论'),
                  )),
        ),
      ),
    ));
    await tester.tap(find.text('打开评论'));
    await tester.pumpAndSettle();
    final input = tester.widget<TextField>(find.byType(TextField));
    input.controller!.selection = const TextSelection.collapsed(offset: 1);
    await tester.tap(find.byTooltip('微博表情'));
    await tester.pumpAndSettle();
    expect(find.text('最近使用'), findsOneWidget);
    await tester.tap(find.text('常用'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('[2021]'));
    await tester.pumpAndSettle();
    expect(input.controller!.text, '前[2021]后');
    expect(changes, ['前[2021]后']);
    await tester.tap(find.text('最近使用'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('[2021]'), findsOneWidget);
    await tester.tap(find.byTooltip('切换到键盘'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('微博表情'), findsOneWidget);
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(sent, ['前[2021]后']);
  });

  testWidgets('original composer keeps the audience after a send failure',
      (tester) async {
    final store = OriginalPostDraftStore(const FlutterSecureStorage(), '123');
    final sent = <OriginalPostDraft>[];
    final edits = <OriginalPostDraft>[];
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: ActionComposer(
        title: 'Write a post',
        original: const OriginalPostDraft(text: 'Draft'),
        store: store,
        onDraftChanged: edits.add,
        sendOriginal: (draft) async {
          sent.add(draft);
          throw const FeedException('Upload failed');
        },
      ),
    ));
    await tester.tap(find.byTooltip('Audience'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Only me'));
    await tester.pumpAndSettle();
    expect(edits.last.visibility, PostVisibility.onlyMe);
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(sent.single.visibility, PostVisibility.onlyMe);
    expect(sent.single.text, 'Draft');
    expect(find.text('Only me'), findsOneWidget);
    expect(find.text('Upload failed'), findsOneWidget);
  });

  testWidgets('photo access denial leaves an interaction ready to send text',
      (tester) async {
    final sent = <String>[];
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ActionComposer(
        title: '评论',
        initialText: '文字评论',
        checkPhotoAccess: () async =>
            throw const FeedException(Copy.composerPhotoMembersOnly),
        sendWithPhoto: (text, photo) async {
          expect(photo, isNull);
          sent.add(text);
        },
      ),
    ));
    await tester.tap(find.byTooltip('添加图片'));
    await tester.pumpAndSettle();
    expect(find.text('只有微博会员可以上传图片，仍可发送文字。'), findsOneWidget);
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(sent, ['文字评论']);
  });

  testWidgets('uses the bundled image and keeps unknown shortcodes readable',
      (tester) async {
    final store = EmojiCatalogStore();
    addTearDown(store.dispose);
    await tester.runAsync(store.initialize);
    final asset = store.catalog.entries['[宇航员]']!.asset!;
    final bytes = await tester.runAsync(() => rootBundle.load(asset));
    expect(bytes!.getUint32(0), 0x89504e47);

    await tester.pumpWidget(EmojiScope(
      store: store,
      child: const MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: EmojiText('你好[宇航员][未收录]')),
      ),
    ));
    expect(
        find.byWidgetPredicate((widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName == asset),
        findsOneWidget);
    expect(find.textContaining('[未收录]', findRichText: true), findsOneWidget);
  });

  testWidgets('learns safe HTML images without changing text or picker state',
      (tester) async {
    const url = 'https://h5.sinaimg.cn/m/emoticon/icon/default/new.png';
    final post = WeiboPost.fromJson({
      'idstr': '1',
      'text_raw': '[新增][外链]',
      'text': '<img alt="[新增]" src="$url">'
          '<img alt="[外链]" src="https://example.invalid/x.png">',
    });
    expect(post.text, '[新增][外链]');
    expect(post.emojiImages, {'[新增]': url});
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('weibo-emoji-');
      final first = EmojiCatalogStore(supportDirectory: () async => dir);
      final reopened = EmojiCatalogStore(supportDirectory: () async => dir);
      try {
        await first.observe(post.emojiImages);
        await reopened.initialize();
        expect(reopened.catalog.entries['[新增]']?.url, url);
        expect(reopened.catalog.entries['[新增]']?.visible, isFalse);
        expect(reopened.catalog.entries['[外链]'], isNull);
        expect(reopened.catalog.entries['[宇航员]']?.asset, isNotNull);
        expect(reopened.catalog.entries['[微笑]']?.visible, isTrue);
      } finally {
        first.dispose();
        reopened.dispose();
        await dir.delete(recursive: true);
      }
    });
  });
}
