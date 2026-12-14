import '../reading/cached_image.dart';
import '../reading/reading_text_settings.dart';
import '../supertopics/supertopic_link.dart';
import '../text/mention_links.dart';
import '../text/topic_links.dart';
import '../ui/app_theme_data.dart' show appEmojiFontFamily;
import 'package:flutter/foundation.dart'
    show TargetPlatform, listEquals, mapEquals;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'emoji_catalog.dart';
import 'emoji_catalog_store.dart';
import 'unicode_emoji_runs.dart';

class EmojiScope extends InheritedNotifier<EmojiCatalogStore> {
  const EmojiScope(
      {super.key, required EmojiCatalogStore store, required super.child})
      : super(notifier: store);

  static EmojiCatalogStore? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EmojiScope>()?.notifier;
}

/// The stored text still contains the exact Weibo shortcodes.
class EmojiText extends StatefulWidget {
  const EmojiText(this.text,
      {super.key,
      this.observed = const {},
      this.mentions = const {},
      this.webLinks = const {},
      this.superTopicLinks = const {},
      this.onOpenWeb,
      this.imageLinkAction,
      this.trailingAction,
      this.mentionOffset = 0,
      this.linkOffset = 0,
      this.style,
      this.maxLines,
      this.overflow,
      this.reading = true,
      this.strutStyle,
      this.highlightReferences = false,
      this.emojiBuilder});

  final String text;
  final Map<String, String> observed, mentions;
  final Map<String, String> webLinks;
  final Map<String, String> superTopicLinks;
  final ValueChanged<Uri>? onOpenWeb;
  final VoidCallback? Function(String label, Uri uri)? imageLinkAction;
  final ({int start, int end, VoidCallback? onTap})? trailingAction;
  final int mentionOffset;
  final int linkOffset;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool reading, highlightReferences;
  final StrutStyle? strutStyle;
  final Widget Function(String token, EmojiEntry emoji, double size)?
      emojiBuilder;

  @override
  State<EmojiText> createState() => _EmojiTextState();
}

class _EmojiTextState extends State<EmojiText> {
  // A hash with an emoji selector or keycap mark is part of a grapheme.
  static final _topics = RegExp(
    r'#(?![\uFE0F\u20E3])(?:[^#\n]|#(?=[\uFE0F\u20E3]))+#(?![\uFE0F\u20E3])',
  );
  final _recognizers = <TapGestureRecognizer>[];

  _ParsedLinkKey? _parsedLinkKey;
  List<_ParsedLink> _parsedLinks = const [];
  _SegmentPlanKey? _planKey;
  _SegmentPlan? _plan;

  ValueChanged<MentionTarget>? _onOpenMention;
  ValueChanged<String>? _onOpenTopic;
  ValueChanged<String>? _onOpenSuperTopic;
  VoidCallback? _onTrailingTap;
  List<({Uri uri, VoidCallback? imageTap})> _currentLinkActions = const [];

  String get text => widget.text;
  Map<String, String> get observed => widget.observed;
  TextStyle? get style => widget.style;
  bool get reading => widget.reading;
  int? get maxLines => widget.maxLines;
  TextOverflow? get overflow => widget.overflow;

  void _clearRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  void _invalidatePlan() {
    _clearRecognizers();
    _planKey = null;
    _plan = null;
    _onOpenMention = null;
    _onOpenTopic = null;
    _onOpenSuperTopic = null;
    _onTrailingTap = null;
    _currentLinkActions = const [];
  }

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  void _dispatchLinkTap(int index) {
    if (index < 0 || index >= _currentLinkActions.length) return;
    final action = _currentLinkActions[index];
    if (action.imageTap case final tap?) {
      tap();
    } else {
      widget.onOpenWeb?.call(action.uri);
    }
  }

