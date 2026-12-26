import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/emoji/emoji_catalog.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/emoji/unicode_emoji_runs.dart';
import 'package:flutterweibo/feed/models/weibo_rich_text.dart';
import 'package:flutterweibo/text/mention_links.dart';
import 'package:flutterweibo/text/topic_links.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('compound emoji stay together and public run lists are independent', () {
    const emoji = '\u{1F469}\u200D\u{1F4BB}#\uFE0F\u20E3';
    const text = '前${emoji}后';
    splitUnicodeTextRuns(text).clear();
    expect(splitUnicodeTextRuns(text), [
      (text: '前', kind: UnicodeTextRunKind.ordinary),
      (text: emoji, kind: UnicodeTextRunKind.colorEmoji),
      (text: '后', kind: UnicodeTextRunKind.ordinary),
    ]);
    expect(splitUnicodeEmojiRuns(text)[1].isEmoji, isTrue);
    expect(needsEmojiFontIsolation(text), isTrue);
  });

  test('run cache evicts old entries and skips oversized strings', () {
    const first = 'first\u{1F600}';
    final runs = cachedUnicodeTextRuns(first);
    expect(cachedUnicodeTextRuns(first), same(runs));
    expect(() => runs.clear(), throwsUnsupportedError);
    for (var i = 0; i < 256; i++) {
      cachedUnicodeTextRuns('item$i\u{1F600}');
    }
    expect(cachedUnicodeTextRuns(first), isNot(same(runs)));
    final long = 'x' * 4096 + first;
    expect(
        cachedUnicodeTextRuns(long), isNot(same(cachedUnicodeTextRuns(long))));
  });

  test('HTML decodes once and keeps offsets after collapsed breaks', () {
    final links = <(int, int), String>{};
    expect(
        plainText(
            ' A&amp;B<br><br><br><a href="https://example.org/x">'
            ' X&amp;Y </a><script>bad</script>',
            webAnchors: links),
        'A&B\n\n X&Y');
    expect(links, {(6, 9): 'https://example.org/x'});
    expect(plainText('&amp;lt; &#35;'), '&lt; #');
    expect(plainText(' a\r\nb\n\n\nc '), 'a\nb\n\nc');
  });

  test('mention offsets use UTF-16 and reject mismatched previews', () {
    const html = '\u{1F600}<br><br><br><a href="/u/42">@甲</a>乙';
    final links = parseMentionLinks(html);
    expect(links, {'4:6': '@甲\n42'});
    expect(parseMentionLinks(html, text: 'other'), isEmpty);
    expect(segmentMentions('@甲乙', links: links, offset: -4).first.target?.uid,
        '42');
    expect(segmentMentions('x@y.com').single.target, isNull);
    expect(weiboTopicQueryFromUri(Uri.parse('https://weibo.com/k/a%2520b')),
        '#a b#');
  });

  testWidgets('mentions, topics and observed tokens keep their span boundaries',
      (tester) async {
    const observed = {'[笑]': 'https://face.t.sinajs.cn/face/a.png'};
    expect(
        EmojiCatalog.empty.segment('[未知][笑]', observed: observed).first.emoji,
        isNull);
    await tester.pumpWidget(MaterialApp(
        home: EmojiText('@甲 #话题#[笑]',
            reading: false,
            highlightReferences: true,
            observed: observed,
            emojiBuilder: (token, _, size) => SizedBox(key: ValueKey(token)))));
    final rich = tester.widget<Text>(find.descendant(
        of: find.byType(EmojiText), matching: find.byType(Text)));
    final spans = (rich.textSpan! as TextSpan).children!;
    expect(spans.whereType<TextSpan>().map((s) => s.text), ['@甲', ' ', '#话题#']);
    expect(spans.last, isA<WidgetSpan>());
    expect(find.byKey(const ValueKey('[笑]')), findsOneWidget);
  });
}
