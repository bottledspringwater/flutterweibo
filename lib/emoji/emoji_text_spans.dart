import 'package:flutter/gestures.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:material_ui/material_ui.dart';

import 'emoji_catalog.dart';
import 'safe_emoji_text.dart';

class InlineSegmentPlan {
  const InlineSegmentPlan({required this.hasRich, required this.segments});

  final bool hasRich;
  final List<InlineTextSegment> segments;
}

sealed class InlineTextSegment {
  const InlineTextSegment();
}

final class InlinePlainSegment extends InlineTextSegment {
  const InlinePlainSegment(this.text);
  final String text;
}

final class InlineMentionSegment extends InlineTextSegment {
  const InlineMentionSegment(this.text, this.recognizer);
  final String text;
  final TapGestureRecognizer? recognizer;
}

final class InlineEmojiSegment extends InlineTextSegment {
  const InlineEmojiSegment(this.token, this.emoji);
  final String token;
  final EmojiEntry emoji;
}

final class InlineTopicSegment extends InlineTextSegment {
  const InlineTopicSegment(this.text, this.recognizer);
  final String text;
  final TapGestureRecognizer? recognizer;
}

final class InlineLinkSegment extends InlineTextSegment {
  const InlineLinkSegment(
    this.text, {
    required this.tapIndex,
    required this.isImage,
    required this.recognizer,
  });
  final String text;
  final int tapIndex;
  final bool isImage;
  final TapGestureRecognizer recognizer;
}

final class InlineTrailingSegment extends InlineTextSegment {
  const InlineTrailingSegment(this.text, this.recognizer);
  final String text;
  final TapGestureRecognizer? recognizer;
}

List<InlineSpan> buildEmojiTextSpans(
  BuildContext context,
  InlineSegmentPlan plan,
  Color accent,
  double size, {
  required Widget Function(String, EmojiEntry, double)? emojiBuilder,
  required TextStyle? fallbackStyle,
  required void Function(int) dispatchLinkTap,
  required TextScaler? textScaler,
  required bool needsIsolation,
  required TextStyle? textStyle,
}) {
  final linkStyle = TextStyle(color: accent);
  final actionStyle = TextStyle(color: accent, fontWeight: FontWeight.w500);
  final spans = <InlineSpan>[];
  final fontStyles = needsIsolation
      ? resolveEmojiSafeFontStyles(context, textStyle: textStyle)
      : null;

  void addStyledText(String text,
      {TextStyle? style, GestureRecognizer? recognizer}) {
    if (fontStyles == null) {
      spans.add(TextSpan(text: text, style: style, recognizer: recognizer));
      return;
    }

    spans.addAll(buildEmojiSafeInlineSpans(
      context,
      text,
      styles: fontStyles,
      rootStyle: textStyle,
      textScaler: textScaler,
      style: style,
      recognizer: recognizer,
    ));
  }

  for (final segment in plan.segments) {
    switch (segment) {
      case InlinePlainSegment(:final text):
        addStyledText(text);
      case InlineMentionSegment(:final text, :final recognizer):
        addStyledText(text, style: linkStyle, recognizer: recognizer);
      case InlineEmojiSegment(:final token, :final emoji):
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: emojiBuilder?.call(token, emoji, size) ??
              _icon(context, token, emoji, size, fallbackStyle),
        ));
      case InlineTopicSegment(:final text, :final recognizer):
        addStyledText(text, style: linkStyle, recognizer: recognizer);
      case InlineLinkSegment(
          :final text,
          :final tapIndex,
          :final isImage,
          :final recognizer
        ):
        if (isImage) {
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: GestureDetector(
              onTap: () => dispatchLinkTap(tapIndex),
              excludeFromSemantics: true,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 2),
                child:
                    Icon(Icons.image_outlined, size: size * .75, color: accent),
              ),
            ),
          ));
        }
        addStyledText(
          text,
          style: isImage ? actionStyle : linkStyle,
          recognizer: recognizer,
        );
      case InlineTrailingSegment(:final text, :final recognizer):
        addStyledText(text, style: actionStyle, recognizer: recognizer);
    }
  }
  return spans;
}

Widget _icon(BuildContext context, String token, EmojiEntry emoji, double size,
    TextStyle? style) {
  final emojiCacheWidth =
      (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(24, 128);
  Widget fallback(BuildContext context, Object error, StackTrace? stack) =>
      Text(token, style: style, textScaler: TextScaler.noScaling);
  final asset = emoji.asset;
  if (asset != null) {
    return Image.asset(asset,
        width: size,
        height: size,
        cacheWidth: emojiCacheWidth,
        fit: BoxFit.contain,
        semanticLabel: token,
        errorBuilder: fallback);
  }
  return CachedImage(emoji.url,
      width: size,
      height: size,
      cacheWidth: emojiCacheWidth,
      thumbnail: true,
      fit: BoxFit.contain,
      semanticLabel: token,
      errorBuilder: fallback);
}
