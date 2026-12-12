import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/ui/app_theme_data.dart';
import 'package:material_ui/material_ui.dart';

const _newEmoji = ['🩵', '🩷', '🫚', '🐦‍🔥', '🍋‍🟩', '⛓️‍💥'];

Widget _app(Widget home) => MaterialApp(
    locale: const Locale('zh'),
    theme: buildAppTheme(Brightness.light),
    supportedLocales: const [Locale('zh'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: home);

PostDetailApi _api() => PostDetailApi(getJson: (uri) async {
      Map<String, dynamic> comment(String id, String name, String text) => {
            'idstr': id,
            'text': text,
            'created_at': '5分钟前',
            'source': '来自黑龙江',
            'user': {'screen_name': name},
            if (id == '1') 'reply_count': 1,
          };
      switch (uri.path) {
        case '/statuses/show':
          return {
            'ok': 1,
            'data': {'idstr': '123', 'text': '正文', 'user': {'idstr': '42'}}
          };
        case '/comments/hotFlowChild':
          return {
            'ok': 1,
            'data': [comment('4', '楼中楼作者', '楼中楼正文')]
          };
        default:
          return {
            'ok': 1,
            'data': {
              'data': [comment('1', '评论作者', '评论正文')],
              'max': 1,
            }
          };
      }
    });

void _expectTwoLines(WidgetTester tester, String name, String body) {
  final metas = find.text('5分钟前 · 黑龙江');
  expect(metas, findsWidgets);
  final nameBox = tester.getRect(find.text(name).first);
  final bodyBox = tester.getRect(find.text(body).first);
  expect(bodyBox.top, greaterThanOrEqualTo(nameBox.bottom - 1),
      reason: 'body text sits below $name');
  // The meta line belonging to this row sits directly below the body, same left.
  final below = [
    for (final e in metas.evaluate()) tester.getRect(find.byWidget(e.widget))
  ].where((r) => r.top >= bodyBox.bottom - 1 && r.top - bodyBox.bottom < 12);
  expect(below, hasLength(1),
      reason: 'time · region sits on its own line directly below $body');
  final metaBox = below.single;
  expect((metaBox.left - nameBox.left).abs(), lessThan(1));
  expect((metaBox.left - bodyBox.left).abs(), lessThan(1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('detail comments show resolved time · region under the name',
      (tester) async {
    await tester.pumpWidget(_app(PostDetailPage(
        initial: const WeiboPost(id: '123', author: '作者', text: '正文'),
        api: _api())));
    await tester.pumpAndSettle();
    expect(find.textContaining('CopyMessage'), findsNothing);
    expect(find.textContaining('Instance of'), findsNothing);
    _expectTwoLines(tester, '评论作者', '评论正文');

    await tester.tap(find.text('查看 1 条回复'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Instance of'), findsNothing);
    _expectTwoLines(tester, '楼中楼作者', '楼中楼正文');
  });

  testWidgets('focused inline thread rows never print an Instance of CopyMessage',
      (tester) async {
    await tester.pumpWidget(_app(PostDetailPage(
        initial: const WeiboPost(id: '123', author: '作者', text: '正文'),
        api: _api(),
        focusParentCommentId: '801',
        focusCommentId: '4',
        focusParent: const DetailEntry(
            id: '801',
            uid: '802',
            author: '主评论作者',
            text: '主评论正文',
            time: '5分钟前',
            region: '黑龙江'))));
    await tester.pumpAndSettle();
    expect(find.textContaining('CopyMessage'), findsNothing);
    expect(find.textContaining('Instance of'), findsNothing);
    _expectTwoLines(tester, '主评论作者', '主评论正文');
    _expectTwoLines(tester, '楼中楼作者', '楼中楼正文');
  });

  test('formatWeiboTime is localisable copy, not a String', () {
    expect(formatWeiboTime('5分钟前'), isA<CopyMessage>());
    expect('${formatWeiboTime('5分钟前')}', contains('Instance of'));
  });

  testWidgets('new Unicode emoji survive EmojiText splitting intact',
      (tester) async {
    for (final emoji in _newEmoji) {
      final text = '我是 @YonderWise_Project 的 $emoji 担当 [微笑] 将酱 $emoji';
      await tester.pumpWidget(_app(Scaffold(
          body: EmojiText(text,
              mentions: const {'3:21': '@YonderWise_Project\n12'}))));
      final rich = tester.widgetList<RichText>(find.byType(RichText)).where(
          (w) => w.text.toPlainText().contains('YonderWise_Project'));
      final plain = rich.map((w) => w.text.toPlainText()).join();
      expect(plain, contains(emoji));
      // No lone surrogate / orphaned ZWJ or variation selector.
      for (final span in rich) {
        span.text.visitChildren((child) {
          if (child is TextSpan && child.text != null) {
            final units = child.text!.codeUnits;
            for (var i = 0; i < units.length; i++) {
              final u = units[i];
              if (u >= 0xD800 && u <= 0xDBFF) {
                expect(
                    i + 1 < units.length &&
                        units[i + 1] >= 0xDC00 &&
                        units[i + 1] <= 0xDFFF,
                    isTrue,
                    reason: 'high surrogate must be followed by a low one');
                i++;
              } else {
                expect(u >= 0xDC00 && u <= 0xDFFF, isFalse,
                    reason: 'orphaned low surrogate');
              }
            }
          }
          return true;
        });
      }
    }
  });

  testWidgets('app theme falls back to colour emoji fonts', (tester) async {
    for (final b in Brightness.values) {
      final fallback = buildAppTheme(b).textTheme.bodyMedium?.fontFamilyFallback;
      expect(fallback, contains(appEmojiFontFamily));
      expect(fallback, isNot(contains('Apple Color Emoji')));
    }
    // The bundled font asset is actually registered and loadable.
    final data = await rootBundle.load('assets/fonts/NotoColorEmojiNew.ttf');
    expect(data.lengthInBytes, greaterThan(10000));
  });
}
