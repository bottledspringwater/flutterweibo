import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import 'package:flutterweibo/emoji/emoji_catalog.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
import 'package:flutterweibo/text/mention_links.dart';
import 'package:flutterweibo/text/topic_links.dart';
import 'package:flutterweibo/text/text_offsets.dart';

import 'post_embeds_model.dart';
import 'post_video_model.dart';
import 'weibo_image_links.dart';
import 'weibo_primitives.dart';

const _shortPattern = r'https?://t\.cn/[A-Za-z0-9_-]+';
final _shortLink = RegExp(_shortPattern, caseSensitive: false);
final _fullTextPath = RegExp(r'^/(?:status|detail)/');
final _hashTopic = RegExp(r'^#[^#\n]+#$');
final _regionPrefix = RegExp(r'^(发布于|来自)\s*');

({String value, Map<String, String> links}) labelShortLinks(
        String text, String markup, Map<String, dynamic> json,
        {required String parsed,
        required Map<(int, int), String> imageAnchors,
        required Map<(int, int), String> webAnchors,
        required bool standaloneVideo,
        Object? fallbackEntities,
        Map<String, dynamic> pageInfo = const {}}) =>
    PostMarkup(markup).labelLinks(text, json,
        parsed: parsed,
        imageAnchors: imageAnchors,
        webAnchors: webAnchors,
        standaloneVideo: standaloneVideo,
        fallbackEntities: fallbackEntities,
        pageInfo: pageInfo);

/// A single lazily parsed DOM for the lifetime of one post conversion.
class PostMarkup {
  PostMarkup(this.source);
  final String source;
  late final bool hasAnchors = source.contains('<a') || source.contains('<A');
  late final dom.DocumentFragment fragment = html.parseFragment(source);

  Map<String, String> mentions(String text) =>
      hasAnchors ? mentionLinksFromFragment(fragment, text: text) : const {};

