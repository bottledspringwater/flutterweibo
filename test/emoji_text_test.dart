import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/article_reader_page.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_picker.dart';
import 'package:flutterweibo/emoji/emoji_picker_preferences.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/emoji/unicode_emoji_runs.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/reading/reading_text_settings.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/sharing/post_share_poster.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
import 'package:flutterweibo/text/topic_links.dart';
import 'package:flutterweibo/ui/app_theme_data.dart';

const _afcTopic = '#亚冠联赛[超话]#';
const _afcLink = 'http://t.cn/AXQAk009';
const _afcPost = '📅 2026/27亚冠二级联赛\n🆚 上海申花的1/8决赛\n'
    '$_afcTopic $_afcLink';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => EmojiPickerPreferences.resetForTest());

  const sample = '🏰🎀ྀི ';
  const marks = '\u0F80\u0F72';
  test('separates cross-script marks in post 5377884413231775', () {
    expect(splitUnicodeClusters('🎀$marks'), ['🎀', marks]);
    expect(splitUnicodeClusters(sample), ['🏰', '🎀', marks, ' ']);
    const color = UnicodeTextRunKind.colorEmoji;
    const ordinary = UnicodeTextRunKind.ordinary;
    const combining = UnicodeTextRunKind.combiningMarks;
    expect(splitUnicodeTextRuns(sample), [
      (text: '🏰🎀', kind: color),
      (text: marks, kind: combining),
      (text: ' ', kind: ordinary),
    ]);
    expect(splitUnicodeEmojiRuns(sample), [
      (text: '🏰🎀', isEmoji: true),
      (text: '$marks ', isEmoji: false),
    ]);
    expect(needsEmojiFontIsolation(sample), isTrue);
    expect(hasUnicodeEmoji(sample), isTrue);
  });

  test('keeps sequence controls with their bases and isolates ornaments', () {
    const color = UnicodeTextRunKind.colorEmoji;
    const ordinary = UnicodeTextRunKind.ordinary;
    const england = '🏴\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}';
    for (final (base, suffix, kind) in const [
      ('🎀', marks, color),
      ('🩷', marks, color),
      ('❤️', marks, color),
      ('❤', marks, UnicodeTextRunKind.isolatedSymbol),
      ('1️⃣', marks, color),
      ('🇨🇳', marks, color),
      ('🐦‍🔥', marks, color),
      (england, marks, color),
      ('©️', marks, color),
      ('🫰🏻', marks, color),
      ('✨', '\u0301', color),
      ('😂', '\u20E0', color),
      ('宝宝', marks, ordinary),
      ('(｡•ᴗ•｡)', marks, ordinary),
    ]) {
      final value = '$base$suffix';
      expect(splitUnicodeClusters(value), [...base.characters, suffix],
          reason: value);
      expect(
          splitUnicodeTextRuns(value),
          [
            (text: base, kind: kind),
            (text: suffix, kind: UnicodeTextRunKind.combiningMarks),
          ],
          reason: value);
      expect(
          splitUnicodeEmojiRuns(value),
          kind == color
              ? [
                  (text: base, isEmoji: true),
                  (text: suffix, isEmoji: false),
                ]
              : [(text: value, isEmoji: false)],
          reason: value);
      expect(needsEmojiFontIsolation(value), isTrue, reason: value);
      expect(hasUnicodeEmoji(value), kind == color, reason: value);
    }
    const tibetan = 'བོད';
    expect(splitUnicodeClusters(tibetan), ['བོ', 'ད']);
    expect(splitUnicodeTextRuns(tibetan), [(text: tibetan, kind: ordinary)]);
    expect(splitUnicodeEmojiRuns(tibetan), [(text: tibetan, isEmoji: false)]);
    expect(needsEmojiFontIsolation(tibetan), isFalse);
    expect(hasUnicodeEmoji(tibetan), isFalse);
    expect(isSyllabicAboveCombiningMarks(marks), isTrue);
    expect(isSyllabicAboveCombiningMarks(''), isFalse);
    expect(isSyllabicAboveCombiningMarks('$marks\u0301'), isFalse);
  });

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
    expect(needsEmojiFontIsolation(''), isFalse);
    expect(splitUnicodeEmojiRuns(''), isEmpty);
    expect(splitUnicodeTextRuns(''), isEmpty);
    const ordinary = UnicodeTextRunKind.ordinary;
    const colorEmoji = UnicodeTextRunKind.colorEmoji;
    const isolatedSymbol = UnicodeTextRunKind.isolatedSymbol;
    for (final (value, kind) in const [
      ('0123456789 #*/:', ordinary),
      ('上海', ordinary),
      ('©®™→', ordinary),
      ('𠮷', ordinary),
      ('2026/27 普通文本 ©®™→ 𠮷', ordinary),
      ('🏳', colorEmoji),
      ('\u{1FAC7}', isolatedSymbol),
      ('❤\uFE0E', isolatedSymbol),
      ('⌚\uFE0E', isolatedSymbol),
      ('📅\uFE0E', isolatedSymbol),
    ]) {
      expect(needsEmojiFontIsolation(value), kind != ordinary, reason: value);
      expect(hasUnicodeEmoji(value), kind == colorEmoji, reason: value);
      expect(splitUnicodeTextRuns(value), [(text: value, kind: kind)],
          reason: value);
      expect(splitUnicodeEmojiRuns(value),
          [(text: value, isEmoji: kind == colorEmoji)],
          reason: value);
    }
    for (final cluster in ['0', '#', '*', '上', '©', '®', '™', '→', '𠮷']) {
      expect(classifyUnicodeCluster(cluster), ordinary, reason: cluster);
    }
  });

  group('Unicode font runs', () {
    const colorEmoji = UnicodeTextRunKind.colorEmoji;
    const isolatedSymbol = UnicodeTextRunKind.isolatedSymbol;

    test('color emoji and emoji sequences keep their graphemes', () {
      for (final cluster in [
        '📅',
        '🆚',
        '⏩',
        '🩵',
        '🩷',
        '🫚',
        '🐦‍🔥',
        '👨‍👩‍👧‍👦',
        '🫰🏻',
        '🇨🇳',
        '1️⃣',
        '#️⃣',
        '*\u20E3',
      ]) {
        _expectUnicodeRun(cluster, ' 2026/27 2.0x #0*', colorEmoji);
      }
    });

    test('SMP text-default emoji use a color emoji run', () {
      for (final (cluster, suffix) in [
        ('🗓', ' 2026/12/17'),
        ('🎙', ' 3:00'),
        ('🌶', ' 2.0x'),
        ('🍽', ' 12:30'),
        ('🏳', ' 2026'),
        ('🅰', ' 100'),
      ]) {
        _expectUnicodeRun(cluster, suffix, colorEmoji);
      }
    });

    test('bare ZWJ sequences use a color emoji run', () {
      for (final (cluster, suffix) in [
        ('❤‍🔥', ' 2026'),
        ('❤‍🩹', ' 100'),
        ('⛓‍💥', ' 2026'),
        ('🏳‍🌈', ' 2026'),
        ('👁‍🗨', ' 100'),
      ]) {
        _expectUnicodeRun(cluster, suffix, colorEmoji);
      }
    });

    test('BMP text-default emoji use an isolated symbol run', () {
      for (final (cluster, suffix) in [
        ('❤', ' 100'),
        ('⚠', ' 2.0x'),
        ('☀', ' 28'),
        ('▶', ' 10:07'),
        ('⏸', ' 1:00'),
        ('▪', ' 2026'),
        ('↔', ' 100'),
        ('‼', ' 2026'),
        ('〰', ' 2026'),
        ('㊗', ' 2026'),
      ]) {
        _expectUnicodeRun(cluster, suffix, isolatedSymbol);
      }
    });

    test('explicit text presentation and unassigned SMP code points isolate',
        () {
      for (final (cluster, suffix) in [
        ('📅\uFE0E', ' 2026'),
        ('❤\uFE0E', ' 100'),
        ('⌚\uFE0E', ' 12:00'),
        ('\u{1FAC7}', ' 2026'),
      ]) {
        _expectUnicodeRun(cluster, suffix, isolatedSymbol);
      }
    });
  });

  group('safe text widgets', () {
    const plainText = '2026/27 普通文本 ©®™→';
    const mixedText = '🗓 2026/27 ⚠ 2.0x ❤\uFE0E 100 🩵 2026';
    const baseFontFamily = 'Custom';
    const style = TextStyle(
      fontFamily: baseFontFamily,
      fontFamilyFallback: ['Caller fallback'],
    );

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      final apple = platform == TargetPlatform.iOS;
      final font = apple ? 'Apple Color Emoji' : appEmojiFontFamily;
      testWidgets(
          'ornaments preserve width, semantics and topic taps on $platform',
          (tester) async {
        Widget host(Widget child) => MaterialApp(
              theme: ThemeData(platform: platform),
              home: Scaffold(
                  body: Center(
                      child: IntrinsicWidth(
                          child: IntrinsicHeight(child: child)))),
            );
        const style = TextStyle(fontSize: 21);
        for (final widget in const [
          EmojiText(sample,
              style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
          SafeEmojiText(sample,
              style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
        ]) {
          await tester.pumpWidget(host(widget));
          final root =
              tester.widget<Text>(find.byType(Text)).textSpan! as TextSpan;
          final castle = root.children!.first as TextSpan;
          expect(castle.text, '🏰');
          expect(castle.style!.fontFamily, font);
          final finder = find.byType(EmojiCombiningOrnament);
          final ornament = tester.widget<EmojiCombiningOrnament>(finder);
          expect(ornament.base, '🎀');
          expect(ornament.marks, marks);
          expect(ornament.baseStyle!.fontFamily, font);
          expect(ornament.marksStyle.locale, const Locale('bo'));
          expect(ornament.isApple, apple);
          expect(find.bySemanticsLabel('🎀$marks'), findsOneWidget);
          final width = tester.getSize(finder).width;
          await tester
              .pumpWidget(host(const SafeEmojiText('🎀', style: style)));
          expect(width,
              closeTo(tester.getSize(find.byType(RichText)).width, 0.05));
        }
        final normalWidth = tester.getSize(find.byType(RichText)).width;
        final settings = ReadingTextSettings();
        addTearDown(settings.dispose);
        Future<void> checkScale(Widget child, double factor) async {
          await tester.pumpWidget(host(SafeEmojiText('🎀',
              style: style, textScaler: TextScaler.linear(factor))));
          final expected = tester.getSize(find.byType(RichText)).width;
          expect(expected, closeTo(normalWidth * factor, 0.05));
          await tester.pumpWidget(host(child));
          final finder = find.byType(EmojiCombiningOrnament);
          expect(tester.getSize(finder).width, closeTo(expected, 0.05));
          final box = tester.renderObject<RenderBox>(finder);
          final right = box.localToGlobal(Offset(box.size.width, 0));
          expect(right.dx - box.localToGlobal(Offset.zero).dx,
              closeTo(expected, 0.05));
        }

        const scaler = TextScaler.linear(1.5);
        await checkScale(
            const SafeEmojiText(sample, style: style, textScaler: scaler), 1.5);
        final reading = ReadingTextScope(
            settings: settings,
            child: const EmojiText(sample, style: style, reading: true));
        await checkScale(
            MediaQuery(
                data: const MediaQueryData(textScaler: scaler), child: reading),
            1.5);
        settings.value = ReadingTextSize.extraLarge;
        await checkScale(reading, settings.value.factor!);

        await tester.pumpWidget(host(const SafeEmojiText(' $marks')));
        expect(find.byType(EmojiCombiningOrnament), findsNothing);
        final standalone =
            tester.widget<Text>(find.byType(Text)).textSpan! as TextSpan;
        expect(standalone.toPlainText(), ' $marks');
        expect(standalone.children!.last.style!.locale, const Locale('bo'));

        final opened = <String>[];
        const topic = '#🎀ྀི话题#';
        await tester.pumpWidget(host(
            TopicLinkScope(onOpen: opened.add, child: const EmojiText(topic))));
        await tester.tap(find.byType(EmojiCombiningOrnament));
        expect(opened, [topic]);
      });

      testWidgets(
          'selecting and editing keep original ornament offsets on $platform',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
            theme: ThemeData(platform: platform),
            home: const Scaffold(body: SafeEmojiSelectableText(sample))));
        final selectable = find.byType(SelectableText);
        final controller = EmojiSafeTextEditingController(text: sample);
        addTearDown(controller.dispose);
        for (final root in [
          tester.widget<SelectableText>(selectable).textSpan!,
          controller.buildTextSpan(
              context: tester.element(selectable), withComposing: true),
        ]) {
          expect(root.toPlainText(), sample);
          final spans = root.children!.cast<TextSpan>();
          expect(spans.map((s) => s.text), ['🏰🎀', marks, ' ']);
          expect(spans.first.style!.fontFamily, font);
          expect(spans[1].style!.locale, const Locale('bo'));
          expect(spans[1].style!.fontFamily, isNot(font));
          expect(spans[1].style!.fontFamilyFallback,
              apple ? ['Kailasa', 'Apple Symbols'] : ['sans-serif']);
        }
      });

      final isIOS = platform == TargetPlatform.iOS;
      final emojiFont = isIOS ? 'Apple Color Emoji' : 'NotoColorEmojiNew';
      final emojiFallback = isIOS ? const <String>[] : ['Noto Color Emoji'];
      final symbolFallback = isIOS ? ['Apple Symbols'] : ['sans-serif'];

      testWidgets('plain wrappers use direct text on $platform',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(platform: platform),
          home: const Scaffold(
            body: Column(
              children: [
                SafeEmojiText(plainText, style: style),
                SafeEmojiSelectableText(plainText, style: style),
              ],
            ),
          ),
        ));

        final text = tester.widget<Text>(find.descendant(
            of: find.byType(SafeEmojiText), matching: find.byType(Text)));
        final selectable = tester.widget<SelectableText>(find.descendant(
          of: find.byType(SafeEmojiSelectableText),
          matching: find.byType(SelectableText),
        ));
        expect(text.data, plainText);
        expect(text.textSpan, isNull);
        expect(selectable.data, plainText);
        expect(selectable.textSpan, isNull);
      });

      testWidgets('mixed wrappers isolate all three font runs on $platform',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(platform: platform),
          home: const Scaffold(
            body: Column(
              children: [
                SafeEmojiText(mixedText, style: style),
                SafeEmojiSelectableText(mixedText, style: style),
              ],
            ),
          ),
        ));

        final text = tester.widget<Text>(find.descendant(
            of: find.byType(SafeEmojiText), matching: find.byType(Text)));
        final selectable = tester.widget<SelectableText>(find.descendant(
          of: find.byType(SafeEmojiSelectableText),
          matching: find.byType(SelectableText),
        ));
        for (final root in [text.textSpan as TextSpan, selectable.textSpan!]) {
          _expectStyledSpans(root, mixedText, [
            ('🗓', emojiFont, emojiFallback),
            (' 2026/27 ', null, null),
            ('⚠', baseFontFamily, symbolFallback),
            (' 2.0x ', null, null),
            ('❤\uFE0E', baseFontFamily, symbolFallback),
            (' 100 ', null, null),
            ('🩵', emojiFont, emojiFallback),
            (' 2026', null, null),
          ]);
        }
      });

      testWidgets(
          'editing controller preserves font runs and composition on '
          '$platform', (tester) async {
        final controller = EmojiSafeTextEditingController(text: plainText);
        addTearDown(controller.dispose);
        const anchor = Key('controller-context');
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(platform: platform),
          home: const Scaffold(body: SizedBox(key: anchor)),
        ));
        final context = tester.element(find.byKey(anchor));
        final plain = controller.buildTextSpan(
            context: context, style: style, withComposing: false);
        expect(plain.text, plainText);
        expect(plain.children, isNull);

        const input = '🗓 2026/27 ⚠ 2.0x';
        controller.text = input;
        final mixed = controller.buildTextSpan(
            context: context, style: style, withComposing: false);
        expect(mixed.style, style);
        _expectStyledSpans(mixed, input, [
          ('🗓', emojiFont, emojiFallback),
          (' 2026/27 ', null, null),
          ('⚠', baseFontFamily, symbolFallback),
          (' 2.0x', null, null),
        ]);

        // The calendar occupies two UTF-16 code units, followed by a space.
        for (final (range, composingText) in const [
          (TextRange(start: 2, end: 9), ' 2026/2'),
          (TextRange(start: 3, end: 10), '2026/27'),
        ]) {
          controller.value = controller.value.copyWith(composing: range);
          expect(controller.value.isComposingRangeValid, isTrue);
          expect(range.textInside(input), composingText);
          final composing = controller.buildTextSpan(
              context: context, style: style, withComposing: true);
          expect(composing.toPlainText(), input);
          expect(composing.toPlainText().length, input.length);
          expect(composing.style, style);
          final underlined = composing.children!.cast<TextSpan>().where(
              (span) => span.style?.decoration == TextDecoration.underline);
          expect(underlined.map((span) => span.text), [composingText]);
          expect(underlined.single.style?.fontFamily, isNull);
          expect(underlined.single.style?.fontFamilyFallback, isNull);
        }
      });
    }
  });

  group('rendered user-content font runs', () {
    void checkSurface(
      String name,
      Widget surface,
      List<(String, String)> content, {
      bool isPage = false,
    }) {
      testWidgets('$name isolates user content', (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: isPage ? surface : Scaffold(body: Align(child: surface)),
        ));

        for (final (emoji, ordinary) in content) {
          final value = '$emoji$ordinary';
          final paragraph = find.byWidgetPredicate((widget) =>
              widget is RichText && widget.text.toPlainText() == value);
          expect(paragraph, findsOneWidget, reason: '$name: $value');
          final root = tester.renderObject<RenderParagraph>(paragraph).text;
          final spans = <TextSpan>[];
          root.visitChildren((span) {
            if (span is TextSpan && span.text?.isNotEmpty == true) {
              spans.add(span);
            }
            return true;
          });
          expect(spans.map((span) => span.text), [emoji, ordinary],
              reason: '$name: $value');
          expect(spans.first.style?.fontFamily, isNotNull,
              reason: '$name: $value');
          final ordinaryStyle = spans.last.style;
          expect(ordinaryStyle?.fontFamily,
              isNot(isIn(['NotoColorEmojiNew', 'Apple Color Emoji'])),
              reason: '$name: $value');
          expect(ordinaryStyle?.fontFamily, isNull, reason: '$name: $value');
          expect(ordinaryStyle?.fontFamilyFallback, isNull,
              reason: '$name: $value');
        }
      });
    }

    checkSurface(
      'UserName',
      const UserName(name: '🗓 2026用户'),
      const [('🗓', ' 2026用户')],
    );
    checkSurface(
      'PostArticleCard',
      const PostArticleCard(
        article: PostArticle(title: '🗓 2026/27 标题', summary: '⚠ 2.0x 摘要'),
      ),
      const [('🗓', ' 2026/27 标题'), ('⚠', ' 2.0x 摘要')],
    );
    checkSurface(
      'PostLiveCard',
      const PostLiveCard(
        live: PostLive(liveId: '1', title: '🎙 2026 直播', author: '⚠ 主播 01'),
      ),
      const [('🎙', ' 2026 直播'), ('⚠', ' 主播 01')],
    );
    checkSurface(
      'PostPollCard',
      const PostPollCard(
        poll: PostPoll(
          title: '🗓 2026 投票',
          options: [PostPollOption(text: '⚠ 2.0x 选项1')],
        ),
      ),
      const [('🗓', ' 2026 投票'), ('⚠', ' 2.0x 选项1')],
    );
    checkSurface(
      'ArticleReaderPage',
      const ArticleReaderPage(article: PostArticle(title: '🗓 2026/27 长文')),
      const [('🗓', ' 2026/27 长文')],
      isPage: true,
    );
    checkSurface(
      'ActionComposer',
      ActionComposer(
        title: '转发',
        quote: const ComposerQuote(author: '⚠ 作者01', text: '🗓 2026/27 引用'),
        send: (_) async {},
      ),
      const [('⚠', ' 作者01'), ('🗓', ' 2026/27 引用')],
      isPage: true,
    );
    checkSurface(
      'PostSharePoster',
      const PostSharePoster(
        post: WeiboPost(id: '1', author: '⚠ 作者', text: '🗓 2026/27 正文'),
        options: (
          background: PosterBackground.paper,
          stackImages: false,
          showImages: false,
          showCounts: false,
          showQr: false,
          includeHotComments: false,
        ),
      ),
      const [('⚠', ' 作者'), ('🗓', ' 2026/27 正文')],
    );
  });

  test(
      'user-content Text/SelectableText surfaces route through SafeEmoji wrappers',
      () {
    const expressions = [
      'article.title',
      'poll.title',
      'option.text',
      'live.title',
      'quote.text',
      'quote.author',
      'profile.description',
      'user.description',
      'user.name',
      'member.bio',
      'member.name',
      'topic.name',
      'topic.description',
      'post.author',
      'post.text',
      '_video.title',
      'session.video.title',
      'chat.title',
      'chat.preview',
      'message.sender',
      'entry.content.text',
    ];
    final arguments = expressions.map(RegExp.escape).join('|');
    final rawCall =
        RegExp(r'\b(?:Text|SelectableText)[\t ]*\([\t ]*(?:\n[\t ]*)?'
            '(?:$arguments)'
            r'\b');
    final dartFiles = Directory('lib')
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    final files = dartFiles.where((file) {
      final path = file.path.replaceAll(Platform.pathSeparator, '/');
      return !path.startsWith('lib/emoji/') && !path.startsWith('lib/l10n/');
    }).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final violations = <String>[];
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        final nextLine = index + 1 < lines.length ? lines[index + 1] : '';
        if (rawCall.allMatches('$line\n$nextLine').any(
              (match) => match.start < line.length,
            )) {
          violations.add('${file.path}:${index + 1}: $line');
        }
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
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
      // DefaultTextStyle(style: TextStyle(fontSize: 16)) leaves fontFamily
      // null (platform default); ordinary/link spans must preserve that null
      // fontFamily instead of forcing Roboto / CupertinoSystemText.
      expect(paragraph.text.style?.fontFamily, isNull);
      final ordinarySpan =
          spans.singleWhere((span) => span.text!.contains('2026/27'));
      expect(ordinarySpan.style, isNull);
      for (final label in [_afcTopic, _afcLink]) {
        final span = spans.singleWhere((span) => span.text == label);
        expect(span.style!.fontFamily, isNull);
        expect(span.style!.fontFamilyFallback, isNull);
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
      final richText = find.descendant(
          of: find.byType(EmojiText), matching: find.byType(RichText));
      final paragraph = tester.renderObject<RenderParagraph>(richText);
      expect(paragraph.text.style?.fontFamily, 'Custom');
      final span = text.textSpan! as TextSpan;
      expect(span.toPlainText(), value);
      final children = span.children!.cast<TextSpan>();
      expect(children.first.text, '📅');
      expect(children.first.style!.fontFamily, appEmojiFontFamily);
      expect(children.last.text, value.substring('📅'.length));
      expect(children.last.style, isNull);
    }
  });

  testWidgets(
      'ordinary CJK text keeps identical effective TextStyle across plain, '
      'Weibo emoticon, and Unicode emoji posts and detail comments',
      (tester) async {
    final store = EmojiCatalogStore();
    addTearDown(store.dispose);
    await tester.runAsync(store.initialize);

    const feedStyle = TextStyle(fontSize: 16, height: 1.5);
    await tester.pumpWidget(EmojiScope(
      store: store,
      child: MaterialApp(
        theme: buildAppTheme(Brightness.light),
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Builder(
          builder: (context) {
            final commentStyle =
                Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45);
            return Scaffold(
              body: Column(
                children: [
                  const EmojiText('我经常梦到有猫被虐待',
                      key: Key('feed-plain'), style: feedStyle),
                  const EmojiText('都弗利萨打雅木茶[微笑]',
                      key: Key('feed-weibo-emoji'), style: feedStyle),
                  const EmojiText('维克多·冯·杜姆😅',
                      key: Key('feed-unicode-emoji'), style: feedStyle),
                  EmojiText('高柱我问你万一合同上压根没禁恋爱',
                      key: const Key('detail-plain'), style: commentStyle),
                  EmojiText('那些还在帮忙洗的😄',
                      key: const Key('detail-unicode-emoji'),
                      style: commentStyle),
                ],
              ),
            );
          },
        ),
      ),
    ));

    TextStyle effectiveOrdinaryStyle(Key key, String needle) {
      final rich =
          find.descendant(of: find.byKey(key), matching: find.byType(RichText));
      final root = tester.renderObject<RenderParagraph>(rich).text;
      TextStyle? resolved;
      void walk(InlineSpan span, TextStyle? inherited) {
        if (span is! TextSpan) return;
        final current =
            inherited == null ? span.style : inherited.merge(span.style);
        if (span.text != null && span.text!.contains(needle)) {
          resolved = current;
        }
        for (final child in span.children ?? const <InlineSpan>[]) {
          walk(child, current);
        }
      }

      walk(root, null);
      expect(resolved, isNotNull, reason: '$key ($needle)');
      return resolved!;
    }

    final feedPlain = effectiveOrdinaryStyle(const Key('feed-plain'), '我经常');
    final feedWeibo =
        effectiveOrdinaryStyle(const Key('feed-weibo-emoji'), '都弗利萨');
    final feedUnicode =
        effectiveOrdinaryStyle(const Key('feed-unicode-emoji'), '维克多');
    expect(feedWeibo.fontFamily, feedPlain.fontFamily);
    expect(feedUnicode.fontFamily, feedPlain.fontFamily);
    expect(
        listEquals(feedWeibo.fontFamilyFallback, feedPlain.fontFamilyFallback),
        isTrue);
    expect(
        listEquals(
            feedUnicode.fontFamilyFallback, feedPlain.fontFamilyFallback),
        isTrue);
    expect(feedUnicode.fontWeight, feedPlain.fontWeight);
    expect(feedUnicode.fontSize, feedPlain.fontSize);
    expect(feedUnicode.height, feedPlain.height);

    final detailPlain =
        effectiveOrdinaryStyle(const Key('detail-plain'), '高柱我问你');
    final detailUnicode =
        effectiveOrdinaryStyle(const Key('detail-unicode-emoji'), '那些还在');
    expect(detailUnicode.fontFamily, detailPlain.fontFamily);
    expect(
        listEquals(
            detailUnicode.fontFamilyFallback, detailPlain.fontFamilyFallback),
        isTrue);
    expect(detailUnicode.fontWeight, detailPlain.fontWeight);
    expect(detailUnicode.fontSize, detailPlain.fontSize);
    expect(detailUnicode.height, detailPlain.height);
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
      await store.recordUse('[未知不存在]');
      await reopened.initialize();
      expect(reopened.recentTokens, ['[宇航员]', '[微笑]', '[哈哈]']);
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
    await tester.tap(find.text('热门'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('[2021]'));
    await tester.pumpAndSettle();
    expect(input.controller!.text, '前[2021]后');
    expect(changes, ['前[2021]后']);
    await tester.tap(find.text('最近使用'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('[2021]'), findsOneWidget);
    await tester.tap(find.byKey(const Key('emoji-picker-search-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('emoji-picker-search-field')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('emoji-picker-search-field')), findsNothing);
    expect(find.text('最近使用'), findsOneWidget);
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
    expect(find.byWidgetPredicate((widget) {
      if (widget is! Image) return false;
      final provider = widget.image;
      final inner = provider is ResizeImage ? provider.imageProvider : provider;
      return inner is AssetImage && inner.assetName == asset;
    }), findsOneWidget);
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

    for (final tab in ['热门', '其他', '主题', '更多']) {
      expect(find.text(tab), findsOneWidget);
    }
    expect(loadCount, 1);
    expect(store.refreshing, isTrue);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byTooltip('[微笑]'), findsOneWidget);

    // Tapping an emoji keeps viewing '热门' instead of jumping to Recent.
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

  testWidgets('picker groups themes, sorts More and searches hidden emoji',
      (tester) async {
    final store = EmojiCatalogStore(
        supportDirectory: () async => throw const FileSystemException());
    addTearDown(store.dispose);
    await tester.runAsync(store.initialize);
    await store.observe({
      '[旧毛球]': 'https://face.t.sinajs.cn/face/2021_old.png',
      '[新毛球]': 'https://face.t.sinajs.cn/face/2025_new.png',
    });
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final focus = <bool>[];
    await tester.pumpWidget(EmojiScope(
      store: store,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
            body: EmojiPickerPanel(
          store: store,
          controller: controller,
          onChanged: (_) {},
          onSearchFocusChanged: focus.add,
        )),
      ),
    ));
    await tester.pumpAndSettle();
    for (final tab in ['最近使用', '热门', '其他', '主题', '更多']) {
      expect(find.text(tab), findsOneWidget);
    }
    await tester.tap(find.text('主题'));
    await tester.pumpAndSettle();
    for (final title in ['哆啦A梦', '罗小黑', '影视']) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byTooltip('[新毛球]')).dx,
        lessThan(tester.getTopLeft(find.byTooltip('[旧毛球]')).dx));
    await tester.tap(find.byKey(const Key('emoji-picker-search-toggle')));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('emoji-picker-search-field'));
    await tester.enterText(field, '不存在');
    await tester.pump();
    expect(find.text('未找到匹配的表情'), findsOneWidget);
    await tester.enterText(field, '新毛球');
    await tester.pump();
    await tester.tap(find.byTooltip('[新毛球]'));
    await tester.pumpAndSettle();
    expect(controller.text, '[新毛球]');
    expect(field, findsOneWidget);
    await tester.tap(find.byKey(const Key('emoji-picker-search-close')));
    await tester.pumpAndSettle();
    expect(focus, [true, false]);
    await tester.tap(find.text('最近使用'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('[新毛球]'), findsOneWidget);
    expect(find.byTooltip('[旧毛球]'), findsNothing);
  });

  test('enclosed CJK and alphanumeric emoji classify as colorEmoji runs', () {
    for (final (sample, prefix, emoji, suffix) in const [
      ('并且🈷直男1。', '并且', '🈷', '直男1。'),
      ('测试🅰区100', '测试', '🅰', '区100'),
      ('测试🅱区', '测试', '🅱', '区'),
      ('测试🅾型', '测试', '🅾', '型'),
      ('测试🅿位', '测试', '🅿', '位'),
      ('测试🈂点', '测试', '🈂', '点'),
      ('测试🈚效', '测试', '🈚', '效'),
      ('测试🈲止', '测试', '🈲', '止'),
      ('测试㊗️贺', '测试', '㊗️', '贺'),
      ('测试㊙️密', '测试', '㊙️', '密'),
    ]) {
      expect(hasUnicodeEmoji(sample), isTrue, reason: sample);
      expect(
        splitUnicodeTextRuns(sample),
        [
          (text: prefix, kind: UnicodeTextRunKind.ordinary),
          (text: emoji, kind: UnicodeTextRunKind.colorEmoji),
          (text: suffix, kind: UnicodeTextRunKind.ordinary),
        ],
        reason: sample,
      );
    }
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
        'enclosed emoji sets platform-appropriate locale and leaves plain CJK untouched on $platform',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: platform),
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const Scaffold(body: EmojiText('并且🈷直男1。')),
      ));
      final text = tester.widget<Text>(find.descendant(
        of: find.byType(EmojiText),
        matching: find.byType(Text),
      ));
      final spans = (text.textSpan! as TextSpan).children!.cast<TextSpan>();
      expect(spans.map((s) => s.text), ['并且', '🈷', '直男1。']);
      final isApple = platform == TargetPlatform.iOS;
      expect(
        spans[1].style?.fontFamily,
        isApple ? 'Apple Color Emoji' : appEmojiFontFamily,
      );
      expect(
        spans[1].style?.locale,
        isApple ? isNull : EmojiSafeFontStyles.androidEmojiLocale,
      );
      expect(spans[0].style, isNull);
      expect(spans[2].style, isNull);
    });
  }

  test('bundled NotoColorEmojiNew covers shadowed enclosed blocks safely',
      () async {
    final data = await rootBundle.load('assets/fonts/NotoColorEmojiNew.ttf');
    final cmap = _readFontCmap(data);
    for (final required in const [
      0x1F170, // 🅰
      0x1F171, // 🅱
      0x1F17E, // 🅾
      0x1F17F, // 🅿
      0x1F202, // 🈂
      0x1F21A, // 🈚
      0x1F232, // 🈲
      0x1F233, // 🈳
      0x1F234, // 🈴
      0x1F235, // 🈵
      0x1F236, // 🈶
      0x1F237, // 🈷
      0x1F238, // 🈸
      0x1F239, // 🈹
      0x1F23A, // 🈺
      0x1F250, // 🉐
      0x1F251, // 🉑
      0x1FA75, // 🩵
    ]) {
      expect(cmap.contains(required), isTrue,
          reason: 'Expected U+${required.toRadixString(16)} in font');
    }
    for (final forbidden in [
      0x0020, // space
      0x0023, // #
      0x002A, // *
      ...List.generate(10, (i) => 0x0030 + i), // 0..9
      0x00A9, // ©
      0x00AE, // ®
      0x2122, // ™
    ]) {
      expect(cmap.contains(forbidden), isFalse,
          reason: 'Must not map U+${forbidden.toRadixString(16)} globally');
    }
  });
}

