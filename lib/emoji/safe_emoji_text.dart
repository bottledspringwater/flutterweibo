import 'dart:math' as math;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderTransform;
import 'package:material_ui/material_ui.dart' hide TargetPlatform;

import '../ui/app_theme_data.dart' show appEmojiFontFamily;
import 'unicode_emoji_runs.dart';

class EmojiSafeFontStyles {
  const EmojiSafeFontStyles._(this._baseFontFamily, this._isApple);

  final String _baseFontFamily;
  final bool _isApple;

  bool get isApple => _isApple;

  TextStyle combiningMarks(TextStyle? style, [String? text]) {
    final hasTibetan =
        text != null && text.runes.any((cp) => cp >= 0x0F00 && cp <= 0x0FFF);
    return (style ?? const TextStyle()).copyWith(
      fontFamily: _baseFontFamily,
      fontFamilyFallback:
          _isApple ? const ['Kailasa', 'Apple Symbols'] : const ['sans-serif'],
      locale: hasTibetan ? const Locale('bo') : style?.locale,
    );
  }

  TextStyle? ordinary(TextStyle? style) => style;

  static const androidEmojiLocale =
      Locale.fromSubtags(languageCode: 'und', scriptCode: 'Zsye');

  TextStyle colorEmoji(TextStyle? style) =>
      (style ?? const TextStyle()).copyWith(
        fontFamily: _isApple ? 'Apple Color Emoji' : appEmojiFontFamily,
        fontFamilyFallback: _isApple ? const [] : const ['Noto Color Emoji'],
        locale: _isApple ? style?.locale : androidEmojiLocale,
        letterSpacing: 0,
      );

  TextStyle isolatedSymbol(TextStyle? style) =>
      (style ?? const TextStyle()).copyWith(
        fontFamily: _baseFontFamily,
        fontFamilyFallback:
            _isApple ? const ['Apple Symbols'] : const ['sans-serif'],
      );
}

EmojiSafeFontStyles resolveEmojiSafeFontStyles(
  BuildContext context, {
  TextStyle? textStyle,
}) {
  final theme = Theme.of(context);
  final isApple = theme.platform == TargetPlatform.iOS ||
      theme.platform == TargetPlatform.macOS;
  final inheritedFontFamily = textStyle?.inherit == false
      ? null
      : DefaultTextStyle.of(context).style.fontFamily;
  final baseFontFamily = textStyle?.fontFamily ??
      inheritedFontFamily ??
      theme.textTheme.bodyMedium?.fontFamily ??
      (isApple ? 'CupertinoSystemText' : 'Roboto');
  return EmojiSafeFontStyles._(baseFontFamily, isApple);
}

List<TextSpan> buildEmojiSafeTextSpans(
  BuildContext context,
  String text, {
  EmojiSafeFontStyles? styles,
  TextStyle? style,
  TextStyle? rootStyle,
  GestureRecognizer? recognizer,
}) {
  final fontStyles = styles ??
      resolveEmojiSafeFontStyles(context, textStyle: rootStyle ?? style);
  return [
    for (final run in splitUnicodeTextRuns(text))
      TextSpan(
        text: run.text,
        style: switch (run.kind) {
          UnicodeTextRunKind.combiningMarks =>
            fontStyles.combiningMarks(style, run.text),
          UnicodeTextRunKind.ordinary => fontStyles.ordinary(style),
          UnicodeTextRunKind.colorEmoji => fontStyles.colorEmoji(style),
          UnicodeTextRunKind.isolatedSymbol => fontStyles.isolatedSymbol(style),
        },
        recognizer: recognizer,
      ),
  ];
}