  ({String value, Map<String, String> links}) labelLinks(
      String text, Map<String, dynamic> json,
      {required String parsed,
      required Map<(int, int), String> imageAnchors,
      required Map<(int, int), String> webAnchors,
      required bool standaloneVideo,
      Object? fallbackEntities,
      Map<String, dynamic> pageInfo = const {}}) {
    if (!hasAnchors &&
        imageAnchors.isEmpty &&
        webAnchors.isEmpty &&
        json['url_struct'] is! List &&
        fallbackEntities is! List &&
        pageInfo.isEmpty) {
      final bare = extractBareWebLinks(text);
      return (
        value: text,
        links: bare.isEmpty
            ? const <String, String>{}
            : Map<String, String>.unmodifiable(bare)
      );
    }
    bool isShort(String url) => Uri.parse(url).host == 't.cn';
    String linkKey(String url) {
      final uri = Uri.parse(url);
      return uri.host == 't.cn' ? uri.path : url;
    }

    final targets = <String, ({String label, String url, bool video})>{};
    final directImages = <String>{};
    final entityImages = <String>{};
    void registerEntities(Object? entities, {bool fallback = false}) {
      if (entities is! List) return;
      for (final item in entities) {
        final entity = asMap(item);
        final short = webUrl(entity['short_url']);
        final long = webUrl(entity['long_url']);
        final h5 = webUrl(entity['h5_target_url']);
        final label =
            plainText('${entity['url_title'] ?? entity['title'] ?? ''}');
        if (label.isEmpty) continue;
        if (label == postImageLinkLabel) {
          final sources = <String>[
            if (long != null) long,
            if (h5 != null) h5,
            if (short != null) short
          ];
          final url = resolveEntityInlineImageUrl(entity, sources);
          if (url == null) continue;
          if (!fallback) entityImages.add(url);
          final target = (label: label, url: url, video: false);
          for (final source in sources) {
            final parsedSource = Uri.tryParse(source);
            if (parsedSource != null &&
                parsedSource.host != 't.cn' &&
                isPostImageLink(parsedSource)) {
              directImages.add(source);
            }
            for (final alias in {source, unwrapWeiboInlineRedirectUrl(source)}
                .whereType<String>()) {
              if (fallback) {
                targets.putIfAbsent(linkKey(alias), () => target);
              } else {
                targets[linkKey(alias)] = target;
              }
            }
          }
        } else {
          final sources = <String>[
            if (short != null) short,
            if (long != null) long,
            if (h5 != null) h5
          ];
          if (sources.isEmpty) continue;
          final url = long ?? h5 ?? short!;
          final video = entity['object_type'] == 'video' ||
              isVideoPage(url) ||
              label.contains('微博视频');
          for (final source in sources) {
            targets.putIfAbsent(
              linkKey(source),
              () => (label: label, url: url, video: video),
            );
          }
        }
      }
    }

    registerEntities(json['url_struct']);
    registerEntities(fallbackEntities, fallback: true);
    for (final anchor in hasAnchors
        ? fragment.querySelectorAll('a')
        : const <dom.Element>[]) {
      final hrefAttr = anchor.attributes['href'];
      final dataUrlAttr = anchor.attributes['data-url'];
      final hrefUrl = webUrl(hrefAttr);
      final dataUrl = webUrl(dataUrlAttr);
      final unwrappedHref = unwrapWeiboInlineRedirectUrl(hrefUrl);
      final unwrappedData = unwrapWeiboInlineRedirectUrl(dataUrl);
      final sources =
          {hrefUrl, dataUrl, unwrappedHref, unwrappedData}.whereType<String>();
      if ([hrefAttr, dataUrlAttr, ...sources].any((value) =>
          isMentionAnchorHref(value) || superTopicContainerId(value) != null)) {
        continue;
      }
      final image = postImageAnchor(anchor);
      final nonShort = [unwrappedHref, unwrappedData]
          .whereType<String>()
          .where((url) => !isShort(url))
          .firstOrNull;
      final resolvedUrl = image ?? nonShort ?? hrefUrl ?? dataUrl;
      if (resolvedUrl == null) continue;
      final label = image == null
          ? plainText(anchor.innerHtml).trim()
          : postImageLinkLabel;
      if (image != null) {
        directImages.addAll(sources.where((url) => !isShort(url)));
      }
      if (label.isEmpty || _shortLink.hasMatch(label)) continue;
      final target =
          (label: label, url: resolvedUrl, video: label.contains('微博视频'));
      for (final source in {...sources, resolvedUrl}) {
        targets.putIfAbsent(linkKey(source), () => target);
      }
    }
    final pageTitle =
        embedText(pageInfo['content1']) ?? embedText(pageInfo['page_title']);
    if (pageTitle != null &&
        !const {'微博视频', '查看视频', postImageLinkLabel}.contains(pageTitle)) {
      for (final url in [
        webUrl(pageInfo['page_url']),
        webUrl(pageInfo['short_url']),
        webUrl(asMap(pageInfo['media_info'])['h5_url']),
      ].whereType<String>().where(isShort)) {
        targets.putIfAbsent(
            linkKey(url), () => (label: pageTitle, url: url, video: false));
      }
    }
    StringBuffer? output;
    final links = <String, String>{};
    var cursor = 0;
    final pattern = directImages.isEmpty
        ? _shortLink
        : RegExp(
            [
              ...directImages.map(RegExp.escape),
              _shortPattern,
            ].join('|'),
            caseSensitive: false);
    if (targets.isNotEmpty) {
      for (final match in pattern.allMatches(text)) {
        final short = match[0]!;
        final target = targets[linkKey(short)];
        if (target == null) continue;
        if (standaloneVideo && target.video && text.trim() == short) {
          return (value: '', links: const {});
        }
        output ??= StringBuffer();
        output.write(text.substring(cursor, match.start));
        final start = output.length;
        output.write(target.label);
        links['$start:${output.length}'] = target.url;
        cursor = match.end;
      }
    }
    output?.write(text.substring(cursor));
    final value = output?.toString() ?? text;
    var commonEnd = 0;
    bool prefixMatches(int end) {
      if (identical(value, parsed)) return true;
      while (commonEnd < end) {
        if (value.codeUnitAt(commonEnd) != parsed.codeUnitAt(commonEnd))
          return false;
        commonEnd++;
      }
      return true;
    }

    void mergeAnchorMap(Map<(int, int), String> anchors,
        {bool imageOnly = false}) {
      for (final MapEntry(key: (start, end), value: url) in anchors.entries) {
        // HTML offsets can only be reused where the rendered prefix agrees.
        if (end <= value.length && end <= parsed.length && prefixMatches(end)) {
          final target = targets[linkKey(url)];
          final resolved = imageOnly
              ? (target?.label == postImageLinkLabel ? target!.url : url)
              : (Uri.parse(url).host == 't.cn' && target != null
                  ? target.url
                  : url);
          links.putIfAbsent('$start:$end', () => resolved);
        }
      }
    }

    mergeAnchorMap(imageAnchors, imageOnly: true);
    mergeAnchorMap(webAnchors);
    if (links.isEmpty && entityImages.length == 1) {
      final start = value.indexOf(postImageLinkLabel);
      if (start >= 0 && start == value.lastIndexOf(postImageLinkLabel)) {
        links['$start:${start + postImageLinkLabel.length}'] =
            entityImages.single;
      }
    }
    for (final entry in extractBareWebLinks(value, existing: links).entries) {
      links.putIfAbsent(entry.key, () => entry.value);
    }
    return (
      value: value,
      links: links.isEmpty
          ? const <String, String>{}
          : Map<String, String>.unmodifiable(links)
    );
  }

