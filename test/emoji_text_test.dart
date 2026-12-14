import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_picker.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/emoji/unicode_emoji_runs.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
import 'package:flutterweibo/ui/app_theme_data.dart';

const _afcTopic = '#亚冠联赛[超话]#';
const _afcLink = 'http://t.cn/AXQAk009';
const _afcPost = '📅 2026/27亚冠二级联赛\n🆚 上海申花的1/8决赛\n'
    '$_afcTopic $_afcLink';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('splits the AFC post into emoji and ordinary text runs', () {
    expect(hasUnicodeEmoji(_afcPost), isTrue);
    expect(splitUnicodeEmojiRuns(_afcPost), [
      (text: '📅', isEmoji: true),
      (text: ' 2026/27亚冠二级联赛\n', isEmoji: false),
      (text: '🆚', isEmoji: true),
      (text: ' 上海申花的1/8决赛\n$_afcTopic $_afcLink', isEmoji: false),
    ]);
  });

  test('keeps complete emoji graphemes and coalesces adjacent emoji', () {
    const examples = [
      '🩵',
      '🐦‍🔥',
      '👨‍👩‍👧‍👦',
      '🫰🏻',
      '🇨🇳',
      '1️⃣',
      '#️⃣',
      '*\u20E3',
      '❤️',
      '☀️',
      '✈️',
      '⌚',
      '©️',
      '㊗️',
      '🫪',
    ];
    for (final emoji in examples) {
      expect(hasUnicodeEmoji(emoji), isTrue, reason: emoji);
      expect(splitUnicodeEmojiRuns('前$emoji 0#*'), [
        (text: '前', isEmoji: false),
        (text: emoji, isEmoji: true),
        (text: ' 0#*', isEmoji: false),
      ]);
    }
    final adjacent = examples.join();
    expect(splitUnicodeEmojiRuns(adjacent), [(text: adjacent, isEmoji: true)]);
  });

  test('keeps ASCII, CJK, and text-presentation symbols in text runs', () {
    expect(hasUnicodeEmoji(''), isFalse);
    expect(splitUnicodeEmojiRuns(''), isEmpty);
    for (final value in [
      '0123456789 #*/: 上海',
      '©®™→❤❤\uFE0E⌚\uFE0E📅\uFE0E〰〽㊗㊙',
      '𠮷🏳\u{1FAC7}',
    ]) {
      expect(hasUnicodeEmoji(value), isFalse, reason: value);
      expect(splitUnicodeEmojiRuns(value), [(text: value, isEmoji: false)]);
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
        'isolates emoji fonts and preserves AFC post links on $platform',
        (tester) async {
      final theme = ThemeData(platform: platform);
      final topics = <String>[];
      final links = <Uri>[];
      final urlStart = _afcPost.indexOf(_afcLink);
      final urlEnd = urlStart + _afcLink.length;
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SuperTopicLinkScope(
            onOpen: topics.add,
            child: DefaultTextStyle(
              style: const TextStyle(fontSize: 16),
              child: EmojiText(
                _afcPost,
                superTopicLinks: const {'亚冠联赛': '100808afc'},
                webLinks: {'$urlStart:$urlEnd': _afcLink},
                onOpenWeb: links.add,
              ),
            ),
          ),
        ),
      ));

      final richText = find.descendant(
          of: find.byType(EmojiText), matching: find.byType(RichText));
      final paragraph = tester.renderObject<RenderParagraph>(richText);
      expect(paragraph.text.toPlainText(), _afcPost);

      final text = tester.widget<Text>(find.descendant(
          of: find.byType(EmojiText), matching: find.byType(Text)));
      final spans = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
      final emojiFont = platform == TargetPlatform.iOS
          ? 'Apple Color Emoji'
          : appEmojiFontFamily;
      expect(
          spans
              .where((span) => span.style?.fontFamily == emojiFont)
              .map((span) => span.text),
          ['📅', '🆚']);
      final textFont = theme.textTheme.bodyMedium!.fontFamily;
      expect(textFont, isNotNull);
      expect(
          spans
              .singleWhere((span) => span.text!.contains('2026/27'))
              .style!
              .fontFamily,
          textFont);
      for (final label in [_afcTopic, _afcLink]) {
        final span = spans.singleWhere((span) => span.text == label);
        expect(span.style!.fontFamily, textFont);
        expect(span.style!.color, theme.colorScheme.primary);
        final start = _afcPost.indexOf(label);
        final boxes = paragraph.getBoxesForSelection(TextSelection(
          baseOffset: start,
          extentOffset: start + label.length,
        ));
        await tester
            .tapAt(paragraph.localToGlobal(boxes.first.toRect().center));
      }
      expect(topics, ['100808afc']);
      expect(links, [Uri.parse(_afcLink)]);
    });
  }

  testWidgets('plain emoji text retains the caller font for ordinary text',
      (tester) async {
    for (final value in ['📅 2026/27', '📅 2026/27 # *']) {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Scaffold(
          body: EmojiText(value, style: const TextStyle(fontFamily: 'Custom')),
        ),
      ));
      final text = tester.widget<Text>(find.descendant(
          of: find.byType(EmojiText), matching: find.byType(Text)));
      final span = text.textSpan! as TextSpan;
      expect(span.toPlainText(), value);
      final children = span.children!.cast<TextSpan>();
      expect(children.first.text, '📅');
      expect(children.first.style!.fontFamily, appEmojiFontFamily);
      expect(children.last.text, value.substring('📅'.length));
      expect(children.last.style!.fontFamily, 'Custom');
    }
  });

  testWidgets('a hash keycap stays together beside and inside a topic',
      (tester) async {
    const value = '#️⃣ #比分#️⃣1#';
    final theme = ThemeData(platform: TargetPlatform.android);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: const Scaffold(
        body: EmojiText(value, highlightReferences: true),
      ),
    ));
    final text = tester.widget<Text>(find.descendant(
        of: find.byType(EmojiText), matching: find.byType(Text)));
    final span = text.textSpan! as TextSpan;
    expect(span.toPlainText(), value);
    final children = span.children!.cast<TextSpan>();
    expect(children.map((span) => span.text), ['#️⃣', ' ', '#比分', '#️⃣', '1#']);
    expect(children[0].style!.fontFamily, appEmojiFontFamily);
    expect(children[3].style!.fontFamily, appEmojiFontFamily);
    for (final child in children.skip(2)) {
      expect(child.style!.color, theme.colorScheme.primary);
    }
  });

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
        find.byWidgetPredicate((widget) {
          if (widget is! Image) return false;
          final provider = widget.image;
          final inner =
              provider is ResizeImage ? provider.imageProvider : provider;
          return inner is AssetImage && inner.assetName == asset;
        }),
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

  test('ensureDesktopFresh coalesces concurrent loads and persists catalog',
      () async {
    final dir = await Directory.systemTemp.createTemp('weibo-emoji-sync-');
    final store = EmojiCatalogStore(supportDirectory: () async => dir);
    final reopened = EmojiCatalogStore(supportDirectory: () async => dir);
    var calls = 0;
    final completer = Completer<Map<String, dynamic>>();
    const url = 'https://h5.sinaimg.cn/m/emoticon/icon/default/new.png';
    store.desktopLoader = () {
      calls++;
      return completer.future;
    };
    try {
      await store.initialize();
      final f1 = store.ensureDesktopFresh();
      final f2 = store.ensureDesktopFresh();
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);
      expect(store.refreshing, isTrue);
      completer.complete({
        'ok': 1,
        'data': {
          'emoticon': {
            'ZH_CN': {
              '默认': [
                {'phrase': '[哇]', 'url': url},
              ],
            },
          },
        },
      });
      await Future.wait([f1, f2]);
      expect(store.refreshing, isFalse);
      expect(store.catalog.entries['[哇]']?.visible, isTrue);

      await reopened.initialize();
      expect(reopened.catalog.entries['[哇]']?.visible, isTrue);
      expect(reopened.catalog.updatedAt, isNotNull);
    } finally {
      store.dispose();
      reopened.dispose();
      await dir.delete(recursive: true);
    }
  });

  testWidgets(
      'EmojiPickerPanel opens on first visible group when recent is empty and refreshes desktop catalog',
      (tester) async {
    final store = EmojiCatalogStore(
        supportDirectory: () async => throw const FileSystemException());
    addTearDown(store.dispose);
    await tester.runAsync(store.initialize);
    const url = 'https://h5.sinaimg.cn/m/emoticon/icon/default/new.png';
    final completer = Completer<Map<String, dynamic>>();
    var loadCount = 0;
    store.desktopLoader = () {
      loadCount++;
      return completer.future;
    };

    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final changes = <String>[];

    await tester.pumpWidget(EmojiScope(
      store: store,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: EmojiPickerPanel(
            store: store,
            controller: controller,
            onChanged: changes.add,
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();

    // Auto-selects first visible category ('常用') instead of empty Recent tab.
    expect(loadCount, 1);
    expect(store.refreshing, isTrue);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byTooltip('[微笑]'), findsOneWidget);

    // Tapping an emoji keeps viewing '常用' instead of jumping to Recent.
    await tester.tap(find.byTooltip('[微笑]'));
    await tester.pump();
    expect(changes, ['[微笑]']);
    expect(find.byTooltip('[2021]'), findsOneWidget);

    completer.complete({
      'ok': 1,
      'data': {
        'emoticon': {
          'ZH_CN': {
            '常用': [
              {'phrase': '[哇]', 'url': url},
            ],
          },
        },
      },
    });
    await tester.pumpAndSettle();

    expect(store.refreshing, isFalse);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byTooltip('[哇]'), findsOneWidget);
  });
}