  ({
    List<_LinkSignature> signatures,
    List<({Uri uri, VoidCallback? imageTap})> actions,
  }) _resolveLinks(int bodyEnd) {
    final openWeb = widget.onOpenWeb;
    final imageLinkAction = widget.imageLinkAction;
    if ((openWeb == null && imageLinkAction == null) ||
        widget.webLinks.isEmpty) {
      return (signatures: const [], actions: const []);
    }
    if (_parsedLinkKey?.matches(
          text: text,
          webLinks: widget.webLinks,
          linkOffset: widget.linkOffset,
          bodyEnd: bodyEnd,
        ) !=
        true) {
      final parsed = <_ParsedLink>[];
      for (final entry in widget.webLinks.entries) {
        final bounds = entry.key.split(':');
        if (bounds.length != 2) continue;
        final rawStart = int.tryParse(bounds.first);
        final rawEnd = int.tryParse(bounds.last);
        final start = rawStart == null ? null : rawStart + widget.linkOffset;
        final end = rawEnd == null ? null : rawEnd + widget.linkOffset;
        final uri = Uri.tryParse(entry.value);
        if (start != null &&
            end != null &&
            start >= 0 &&
            start < end &&
            end <= bodyEnd &&
            uri != null &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty &&
            (uri.scheme == 'https' || uri.scheme == 'http')) {
          parsed.add((
            start: start,
            end: end,
            label: text.substring(start, end),
            uri: uri,
          ));
        }
      }
      parsed.sort((a, b) => a.start.compareTo(b.start));
      _parsedLinks = parsed;
      _parsedLinkKey = _ParsedLinkKey(
        text: text,
        webLinks: _snapshotMap(widget.webLinks),
        linkOffset: widget.linkOffset,
        bodyEnd: bodyEnd,
      );
    }
    final signatures = <_LinkSignature>[];
    final actions = <({Uri uri, VoidCallback? imageTap})>[];
    for (final link in _parsedLinks) {
      final imageTap = imageLinkAction?.call(link.label, link.uri);
      if (imageTap == null && openWeb == null) continue;
      signatures
          .add((start: link.start, end: link.end, isImage: imageTap != null));
      actions.add((uri: link.uri, imageTap: imageTap));
    }
    return (signatures: signatures, actions: actions);
  }

  String? _superTopicIdFor(String topic) {
    if (widget.superTopicLinks.isEmpty) return null;
    if (widget.superTopicLinks[topic] case final id?) return id;
    final inner = topic.length >= 2 && topic.startsWith('#') && topic.endsWith('#')
        ? topic.substring(1, topic.length - 1).trim()
        : topic;
    if (widget.superTopicLinks[inner] case final id?) return id;
    if (inner.endsWith('[超话]')) {
      final name = inner.substring(0, inner.length - 4).trim();
      if (widget.superTopicLinks[name] case final id?) return id;
      if (widget.superTopicLinks['$name超话'] case final id?) return id;
    } else if (inner.endsWith('超话') && inner.length > 2) {
      final name = inner.substring(0, inner.length - 2).trim();
      if (widget.superTopicLinks[name] case final id?) return id;
      if (widget.superTopicLinks['$name[超话]'] case final id?) return id;
    }
    return null;
  }