/// Display-only spans. Editors and selectable text need real UTF-16 offsets
/// instead of the placeholder character contributed by a WidgetSpan.
List<InlineSpan> buildEmojiSafeInlineSpans(
  BuildContext context,
  String text, {
  TextScaler? textScaler,
  EmojiSafeFontStyles? styles,
  TextStyle? style,
  TextStyle? rootStyle,
  GestureRecognizer? recognizer,
}) {
  final fontStyles = styles ??
      resolveEmojiSafeFontStyles(context, textStyle: rootStyle ?? style);
  List<TextSpan> plain(String value) => buildEmojiSafeTextSpans(context, value,
      styles: fontStyles,
      style: style,
      rootStyle: rootStyle,
      recognizer: recognizer);

  final clusters = splitUnicodeClusters(text);
  bool isMark(String c) =>
      classifyUnicodeCluster(c) == UnicodeTextRunKind.combiningMarks;
  if (!clusters.any(isMark)) return plain(text);

  final spans = <InlineSpan>[];
  final buffer = StringBuffer();
  void flush() {
    if (buffer.isEmpty) return;
    spans.addAll(plain(buffer.toString()));
    buffer.clear();
  }

  final effective = rootStyle?.merge(style) ?? style;
  var i = 0;
  while (i < clusters.length) {
    final base = clusters[i++];
    if (isMark(base)) {
      flush();
      spans.add(TextSpan(
        text: base,
        style: fontStyles.combiningMarks(style, base),
        recognizer: recognizer,
      ));
      continue;
    }
    if (i == clusters.length || !isMark(clusters[i]) || base.trim().isEmpty) {
      buffer.write(base);
      continue;
    }
    flush();
    final start = i;
    while (i < clusters.length && isMark(clusters[i])) {
      i++;
    }
    final marks = clusters.getRange(start, i).join();
    final baseStyle = switch (classifyUnicodeCluster(base)) {
      UnicodeTextRunKind.colorEmoji => fontStyles.colorEmoji(effective),
      UnicodeTextRunKind.isolatedSymbol => fontStyles.isolatedSymbol(effective),
      _ => fontStyles.ordinary(effective),
    };
    final fontSize = effective?.fontSize ??
        DefaultTextStyle.of(context).style.fontSize ??
        14.0;
    final scaler = textScaler ??
        MediaQuery.maybeTextScalerOf(context) ??
        TextScaler.noScaling;
    final factor = fontSize > 0 ? scaler.scale(fontSize) / fontSize : 1.0;
    final ornament = EmojiCombiningOrnament(
      textScaler: textScaler,
      base: base,
      marks: marks,
      baseStyle: baseStyle,
      marksStyle: fontStyles.combiningMarks(effective, marks),
      isApple: fontStyles.isApple,
      onTap: recognizer is TapGestureRecognizer ? recognizer.onTap : null,
    );
    spans.add(WidgetSpan(
      style: TextStyle(fontSize: fontSize),
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: factor == 1 || factor <= 0
          ? ornament
          : _UnscaleInline(factor, child: ornament),
    ));
  }
  flush();
  return spans;
}

// WidgetSpan scales layout and paint automatically. The ornament already
// measures its glyphs at the requested size, so undo that outer scale.
class _UnscaleInline extends SingleChildRenderObjectWidget {
  const _UnscaleInline(this.factor, {required super.child});
  final double factor;

  @override
  _RenderUnscaleInline createRenderObject(BuildContext context) =>
      _RenderUnscaleInline(factor);

  @override
  void updateRenderObject(
      BuildContext context, _RenderUnscaleInline renderObject) {
    renderObject.factor = factor;
  }
}

class _RenderUnscaleInline extends RenderTransform {
  _RenderUnscaleInline(this._factor)
      : super(transform: Matrix4.diagonal3Values(1 / _factor, 1 / _factor, 1));

  double _factor;
  set factor(double value) {
    if (value == _factor) return;
    _factor = value;
    transform = Matrix4.diagonal3Values(1 / value, 1 / value, 1);
    markNeedsLayout();
  }

  BoxConstraints _inner(BoxConstraints outer) =>
      BoxConstraints(maxWidth: outer.maxWidth * _factor);

  @override
  void performLayout() {
    child!.layout(_inner(constraints), parentUsesSize: true);
    size = constraints.constrain(child!.size / _factor);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(child!.getDryLayout(_inner(constraints)) / _factor);

  @override
  double? computeDryBaseline(
          BoxConstraints constraints, TextBaseline baseline) =>
      child!.getDryBaseline(_inner(constraints), baseline)! / _factor;

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      child!.getDistanceToActualBaseline(baseline)! / _factor;

  @override
  double computeMinIntrinsicWidth(double height) =>
      child!.getMinIntrinsicWidth(height * _factor) / _factor;
  @override
  double computeMaxIntrinsicWidth(double height) =>
      child!.getMaxIntrinsicWidth(height * _factor) / _factor;
  @override
  double computeMinIntrinsicHeight(double width) =>
      child!.getMinIntrinsicHeight(width * _factor) / _factor;
  @override
  double computeMaxIntrinsicHeight(double width) =>
      child!.getMaxIntrinsicHeight(width * _factor) / _factor;
}

class EmojiCombiningOrnament extends StatelessWidget {
  const EmojiCombiningOrnament({
    super.key,
    required this.base,
    required this.marks,
    required this.baseStyle,
    required this.marksStyle,
    required this.isApple,
    this.textScaler,
    this.onTap,
  });

