import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../emoji/emoji_text.dart';
import '../../l10n/ui_text.dart';
import '../../text/text_offsets.dart';
import '../feed_data.dart';
import '../models/weibo_rich_text.dart' show inlineVideoFid;
import '../post_embed_cards.dart';
import 'inline_image_link.dart';

final _fullTextSuffix = RegExp(r'(?:查看|展开)?全文$');
final _fullTextBoundary = RegExp(r'[.。…\s]$');

final _trailingInvisible = RegExp(r'[\s\u200B-\u200D\u2060\uFEFF]+$');
String _trimEndInvisible(String s) => s.replaceFirst(_trailingInvisible, '');

final _protectedTokens = [
  RegExp(r'\[[^\[\]\s]{1,16}\]'),
  RegExp(r'#[^#\n]{1,80}#'),
  RegExp(r'@[\p{L}\p{N}_\-·]+', unicode: true),
];

int _previewEnd(WeiboPost post) {
  final text = post.text;
  final spans = [
    ...post.shortLinks.keys.map(parseTextLinkRange).nonNulls,
    for (final pattern in _protectedTokens)
      for (final match in pattern.allMatches(text)) (match.start, match.end),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  // Track safe UTF-16 boundaries even when a link overlaps another token.
  var offset = 0, count = 0, breaks = 0, lineLimit = 6;
  var next = 0, protectedUntil = 0, safe = 0;
  for (final character in text.characters) {
    if (character.contains('\n')) {
      breaks++;
      if (breaks == 6 && count < 40) lineLimit = 8;
    }
    if ((count >= 140 || breaks >= lineLimit) && safe > 0) return safe;
    offset += character.length;
    count++;
    while (next < spans.length && spans[next].$1 < offset) {
      final (start, end) = spans[next++];
      if (start >= 0 && end <= text.length && end > protectedUntil) {
        protectedUntil = end;
      }
    }
    if (offset >= protectedUntil) safe = offset;
  }
  return safe;
}

RegExpMatch? _fullTextMarker(WeiboPost post) {
  final trimmed = _trimEndInvisible(post.text);
  final match = _fullTextSuffix.firstMatch(trimmed);
  if (match == null ||
      post.isLongText ||
      match.start == 0 ||
      match[0] != '全文' ||
      _fullTextBoundary.hasMatch(trimmed.substring(0, match.start))) {
    return match;
  }
  return null;
}

Uri _withVideoOwner(WeiboPost post, Uri uri) {
  final fid = inlineVideoFid(uri);
  if (fid == null || uri.queryParameters.containsKey('mid')) return uri;
  for (final owner in [post, post.retweet].whereType<WeiboPost>()) {
    if (owner.id.isEmpty) continue;
    for (final video in owner.videos) {
      final page = Uri.tryParse('${video.pageUrl}');
      if (video.objectId == fid ||
          (page != null && inlineVideoFid(page) == fid)) {
        return uri.replace(
            queryParameters: {...uri.queryParameters, 'mid': owner.id});
      }
    }
  }
  return uri;
}

class PostBodyText extends StatefulWidget {
  const PostBodyText({
    super.key,
    required this.post,
    this.style,
    this.onOpen,
    this.showFullTextLink = false,
  });

  final bool showFullTextLink;

  final WeiboPost post;
  final TextStyle? style;
  final VoidCallback? onOpen;

  @override
  State<PostBodyText> createState() => _PostBodyTextState();
}

class _PostBodyTextState extends State<PostBodyText> {
  bool _resolvingImage = false;

  Future<void> _openImage(Uri uri) async {
    if (_resolvingImage) return;
    final postId = widget.post.id;
    _resolvingImage = true;
    try {
      await openInlineImageLink(
        context,
        uri,
        stillActive: () => widget.post.id == postId,
      );
    } finally {
      _resolvingImage = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    var webLinks = post.shortLinks;
    final marker = _fullTextMarker(post);
    var displayText = post.text;
    ({int start, int end, VoidCallback? onTap})? trailing;
    if (marker != null) {
      displayText = _trimEndInvisible(post.text);
      trailing = (start: marker.start, end: marker.end, onTap: widget.onOpen);
    } else if (widget.showFullTextLink) {
      final cleaned = _trimEndInvisible(post.text);
      final collapsed = !post.isLongText &&
          (cleaned.characters.length > 180 ||
              '\n'.allMatches(cleaned).length >= 7);
      if (post.isLongText || collapsed) {
        final base = collapsed
            ? _trimEndInvisible(post.text.substring(0, _previewEnd(post)))
            : cleaned;
        if (collapsed && webLinks.isNotEmpty) {
          webLinks = {
            for (final entry in webLinks.entries)
              if (parseTextLinkRange(entry.key) case final range?
                  when range.$2 <= base.length)
                entry.key: entry.value,
          };
        }
        final label = ui(context, Copy.viewFullText);
        final hasEllipsis = base.endsWith('…') || base.endsWith('...');
        final isZh =
            Localizations.maybeLocaleOf(context)?.languageCode == 'zh' ||
                label == '查看全文';
        final prefix = base.isEmpty
            ? ''
            : hasEllipsis
                ? (isZh ? '' : ' ')
                : (isZh ? '……' : '… ');
        displayText = '$base$prefix$label';
        trailing = (
          start: base.length + prefix.length,
          end: displayText.length,
          onTap: widget.onOpen
        );
      }
    }
    final embed = webLinks.isEmpty ? null : PostEmbedScope.of(context);
    return EmojiText(
      displayText,
      observed: post.emojiImages,
      mentions: post.mentionLinks,
      webLinks: webLinks,
      superTopicLinks: post.superTopicLinks,
      onOpenWeb: embed == null
          ? null
          : (uri) => embed.onOpenWeb(context, _withVideoOwner(post, uri)),
      imageLinkAction: (label, uri) =>
          isInlinePostImageLabel(label) && isPostImageLink(uri)
              ? () => unawaited(_openImage(uri))
              : null,
      trailingAction: trailing,
      style: widget.style,
    );
  }
}
