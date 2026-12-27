import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTextMagnifier;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/keyword_filters.dart';
import 'package:flutterweibo/navigation/tab_swipe_pages.dart';
import 'package:flutterweibo/ui/smooth_text_selection.dart';
import 'package:material_ui/material_ui.dart';

Widget _emoji(String token, Object entry, double size) =>
    SizedBox.square(key: ValueKey(token), dimension: size);

const sample = EmojiText('长按字段选择的时候[思考]手感非常丝滑',
    observed: {'[思考]': 'https://h5.sinaimg.cn/m/emoticon/icon/default/new.png'},
    emojiBuilder: _emoji,
    style: TextStyle(fontSize: 20));

Widget host(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

Offset at(WidgetTester tester, int index, [int row = 0]) {
  final paragraph = tester.renderObject<RenderParagraph>(find
      .descendant(
          of: find.byType(SelectionArea).at(row),
          matching: find.byType(RichText))
      .first);
  final box = paragraph
      .getBoxesForSelection(
          TextSelection(baseOffset: index, extentOffset: index + 1))
      .first
      .toRect();
  return paragraph.localToGlobal(Offset(box.left + 2, box.center.dy));
}

Future<TestGesture> hold(WidgetTester tester, Offset position) async {
  final finger = await tester.startGesture(position);
  await tester.pump(kLongPressTimeout);
  await tester.pump(const Duration(milliseconds: 100));
  return finger;
}

SmoothSelectionContainerDelegate delegate(WidgetTester tester, [int row = 0]) =>
    tester
        .widget<SmoothSelectionScope>(find.byType(SmoothSelectionScope).at(row))
        .delegate;
String selected(WidgetTester tester, [int row = 0]) =>
    delegate(tester, row).getSelectedContent()?.plainText ?? '';

void main() {
  final active = ActiveTextSelectionTracker.hasActiveSelection;
  const platforms =
      TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});
  tearDown(ActiveTextSelectionTracker.resetForTest);
  testWidgets('loupe during hold and drag, toolbar on release', (tester) async {
    await tester.pumpWidget(host(const FilterableSelection(child: sample)));
    final finger = await hold(tester, at(tester, 2));
    final loupe = find.byType(defaultTargetPlatform == TargetPlatform.iOS
        ? CupertinoTextMagnifier
        : TextMagnifier);
    expect(loupe, findsOneWidget);
    await finger.moveBy(const Offset(60, 0));
    expect(loupe, findsOneWidget);
    await finger.up();
    await tester.pumpAndSettle();
    expect(loupe, findsNothing);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
  }, variant: platforms);
  for (final forward in [true, false]) {
    testWidgets('character precision with inline emoji, forward=$forward',
        (tester) async {
      await tester.pumpWidget(host(const FilterableSelection(child: sample)));
      expect(find.byKey(const ValueKey('[思考]')), findsOneWidget);
      final finger = await hold(tester, at(tester, forward ? 2 : 5));
      final word = selected(tester);
      expect(word, isNotEmpty);
      await finger.moveBy(const Offset(3, 0));
      expect(selected(tester), word);
      await finger.moveTo(at(tester, forward ? 6 : 2));
      await tester.pump();
      expect(selected(tester), '字段选择');
      if (forward) {
        await finger.moveTo(at(tester, 11));
        expect(selected(tester), endsWith('手'));
        await finger.moveTo(at(tester, 12));
        expect(selected(tester), endsWith('手感'));
      }
      await finger.up();
      await tester.pumpAndSettle();
    }, variant: platforms);
  }
  testWidgets('selected text never opens the reply composer', (tester) async {
    int taps = 0;
    void reply() => taps++;
    await tester.pumpWidget(host(InkWell(
        onTap: reply,
        child: FilterableSelection(
            onTap: reply,
            child: const Text('评论正文内容', style: TextStyle(fontSize: 30))))));
    await tester.tapAt(at(tester, 0));
    await tester.pumpAndSettle();
    expect(taps, 1);
    final press = await hold(tester, at(tester, 0));
    await press.moveTo(at(tester, 3));
    await press.up();
    await tester.pumpAndSettle();
    expect(active.value, isTrue);
    expect(taps, 1);
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await tester.tapAt(at(tester, 1) + const Offset(12, 0));
      await tester.pumpAndSettle();
      expect(active.value, isTrue);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    }
    await tester.tapAt(at(tester, 5));
    await tester.pumpAndSettle();
    expect(active.value, isFalse);
    expect(taps, 1);
  }, variant: platforms);

  testWidgets('only one owner, outside dismissal and tab swipe lock',
      (tester) async {
    final progress = ValueNotifier<double?>(null);
    addTearDown(progress.dispose);
    int tab = 0;
    await tester.pumpWidget(host(TabSwipeDetector<int>(
        tabs: const [0, 1],
        selected: 0,
        onSelected: (v) => tab = v,
        enabled: true,
        progress: progress,
        child: const SizedBox.expand(
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          FilterableSelection(child: Text('第一条评论')),
          SizedBox(height: 120),
          FilterableSelection(child: Text('第二条评论')),
        ])))));
    await tester.longPressAt(at(tester, 0));
    await tester.pumpAndSettle();
    expect(selected(tester), isNotEmpty);
    final finger = await hold(tester, at(tester, 0, 1));
    expect(selected(tester), isEmpty);
    expect(selected(tester, 1), isNotEmpty);
    await finger.up();
    await tester.pumpAndSettle();
    expect(active.value, isTrue);
    Future<void> swipe() async {
      await tester.dragFrom(const Offset(640, 510), const Offset(-350, 0));
      await tester.pumpAndSettle();
    }

    await swipe();
    expect(tab, 0);
    expect(active.value, isFalse);
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    await swipe();
    expect(tab, 1);
  }, variant: platforms);

  testWidgets('pager locks while held and releases on disposal',
      (tester) async {
    await tester.pumpWidget(host(SwipeableTabPages<int>(
        tabs: const [0, 1],
        selected: 0,
        swipeEnabled: true,
        onSelected: (_) {},
        pageBuilder: (_, tab) =>
            const Center(child: FilterableSelection(child: sample)))));
    final finger = await hold(tester, at(tester, 2));
    expect(tester.widget<PageView>(find.byType(PageView)).physics,
        isA<NeverScrollableScrollPhysics>());
    await finger.cancel();
    await tester.pumpAndSettle();
    expect(find.byType(TextMagnifier), findsNothing);
    expect(find.byType(CupertinoTextMagnifier), findsNothing);
    await tester.pumpWidget(const SizedBox());
    expect(active.value, isFalse);
  }, variant: platforms);

  testWidgets('accessible navigation suppresses the loupe but keeps selection',
      (tester) async {
    await tester.pumpWidget(host(const MediaQuery(
        data: MediaQueryData(accessibleNavigation: true),
        child: FilterableSelection(child: sample))));
    final finger = await hold(tester, at(tester, 2));
    expect(active.value, isTrue);
    expect(find.byType(TextMagnifier), findsNothing);
    expect(find.byType(CupertinoTextMagnifier), findsNothing);
    await finger.up();
    await tester.pumpAndSettle();
  }, variant: platforms);

  for (final translate in [true, false]) {
    testWidgets(
        '${translate ? "translate" : "filter"} uses the updated end handle position',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final filters = KeywordFilters();
      addTearDown(filters.dispose);
      await filters.initialize();
      const channel = MethodChannel('weibo/translation');
      final messenger = tester.binding.defaultBinaryMessenger;
      Object? translated;
      messenger.setMockMethodCallHandler(channel, (call) async {
        translated = call.arguments;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final area = FilterableSelection(
          enableTranslation: translate,
          child:
              const Text('alpha beta gamma', style: TextStyle(fontSize: 20)));
      await tester.pumpWidget(host(translate
          ? area
          : KeywordFilterScope(filters: filters, child: area)));
      await tester.longPressAt(at(tester, 2));
      await tester.pumpAndSettle();
      expect(selected(tester), 'alpha');
      final d = delegate(tester);
      final end = MatrixUtils.transformPoint(
          d.getTransformTo(null), d.value.endSelectionPoint!.localPosition);
      final finger = await tester.startGesture(end + const Offset(2, 4));
      await finger.moveBy(const Offset(24, 0));
      await tester.pump();
      await finger.moveBy(const Offset(60, 0));
      await finger.up();
      await tester.pumpAndSettle();
      final extended = selected(tester);
      expect(extended, startsWith('alpha b'));
      await tester
          .tap(find.text(translate ? 'Translate' : 'Filter selected text'));
      await tester.pumpAndSettle();
      if (translate) {
        expect(translated, extended.trim());
      } else {
        expect(filters.value, [extended.trim()]);
      }
    }, variant: platforms);
  }
}
