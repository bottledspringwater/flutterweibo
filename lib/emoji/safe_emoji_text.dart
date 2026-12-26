import 'package:material_ui/material_ui.dart' hide TargetPlatform;

import 'safe_emoji_spans.dart';
import 'unicode_emoji_runs.dart';

export 'safe_emoji_spans.dart';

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