  final String base;
  final String marks;
  final TextStyle? baseStyle;
  final TextStyle marksStyle;
  final bool isApple;
  final TextScaler? textScaler;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Semantics(
      container: true,
      label: '$base$marks',
      excludeSemantics: true,
      child: _EmojiCombiningOrnamentBox((
        base: base,
        marks: marks,
        baseStyle: baseStyle,
        marksStyle: marksStyle,
        isApple: isApple,
        defaultStyle: DefaultTextStyle.of(context).style,
        textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
        textScaler: textScaler ??
            MediaQuery.maybeTextScalerOf(context) ??
            TextScaler.noScaling,
      )),
    );
    return onTap == null
        ? child
        : GestureDetector(
            behavior: HitTestBehavior.opaque, onTap: onTap, child: child);
  }
}

typedef _OrnamentData = ({
  String base,
  String marks,
  TextStyle? baseStyle,
  TextStyle marksStyle,
  bool isApple,
  TextStyle defaultStyle,
  TextDirection textDirection,
  TextScaler textScaler,
});

class _EmojiCombiningOrnamentBox extends LeafRenderObjectWidget {
  const _EmojiCombiningOrnamentBox(this.data);
  final _OrnamentData data;

  @override
  _RenderEmojiCombiningOrnament createRenderObject(BuildContext context) =>
      _RenderEmojiCombiningOrnament(data);

  @override
  void updateRenderObject(
      BuildContext context, _RenderEmojiCombiningOrnament renderObject) {
    renderObject.data = data;
  }
}

class _RenderEmojiCombiningOrnament extends RenderBox {
  _RenderEmojiCombiningOrnament(this._data);
  _OrnamentData _data;
  final _base = TextPainter();
  final _marks = TextPainter();
  late double _topAscent;
  late Offset _baseOffset;
  late Offset _marksOffset;

  set data(_OrnamentData value) {
    if (_data == value) return;
    _data = value;
    markNeedsLayout();
  }

  @override
  void dispose() {
    _base.dispose();
    _marks.dispose();
    super.dispose();
  }

  TextStyle get _baseStyle => _data.defaultStyle.merge(_data.baseStyle);
  double get _em => _data.textScaler.scale(_baseStyle.fontSize ?? 14.0);
  bool get _above => isSyllabicAboveCombiningMarks(_data.marks);

  double _measure(TextPainter painter, String text, TextStyle style) {
    painter
      ..text = TextSpan(text: text, style: style)
      ..textDirection = _data.textDirection
      ..textScaler = _data.textScaler
      ..layout();
    return painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  }

  ({Size size, double ascent, double top}) _layoutBase(
      TextPainter painter, BoxConstraints constraints) {
    final ascent = _measure(painter, _data.base, _baseStyle);
    final descent = math.max(0.0, painter.height - ascent);
    final top = _above ? math.max(ascent, _em * 1.12) : ascent;
    return (
      size: constraints.constrain(Size(painter.width, top + descent)),
      ascent: ascent,
      top: top
    );
  }