  _SegmentPlan _ensurePlan({
    required EmojiCatalog catalog,
    required ({int start, int end, VoidCallback? onTap})? trailing,
    required int bodyEnd,
    required bool hasMentionHandler,
    required bool hasTopicHandler,
    required bool hasSuperTopicHandler,
    required List<_LinkSignature> signatures,
  }) {
    final trailingStart = trailing?.start;
    final trailingEnd = trailing?.end;
    final hasTrailingTap = trailing?.onTap != null;
    if (_plan != null &&
        _planKey?.matches(
              text: text,
              observed: observed,
              mentions: widget.mentions,
              superTopicLinks: widget.superTopicLinks,
              catalog: catalog,
              mentionOffset: widget.mentionOffset,
              trailingStart: trailingStart,
              trailingEnd: trailingEnd,
              hasTrailingTap: hasTrailingTap,
              highlightReferences: widget.highlightReferences,
              reading: widget.reading,
              hasMentionHandler: hasMentionHandler,
              hasTopicHandler: hasTopicHandler,
              hasSuperTopicHandler: hasSuperTopicHandler,
              signatures: signatures,
            ) ==
            true) {
      return _plan!;
    }

    _clearRecognizers();
    TapGestureRecognizer? recognize(VoidCallback? onTap) {
      if (onTap == null) return null;
      final recognizer = TapGestureRecognizer()..onTap = onTap;
      _recognizers.add(recognizer);
      return recognizer;
    }

    final segments = <_TextSegment>[];
    var hasRich = signatures.isNotEmpty || trailing != null;

    List<MentionSegment> segmentMentionsFor(String value, int start) =>
        hasMentionHandler || widget.highlightReferences
            ? segmentMentions(value,
                links: widget.mentions, offset: widget.mentionOffset - start)
            : [(text: value, target: null)];

    void appendText(int start, int end) {
      if (start == end) return;
      for (final mention in segmentMentionsFor(text.substring(start, end), start)) {
        if (mention.target case final target?) {
          hasRich = true;
          final recognizer = hasMentionHandler
              ? recognize(() => _onOpenMention?.call(target))
              : null;
          segments.add(_MentionSegment(mention.text, recognizer));
        } else {
          for (final part
              in catalog.segment(mention.text, observed: observed)) {
            if (part.emoji case final emoji?) {
              hasRich = true;
              segments.add(_EmojiSegment(part.text, emoji));
            } else if (widget.highlightReferences ||
                hasTopicHandler ||
                hasSuperTopicHandler) {
              var cursorPos = 0;
              for (final topic in _topics.allMatches(part.text)) {
                final topicText = topic[0]!;
                TapGestureRecognizer? recognizer;
                if (!widget.highlightReferences) {
                  final superId = _superTopicIdFor(topicText);
                  if (superId != null && hasSuperTopicHandler) {
                    recognizer =
                        recognize(() => _onOpenSuperTopic?.call(superId));
                  } else if (hasTopicHandler) {
                    recognizer =
                        recognize(() => _onOpenTopic?.call(topicText));
                  }
                }
                final highlighted =
                    widget.highlightReferences || recognizer != null;
                if (!highlighted) continue;
                hasRich = true;
                if (topic.start > cursorPos) {
                  segments.add(_PlainSegment(
                      part.text.substring(cursorPos, topic.start)));
                }
                segments.add(_TopicSegment(topicText, recognizer));
                cursorPos = topic.end;
              }
              if (cursorPos < part.text.length) {
                segments.add(_PlainSegment(part.text.substring(cursorPos)));
              }
            } else if (part.text.isNotEmpty) {
              segments.add(_PlainSegment(part.text));
            }
          }
        }
      }
    }

    var cursor = 0;
    for (var i = 0; i < signatures.length; i++) {
      final link = signatures[i];
      if (link.start < cursor) continue;
      appendText(cursor, link.start);
      hasRich = true;
      segments.add(_LinkSegment(
        text.substring(link.start, link.end),
        tapIndex: i,
        isImage: link.isImage,
        recognizer: recognize(() => _dispatchLinkTap(i))!,
      ));
      cursor = link.end;
    }
    appendText(cursor, bodyEnd);
    if (trailing != null) {
      hasRich = true;
      segments.add(_TrailingSegment(
        text.substring(bodyEnd, trailing.end),
        hasTrailingTap ? recognize(() => _onTrailingTap?.call()) : null,
      ));
      appendText(trailing.end, text.length);
    }

    final plan = _SegmentPlan(
      hasRich: hasRich || _recognizers.isNotEmpty,
      segments: List.unmodifiable(segments),
    );
    _plan = plan;
    _planKey = _SegmentPlanKey(
      text: text,
      observed: _snapshotMap(observed),
      mentions: _snapshotMap(widget.mentions),
      superTopicLinks: _snapshotMap(widget.superTopicLinks),
      catalog: catalog,
      mentionOffset: widget.mentionOffset,
      trailingStart: trailingStart,
      trailingEnd: trailingEnd,
      hasTrailingTap: hasTrailingTap,
      highlightReferences: widget.highlightReferences,
      reading: widget.reading,
      hasMentionHandler: hasMentionHandler,
      hasTopicHandler: hasTopicHandler,
      hasSuperTopicHandler: hasSuperTopicHandler,
      signatures: List.unmodifiable(signatures),
    );
    return plan;
  }

