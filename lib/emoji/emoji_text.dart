import '../reading/cached_image.dart';
import '../reading/reading_text_settings.dart';
import '../supertopics/supertopic_link.dart';
import '../text/mention_links.dart';
import '../text/topic_links.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'emoji_catalog.dart';
import 'emoji_catalog_store.dart';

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
  static final _topics = RegExp(r'#[^#\n]+#');
  final _recognizers = <TapGestureRecognizer>[];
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

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
    _clearRecognizers();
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
    final links = <({int start, int end, VoidCallback onTap, bool image})>[];
    if (widget.onOpenWeb != null || widget.imageLinkAction != null) {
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
          final image =
              widget.imageLinkAction?.call(text.substring(start, end), uri);
          final openWeb = widget.onOpenWeb;
          final onTap = image ?? (openWeb == null ? null : () => openWeb(uri));
          if (onTap != null) {
            links.add(
                (start: start, end: end, onTap: onTap, image: image != null));
          }
        }
      }
      links.sort((a, b) => a.start.compareTo(b.start));
    }
    List<MentionSegment> mentions(String value, int start) =>
        onOpen != null || widget.highlightReferences
            ? segmentMentions(value,
                links: widget.mentions, offset: widget.mentionOffset - start)
            : [(text: value, target: null)];
    if (!widget.highlightReferences &&
        trailing == null &&
        links.isEmpty &&
        observed.isEmpty &&
        widget.mentions.isEmpty &&
        !text.contains('[') &&
        !text.contains('→_→') &&
        !text.contains('@') &&
        !text.contains('#')) {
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
    final spans = <InlineSpan>[];
    final accent = Theme.of(context).colorScheme.primary;
    final actionStyle = TextStyle(color: accent, fontWeight: FontWeight.w500);
    var hasRich = links.isNotEmpty || trailing != null;
    TapGestureRecognizer? recognize(VoidCallback? onTap) {
      if (onTap == null) return null;
      final recognizer = TapGestureRecognizer()..onTap = onTap;
      _recognizers.add(recognizer);
      return recognizer;
    }

    String? superTopicIdFor(String topic) {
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

    void appendText(int start, int end) {
      if (start == end) return;
      for (final mention in mentions(text.substring(start, end), start)) {
        if (mention.target case final target?) {
          hasRich = true;
          TapGestureRecognizer? recognizer;
          if (onOpen != null) {
            recognizer = TapGestureRecognizer()..onTap = () => onOpen(target);
            _recognizers.add(recognizer);
          }
          spans.add(TextSpan(
              text: mention.text,
              style: TextStyle(color: accent),
              recognizer: recognizer));
        } else {
          for (final part
              in catalog.segment(mention.text, observed: observed)) {
            if (part.emoji case final emoji?) {
              hasRich = true;
              spans.add(WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: widget.emojiBuilder?.call(part.text, emoji, size) ??
                      _icon(part.text, emoji, size)));
            } else if (widget.highlightReferences || onOpenTopic != null) {
              var cursorPos = 0;
              for (final topic in _topics.allMatches(part.text)) {
                hasRich = true;
                spans.add(
                    TextSpan(text: part.text.substring(cursorPos, topic.start)));
                final topicText = topic[0]!;
                TapGestureRecognizer? recognizer;
                if (!widget.highlightReferences) {
                  final superId = superTopicIdFor(topicText);
                  if (superId != null && onOpenSuperTopic != null) {
                    recognizer = recognize(() => onOpenSuperTopic(superId));
                  } else if (onOpenTopic != null) {
                    recognizer = recognize(() => onOpenTopic(topicText));
                  }
                }
                spans.add(TextSpan(
                  text: topicText,
                  style: TextStyle(color: accent),
                  recognizer: recognizer,
                ));
                cursorPos = topic.end;
              }
              spans.add(TextSpan(text: part.text.substring(cursorPos)));
            } else {
              spans.add(TextSpan(text: part.text));
            }
          }
        }
      }
    }

    var cursor = 0;
    for (final link in links) {
      if (link.start < cursor) continue;
      appendText(cursor, link.start);
      if (link.image) {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: GestureDetector(
            onTap: link.onTap,
            excludeFromSemantics: true,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 2),
              child:
                  Icon(Icons.image_outlined, size: size * .75, color: accent),
            ),
          ),
        ));
      }
      spans.add(TextSpan(
          text: text.substring(link.start, link.end),
          style: link.image ? actionStyle : TextStyle(color: accent),
          recognizer: recognize(link.onTap)));
      cursor = link.end;
    }
    appendText(cursor, bodyEnd);
    if (trailing != null) {
      spans.add(TextSpan(
        text: text.substring(bodyEnd, trailing.end),
        style: actionStyle,
        recognizer: recognize(trailing.onTap),
      ));
      appendText(trailing.end, text.length);
    }
    if (!hasRich && _recognizers.isEmpty) {
      return Text(text,
          style: textStyle,
          strutStyle: widget.strutStyle,
          textScaler: scaler,
          maxLines: maxLines,
          overflow: overflow);
    }
    return Text.rich(
      TextSpan(children: spans),
      style: textStyle,
      strutStyle: widget.strutStyle,
      textScaler: scaler,
      maxLines: maxLines,
      overflow: overflow,
    );
  }

  Widget _icon(String token, EmojiEntry emoji, double size) {
    Widget fallback(BuildContext context, Object error, StackTrace? stack) =>
        Text(token, style: style, textScaler: TextScaler.noScaling);
    final asset = emoji.asset;
    if (asset != null) {
      return Image.asset(asset,
          width: size,
          height: size,
          fit: BoxFit.contain,
          semanticLabel: token,
          errorBuilder: fallback);
    }
    return CachedImage(emoji.url,
        width: size,
        height: size,
        fit: BoxFit.contain,
        semanticLabel: token,
        errorBuilder: fallback);
  }
}