  ({Size size, double ascent, double top}) _dryMetrics(
      BoxConstraints constraints) {
    final painter = TextPainter();
    try {
      return _layoutBase(painter, constraints);
    } finally {
      painter.dispose();
    }
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _dryMetrics(constraints).size;
  @override
  double computeDryBaseline(
          BoxConstraints constraints, TextBaseline baseline) =>
      _dryMetrics(constraints).top;
  @override
  double computeDistanceToActualBaseline(TextBaseline baseline) => _topAscent;
  @override
  double computeMinIntrinsicWidth(double height) =>
      _dryMetrics(const BoxConstraints()).size.width;
  @override
  double computeMaxIntrinsicWidth(double height) =>
      computeMinIntrinsicWidth(height);
  @override
  double computeMinIntrinsicHeight(double width) =>
      _dryMetrics(const BoxConstraints()).size.height;
  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  void performLayout() {
    final metrics = _layoutBase(_base, constraints);
    size = metrics.size;
    _topAscent = metrics.top;
    _baseOffset = Offset(0, _topAscent - metrics.ascent);
    final style = _data.defaultStyle.merge(_data.marksStyle).copyWith(
        height: 1,
        backgroundColor: Colors.transparent,
        decoration: TextDecoration.none);
    final ascent = _measure(_marks, _data.marks, style);
    final dx = _marks.width > 0.5
        ? (_base.width - _marks.width) / 2
        : _base.width * 0.75;
    final dy =
        _topAscent - ascent - (_data.isApple && _above ? _em * 0.10 : 0.0);
    _marksOffset = Offset(dx, dy);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    _base.paint(canvas, offset + _baseOffset);
    if (!_data.isApple && _above) {
      // Android shapes standalone Tibetan vowels with a dotted circle.
      // Only keep the upper vowel strokes, leaving the base untouched.
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(
          offset.dx - _em * 2,
          offset.dy - _em * 2,
          offset.dx + size.width + _em * 2,
          offset.dy + _topAscent - _em * 0.65));
      _marks.paint(canvas, offset + _marksOffset);
      canvas.restore();
    } else {
      _marks.paint(canvas, offset + _marksOffset);
    }
  }
}

class SafeEmojiText extends StatelessWidget {
  const SafeEmojiText(
    this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
  });

  final String data;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final Locale? locale;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    if (!needsEmojiFontIsolation(data)) {
      return Text(
        data,
        style: style,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler,
        maxLines: maxLines,
        semanticsLabel: semanticsLabel,
      );
    }
    return Text.rich(
      TextSpan(
          children: buildEmojiSafeInlineSpans(context, data,
              rootStyle: style, textScaler: textScaler)),
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel,
    );
  }
}

class SafeEmojiSelectableText extends StatelessWidget {
  const SafeEmojiSelectableText(
    this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.textScaler,
    this.maxLines,
    this.minLines,
    this.semanticsLabel,
  });

  final String data;
  final TextStyle? style;
  final StrutStyle? strutStyle;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  final TextScaler? textScaler;
  final int? maxLines;
  final int? minLines;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    if (!needsEmojiFontIsolation(data)) {
      return SelectableText(
        data,
        style: style,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: maxLines,
        minLines: minLines,
        semanticsLabel: semanticsLabel,
      );
    }
    return SelectableText.rich(
      TextSpan(
          children: buildEmojiSafeTextSpans(context, data, rootStyle: style)),
      style: style,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: maxLines,
      minLines: minLines,
      semanticsLabel: semanticsLabel,
    );
  }
}

class EmojiSafeTextEditingController extends TextEditingController {
  EmojiSafeTextEditingController({super.text});

  EmojiSafeTextEditingController.fromValue(super.value) : super.fromValue();

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (!needsEmojiFontIsolation(text)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final styles = resolveEmojiSafeFontStyles(context, textStyle: style);
    final composing = value.composing;
    if (withComposing &&
        value.isComposingRangeValid &&
        !composing.isCollapsed) {
      final clusters = splitUnicodeClusters(text);
      final rawStart = composing.start.clamp(0, text.length);
      final rawEnd = composing.end.clamp(rawStart, text.length);
      final start = _snapToClusterBoundary(clusters, rawStart, roundUp: false);
      final end = _snapToClusterBoundary(clusters, rawEnd, roundUp: true)
          .clamp(start, text.length);
      const composingStyle = TextStyle(decoration: TextDecoration.underline);
      return TextSpan(
        style: style,
        children: [
          ...buildEmojiSafeTextSpans(
            context,
            text.substring(0, start),
            styles: styles,
          ),
          ...buildEmojiSafeTextSpans(
            context,
            text.substring(start, end),
            styles: styles,
            style: composingStyle,
          ),
          ...buildEmojiSafeTextSpans(
            context,
            text.substring(end),
            styles: styles,
          ),
        ],
      );
    }

    return TextSpan(
      style: style,
      children: buildEmojiSafeTextSpans(context, text, styles: styles),
    );
  }
}

int _snapToClusterBoundary(
  List<String> clusters,
  int target, {
  required bool roundUp,
}) {
  if (target <= 0) return 0;
  var pos = 0;
  for (final cluster in clusters) {
    final next = pos + cluster.length;
    if (target == pos) return pos;
    if (target < next) return roundUp ? next : pos;
    pos = next;
  }
  return pos;
}