  String render(
      {Map<String, String>? emojiImages,
      Map<(int, int), String>? imageAnchors,
      Map<(int, int), String>? webAnchors}) {
    final value = source;
    if (_isPlain(value)) return normalizeBreaks(value).trim();
    final output = StringBuffer();
    final anchors = <int, String>{};
    final rawWebAnchors = <(int, int, String)>[];
    void visit(dom.Node node, [StringBuffer? target]) {
      final buf = target ?? output;
      if (node is dom.Text) {
        buf.write(node.data);
      } else if (node is dom.Element) {
        if (node.localName == 'script' || node.localName == 'style') return;
        final url = imageAnchors != null && node.localName == 'a'
            ? postImageAnchor(node)
            : null;
        if (url != null) {
          if (target == null) anchors[buf.length] = url;
          buf.write(postImageLinkLabel);
        } else if (node.localName == 'a') {
          final hrefAttr = node.attributes['href'];
          final dataUrlAttr = node.attributes['data-url'];
          final resolvedUrl = webUrl(hrefAttr) ?? webUrl(dataUrlAttr);
          final isSuperTopicAnchor = superTopicContainerId(hrefAttr) != null ||
              superTopicContainerId(dataUrlAttr) != null ||
              superTopicContainerId(resolvedUrl) != null;
          if (isSuperTopicAnchor) {
            final labelBuf = StringBuffer();
            for (final child in node.nodes) {
              visit(child, labelBuf);
            }
            final rawLabel = labelBuf.toString();
            final visible = rawLabel.trim();
            if (visible.isNotEmpty &&
                !(visible.startsWith('#') && visible.endsWith('#'))) {
              var base = visible;
              if (base.endsWith('[超话]') && base.length > 4) {
                base = base.substring(0, base.length - 4).trim();
              } else if (base.endsWith('超话') && base.length > 2) {
                base = base.substring(0, base.length - 2).trim();
              }
              buf.write(base == '超话' || base.isEmpty ? '#超话#' : '#$base[超话]#');
            } else {
              buf.write(rawLabel);
            }
          } else if (webAnchors != null && target == null) {
            final rawStart = buf.length;
            for (final child in node.nodes) {
              visit(child, buf);
            }
            final rawEnd = buf.length;
            if (resolvedUrl != null &&
                !isMentionAnchorHref(hrefAttr) &&
                !isMentionAnchorHref(dataUrlAttr)) {
              rawWebAnchors.add((rawStart, rawEnd, resolvedUrl));
            }
          } else {
            for (final child in node.nodes) {
              visit(child, buf);
            }
          }
        } else if (node.localName == 'img') {
          final alt = node.attributes['alt'] ?? '';
          buf.write(alt);
          final token = alt.trim();
          if (emojiImages != null &&
              emojiImages.length < 100 &&
              EmojiCatalog.isToken(token)) {
            final url = EmojiCatalog.allowedUrl(node.attributes['src']);
            if (url != null) emojiImages.putIfAbsent(token, () => url);
          }
        } else if (node.localName == 'br') {
          buf.writeln();
        } else {
          for (final child in node.nodes) {
            visit(child, buf);
          }
          if (const ['p', 'div', 'li'].contains(node.localName)) buf.writeln();
        }
      }
    }

    for (final node in fragment.nodes) {
      visit(node);
    }
    final raw = output.toString();
    final normalized = normalizeBreaks(raw);
    final trimmed = normalized.trim();
    if (anchors.isNotEmpty || rawWebAnchors.isNotEmpty) {
      final offsets = TextBreakOffsets(raw);
      final leading = normalized.length - normalized.trimLeft().length;
      for (final entry in anchors.entries) {
        final start = offsets.at(entry.key) - leading;
        if (start >= 0 && start + postImageLinkLabel.length <= trimmed.length) {
          imageAnchors![(start, start + postImageLinkLabel.length)] =
              entry.value;
        }
      }
      for (final (rawStart, rawEnd, linkUrl) in rawWebAnchors) {
        final segment = raw.substring(rawStart, rawEnd);
        final visible = segment.trim();
        if (visible.isEmpty) continue;
        if (const {'全文', '查看全文', '展开全文'}.contains(visible)) {
          final uri = Uri.tryParse(linkUrl);
          if (uri != null && _fullTextPath.hasMatch(uri.path)) continue;
        }
        if (_hashTopic.hasMatch(visible) &&
            isWeiboTopicSearchUri(Uri.tryParse(linkUrl))) continue;
        final adjustedStart =
            rawStart + segment.length - segment.trimLeft().length;
        final adjustedEnd = adjustedStart + visible.length;
        final start = offsets.at(adjustedStart) - leading;
        final end = offsets.at(adjustedEnd) - leading;
        if (start >= 0 &&
            start < end &&
            end <= trimmed.length &&
            !(imageAnchors?.containsKey((start, end)) ?? false)) {
          webAnchors![(start, end)] = linkUrl;
        }
      }
    }
    return trimmed;
  }
}

bool _isPlain(String value) =>
    !value.contains('<') &&
    !value.contains('&') &&
    !value.contains('\r') &&
    !value.contains('\x00');

String plainText(String value,
    {Map<String, String>? emojiImages,
    Map<(int, int), String>? imageAnchors,
    Map<(int, int), String>? webAnchors}) {
  if (_isPlain(value)) return normalizeBreaks(value).trim();
  return PostMarkup(value).render(
      emojiImages: emojiImages,
      imageAnchors: imageAnchors,
      webAnchors: webAnchors);
}

/// Normalizes a Weibo IP location label ("发布于 北京", "来自广东" -> "北京").
String normalizeRegion(Object? value) {
  var text = plainText('${value ?? ''}').trim();
  text = text.replaceFirst(_regionPrefix, '').trim();
  return text;
}