Set<int> _readFontCmap(ByteData bytes) {
  final numTables = bytes.getUint16(4);
  int? cmapOffset;
  for (var i = 0; i < numTables; i++) {
    final recordOffset = 12 + i * 16;
    final tag = String.fromCharCodes([
      bytes.getUint8(recordOffset),
      bytes.getUint8(recordOffset + 1),
      bytes.getUint8(recordOffset + 2),
      bytes.getUint8(recordOffset + 3),
    ]);
    if (tag == 'cmap') {
      cmapOffset = bytes.getUint32(recordOffset + 8);
      break;
    }
  }
  expect(cmapOffset, isNotNull);
  final numSubtables = bytes.getUint16(cmapOffset! + 2);
  final codepoints = <int>{};
  for (var i = 0; i < numSubtables; i++) {
    final subOffset = cmapOffset + bytes.getUint32(cmapOffset + 4 + i * 8 + 4);
    final format = bytes.getUint16(subOffset);
    if (format == 12) {
      final numGroups = bytes.getUint32(subOffset + 12);
      for (var g = 0; g < numGroups; g++) {
        final groupOffset = subOffset + 16 + g * 12;
        final start = bytes.getUint32(groupOffset);
        final end = bytes.getUint32(groupOffset + 4);
        for (var cp = start; cp <= end; cp++) {
          codepoints.add(cp);
        }
      }
    }
  }
  return codepoints;
}

void _expectUnicodeRun(
  String cluster,
  String suffix,
  UnicodeTextRunKind kind,
) {
  final value = '$cluster$suffix';
  expect(classifyUnicodeCluster(cluster), kind, reason: cluster);
  expect(needsEmojiFontIsolation(cluster), isTrue, reason: cluster);
  expect(needsEmojiFontIsolation(value), isTrue, reason: value);
  expect(hasUnicodeEmoji(value), kind == UnicodeTextRunKind.colorEmoji,
      reason: value);
  expect(
      splitUnicodeTextRuns(value),
      [
        (text: cluster, kind: kind),
        (text: suffix, kind: UnicodeTextRunKind.ordinary),
      ],
      reason: value);
}

void _expectStyledSpans(
  TextSpan root,
  String value,
  List<(String, String?, List<String>?)> expected,
) {
  expect(root.toPlainText(), value);
  final spans = root.children!.cast<TextSpan>();
  expect(spans.map((span) => span.text), expected.map((run) => run.$1));
  for (final (index, span) in spans.indexed) {
    final (text, font, fallback) = expected[index];
    expect(span.style?.fontFamily, font, reason: text);
    expect(listEquals(span.style?.fontFamilyFallback, fallback), isTrue,
        reason: text);
  }
}
