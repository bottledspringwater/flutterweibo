import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../emoji/emoji_text.dart';
import '../../l10n/ui_text.dart';
import '../feed_data.dart';
import '../models/weibo_rich_text.dart' show inlineVideoFid;
import '../post_embed_cards.dart';
import 'inline_image_link.dart';

final _fullTextSuffix = RegExp(r'(?:查看|展开)?全文$');
final _fullTextBoundary = RegExp(r'[.。…\s]$');

RegExpMatch? _fullTextMarker(WeiboPost post) {
  final match = _fullTextSuffix.firstMatch(post.text.trimRight());
  if (match == null ||
      post.isLongText ||
      match.start == 0 ||
      match[0] != '全文' ||
      _fullTextBoundary.hasMatch(post.text.substring(0, match.start))) {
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
    final embed = post.shortLinks.isEmpty ? null : PostEmbedScope.of(context);
    final marker = _fullTextMarker(post);
    var displayText = post.text;
    ({int start, int end, VoidCallback? onTap})? trailing;
    if (marker != null) {
      trailing = (start: marker.start, end: marker.end, onTap: widget.onOpen);
    } else if (widget.showFullTextLink && post.isLongText) {
      final label = ui(context, Copy.viewFullText);
      final base = post.text.trimRight();
      if (base.isEmpty) {
        displayText = label;
        trailing = (start: 0, end: label.length, onTap: widget.onOpen);
      } else {
        final hasEllipsis = base.endsWith('…') || base.endsWith('...');
        final isZh = Localizations.maybeLocaleOf(context)?.languageCode == 'zh' ||
            label == '查看全文';
        final prefix = hasEllipsis ? (isZh ? '' : ' ') : (isZh ? '……' : '… ');
        displayText = '$base$prefix$label';
        final start = base.length + prefix.length;
        trailing = (start: start, end: displayText.length, onTap: widget.onOpen);
      }
    }
    return EmojiText(
      displayText,
      observed: post.emojiImages,
      mentions: post.mentionLinks,
      webLinks: post.shortLinks,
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