  List<InlineSpan> _buildSpans(
    BuildContext context,
    _SegmentPlan plan,
    Color accent,
    double size, {
    required bool hasEmoji,
    required TextStyle? textStyle,
  }) {
    final linkStyle = TextStyle(color: accent);
    final actionStyle = TextStyle(color: accent, fontWeight: FontWeight.w500);
    final spans = <InlineSpan>[];
    String? baseFontFamily;
    TextStyle? emojiStyle;
    if (hasEmoji) {
      final theme = Theme.of(context);
      final isApple = theme.platform == TargetPlatform.iOS ||
          theme.platform == TargetPlatform.macOS;
      final inheritedFontFamily = textStyle?.inherit == false
          ? null
          : DefaultTextStyle.of(context).style.fontFamily;
      baseFontFamily = textStyle?.fontFamily ??
          inheritedFontFamily ??
          theme.textTheme.bodyMedium?.fontFamily ??
          (isApple ? 'CupertinoSystemText' : 'Roboto');
      emojiStyle = isApple
          ? const TextStyle(fontFamily: 'Apple Color Emoji')
          : const TextStyle(
              fontFamily: appEmojiFontFamily,
              fontFamilyFallback: ['Noto Color Emoji'],
            );
    }

    void addStyledText(String text,
        {TextStyle? style, GestureRecognizer? recognizer}) {
      if (!hasEmoji) {
        spans.add(TextSpan(text: text, style: style, recognizer: recognizer));
        return;
      }

      // Separate font families keep SkParagraph's emoji fallback from being
      // reused for ordinary characters such as spaces, digits and keycap bases.
      final runStyle = style ?? const TextStyle();
      final ordinaryStyle = runStyle.copyWith(fontFamily: baseFontFamily);
      final colorEmojiStyle = runStyle.merge(emojiStyle);
      for (final run in splitUnicodeEmojiRuns(text)) {
        spans.add(TextSpan(
          text: run.text,
          style: run.isEmoji ? colorEmojiStyle : ordinaryStyle,
          recognizer: recognizer,
        ));
      }
    }

    for (final segment in plan.segments) {
      switch (segment) {
        case _PlainSegment(:final text):
          addStyledText(text);
        case _MentionSegment(:final text, :final recognizer):
          addStyledText(text, style: linkStyle, recognizer: recognizer);
        case _EmojiSegment(:final token, :final emoji):
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: widget.emojiBuilder?.call(token, emoji, size) ??
                _icon(context, token, emoji, size),
          ));
        case _TopicSegment(:final text, :final recognizer):
          addStyledText(text, style: linkStyle, recognizer: recognizer);
        case _LinkSegment(
            :final text,
            :final tapIndex,
            :final isImage,
            :final recognizer
          ):
          if (isImage) {
            spans.add(WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: GestureDetector(
                onTap: () => _dispatchLinkTap(tapIndex),
                excludeFromSemantics: true,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 2),
                  child: Icon(Icons.image_outlined,
                      size: size * .75, color: accent),
                ),
              ),
            ));
          }
          addStyledText(
            text,
            style: isImage ? actionStyle : linkStyle,
            recognizer: recognizer,
          );
        case _TrailingSegment(:final text, :final recognizer):
          addStyledText(text, style: actionStyle, recognizer: recognizer);
      }
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final hasEmoji = hasUnicodeEmoji(text);
    final settings = reading ? ReadingTextScope.of(context) : null;
    final scaler = settings?.value.scaler;
    final textStyle = settings == null
        ? style
        : (style ?? const TextStyle()).copyWith(height: 1.5);
    final store = EmojiScope.of(context);
    final catalog = store?.catalog ?? EmojiCatalog.empty;
    if (store != null &&
        observed.keys.any((token) => !catalog.entries.containsKey(token))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) store.observe(observed);
      });
    }
    final onOpen =
        widget.highlightReferences ? null : MentionLinkScope.of(context);
    final onOpenTopic = widget.highlightReferences || !widget.reading
        ? null
        : TopicLinkScope.maybeOf(context);
    final onOpenSuperTopic = widget.highlightReferences || !widget.reading
        ? null
        : SuperTopicLinkScope.maybeOf(context);
    final trailing = widget.trailingAction;
    final bodyEnd = trailing?.start ?? text.length;
    final resolvedLinks = _resolveLinks(bodyEnd);

    if (!hasEmoji &&
        !widget.highlightReferences &&
        trailing == null &&
        resolvedLinks.signatures.isEmpty &&
        observed.isEmpty &&
        widget.mentions.isEmpty &&
        !text.contains('[') &&
        !text.contains('→_→') &&
        !text.contains('@') &&
        !text.contains('#')) {
      _invalidatePlan();
      return Text(text,
          style: textStyle,
          strutStyle: widget.strutStyle,
          textScaler: scaler,
          maxLines: maxLines,
          overflow: overflow);
    }

    _onOpenMention = onOpen;
    _onOpenTopic = onOpenTopic;
    _onOpenSuperTopic = onOpenSuperTopic;
    _onTrailingTap = trailing?.onTap;
    _currentLinkActions = resolvedLinks.actions;

    final plan = _ensurePlan(
      catalog: catalog,
      trailing: trailing,
      bodyEnd: bodyEnd,
      hasMentionHandler: onOpen != null,
      hasTopicHandler: onOpenTopic != null,
      hasSuperTopicHandler: onOpenSuperTopic != null,
      signatures: resolvedLinks.signatures,
    );
    if (!hasEmoji && !plan.hasRich) {
      return Text(text,
          style: textStyle,
          strutStyle: widget.strutStyle,
          textScaler: scaler,
          maxLines: maxLines,
          overflow: overflow);
    }

    final size =
        (style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 14) *
            1.25;
    final accent = Theme.of(context).colorScheme.primary;
    return Text.rich(
      TextSpan(
        children: _buildSpans(context, plan, accent, size,
            hasEmoji: hasEmoji, textStyle: textStyle),
      ),
      style: textStyle,
      strutStyle: widget.strutStyle,
      textScaler: scaler,
      maxLines: maxLines,
      overflow: overflow,
    );
  }

  Widget _icon(
      BuildContext context, String token, EmojiEntry emoji, double size) {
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
}

