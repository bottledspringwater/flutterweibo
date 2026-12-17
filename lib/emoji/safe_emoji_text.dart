import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart' hide TargetPlatform;

import '../ui/app_theme_data.dart' show appEmojiFontFamily;
import 'unicode_emoji_runs.dart';

class EmojiSafeFontStyles {
  const EmojiSafeFontStyles._(this._baseFontFamily, this._isApple);

  final String _baseFontFamily;
  final bool _isApple;

  TextStyle? ordinary(TextStyle? style) => style;

  TextStyle colorEmoji(TextStyle? style) =>
      (style ?? const TextStyle()).copyWith(
        fontFamily: _isApple ? 'Apple Color Emoji' : appEmojiFontFamily,
        fontFamilyFallback: _isApple ? const [] : const ['Noto Color Emoji'],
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
          UnicodeTextRunKind.ordinary => fontStyles.ordinary(style),
          UnicodeTextRunKind.colorEmoji => fontStyles.colorEmoji(style),
          UnicodeTextRunKind.isolatedSymbol => fontStyles.isolatedSymbol(style),
        },
        recognizer: recognizer,
      ),
  ];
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
          children: buildEmojiSafeTextSpans(context, data, rootStyle: style)),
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