Map<String, String> _snapshotMap(Map<String, String> source) =>
    source.isEmpty ? const {} : Map<String, String>.unmodifiable(source);

typedef _ParsedLink = ({int start, int end, String label, Uri uri});
typedef _LinkSignature = ({int start, int end, bool isImage});

class _ParsedLinkKey {
  const _ParsedLinkKey({
    required this.text,
    required this.webLinks,
    required this.linkOffset,
    required this.bodyEnd,
  });

  final String text;
  final Map<String, String> webLinks;
  final int linkOffset;
  final int bodyEnd;

  bool matches({
    required String text,
    required Map<String, String> webLinks,
    required int linkOffset,
    required int bodyEnd,
  }) =>
      this.text == text &&
      this.linkOffset == linkOffset &&
      this.bodyEnd == bodyEnd &&
      mapEquals(this.webLinks, webLinks);
}

class _SegmentPlanKey {
  const _SegmentPlanKey({
    required this.text,
    required this.observed,
    required this.mentions,
    required this.superTopicLinks,
    required this.catalog,
    required this.mentionOffset,
    required this.trailingStart,
    required this.trailingEnd,
    required this.hasTrailingTap,
    required this.highlightReferences,
    required this.reading,
    required this.hasMentionHandler,
    required this.hasTopicHandler,
    required this.hasSuperTopicHandler,
    required this.signatures,
  });

  final String text;
  final Map<String, String> observed;
  final Map<String, String> mentions;
  final Map<String, String> superTopicLinks;
  final EmojiCatalog catalog;
  final int mentionOffset;
  final int? trailingStart;
  final int? trailingEnd;
  final bool hasTrailingTap;
  final bool highlightReferences;
  final bool reading;
  final bool hasMentionHandler;
  final bool hasTopicHandler;
  final bool hasSuperTopicHandler;
  final List<_LinkSignature> signatures;

  bool matches({
    required String text,
    required Map<String, String> observed,
    required Map<String, String> mentions,
    required Map<String, String> superTopicLinks,
    required EmojiCatalog catalog,
    required int mentionOffset,
    required int? trailingStart,
    required int? trailingEnd,
    required bool hasTrailingTap,
    required bool highlightReferences,
    required bool reading,
    required bool hasMentionHandler,
    required bool hasTopicHandler,
    required bool hasSuperTopicHandler,
    required List<_LinkSignature> signatures,
  }) =>
      this.text == text &&
      identical(this.catalog, catalog) &&
      this.mentionOffset == mentionOffset &&
      this.trailingStart == trailingStart &&
      this.trailingEnd == trailingEnd &&
      this.hasTrailingTap == hasTrailingTap &&
      this.highlightReferences == highlightReferences &&
      this.reading == reading &&
      this.hasMentionHandler == hasMentionHandler &&
      this.hasTopicHandler == hasTopicHandler &&
      this.hasSuperTopicHandler == hasSuperTopicHandler &&
      mapEquals(this.observed, observed) &&
      mapEquals(this.mentions, mentions) &&
      mapEquals(this.superTopicLinks, superTopicLinks) &&
      listEquals(this.signatures, signatures);
}

class _SegmentPlan {
  const _SegmentPlan({required this.hasRich, required this.segments});

  final bool hasRich;
  final List<_TextSegment> segments;
}

sealed class _TextSegment {
  const _TextSegment();
}

final class _PlainSegment extends _TextSegment {
  const _PlainSegment(this.text);
  final String text;
}

final class _MentionSegment extends _TextSegment {
  const _MentionSegment(this.text, this.recognizer);
  final String text;
  final TapGestureRecognizer? recognizer;
}

final class _EmojiSegment extends _TextSegment {
  const _EmojiSegment(this.token, this.emoji);
  final String token;
  final EmojiEntry emoji;
}

final class _TopicSegment extends _TextSegment {
  const _TopicSegment(this.text, this.recognizer);
  final String text;
  final TapGestureRecognizer? recognizer;
}

final class _LinkSegment extends _TextSegment {
  const _LinkSegment(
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

final class _TrailingSegment extends _TextSegment {
  const _TrailingSegment(this.text, this.recognizer);
  final String text;
  final TapGestureRecognizer? recognizer;
}
