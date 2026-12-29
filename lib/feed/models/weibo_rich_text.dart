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

final _videoMid = RegExp(r'^[1-9]\d{4,19}$');
final _logMid = RegExp(r'(?:^|\|)mid:([1-9]\d{4,19})(?:\||$)');

String? _entitySuperTopicId(Map<String, dynamic> entity) =>
    '${entity['object_type'] ?? ''}'.toLowerCase() == 'place'
        ? null
        : superTopicContainerId(entity['long_url']) ??
            superTopicContainerId(entity['h5_target_url']) ??
            superTopicContainerId(entity['ori_url']);

String _formatSuperTopicLabel(String visible) {
  var base = visible.trim();
  if (base.startsWith('#') && base.endsWith('#') && base.length >= 2) {
    base = base.substring(1, base.length - 1).trim();
  }
  if (base.endsWith('[超话]')) {
    base = base.substring(0, base.length - 4).trim();
  } else if (base.endsWith('超话') && base.length > 2) {
    base = base.substring(0, base.length - 2).trim();
  }
  return base == '超话' || base.isEmpty ? '#超话#' : '#$base[超话]#';
}

Map<String, String> entitySuperTopicLinks(Object? entities) {
  final links = <String, String>{};
  if (entities is List) {
    for (final item in entities) {
      final entity = asMap(item);
      final cid = _entitySuperTopicId(entity);
      if (cid == null) continue;
      final label =
          plainText('${entity['url_title'] ?? entity['title'] ?? ''}').trim();
      if (label.isEmpty) continue;
      links.putIfAbsent(label, () => cid);
      links.putIfAbsent(_formatSuperTopicLabel(label), () => cid);
    }
  }
  return links;
}

String? inlineVideoFid(Uri uri) {
  if (uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      !const {'http', 'https'}.contains(uri.scheme)) return null;
  try {
    if (uri.host == 'video.weibo.com' && uri.path == '/show') {
      final fid = uri.queryParameters['fid'];
      return fid == null || fid.isEmpty ? null : fid;
    }
    if (const {'weibo.com', 'www.weibo.com'}.contains(uri.host) &&
        uri.path.startsWith('/tv/show/') &&
        uri.pathSegments.length == 3 &&
        uri.pathSegments.last.isNotEmpty) return uri.pathSegments.last;
  } on FormatException {
    return null;
  }
  return null;
}

String _videoOwnerUrl(String url, Map<String, dynamic> entity) {
  final uri = Uri.tryParse(url);
  if (uri == null || inlineVideoFid(uri) == null) return url;
  try {
    if (uri.queryParameters.containsKey('mid')) return url;
    final original =
        Uri.tryParse('${entity['ori_url'] ?? ''}')?.queryParameters['mid'];
    final mid = original != null && _videoMid.hasMatch(original)
        ? original
        : _logMid
            .firstMatch('${asMap(entity['actionlog'])['ext'] ?? ''}')
            ?.group(1);
    if (mid != null)
      return uri.replace(
          queryParameters: {...uri.queryParameters, 'mid': mid}).toString();
  } on FormatException {
    return url;
  }
  return url;
}

String _preferAlbum(String existing, String candidate) =>
    extractWeiboPicIdsFromUri(Uri.parse(existing)).length >
            extractWeiboPicIdsFromUri(Uri.parse(candidate)).length
        ? existing
        : candidate;

const _shortPattern =
    r'https?://(?:t\.cn/[A-Za-z0-9_-]+|(?:mapp|share)\.api\.weibo\.cn/fx/[A-Za-z0-9_-]{6,64}(?:\.html)?(?![A-Za-z0-9_./-]))';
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

({String value, Map<String, String> links}) labelRowLinks(
  String text,
  String markup,
  Map<String, dynamic> row,
  Map<(int, int), String> imageAnchors,
  Map<(int, int), String> webAnchors,
) {
  final entities = row['url_struct'];
  if (entities is List && entities.isNotEmpty) {
    return labelShortLinks(text, markup, row,
        parsed: text,
        imageAnchors: imageAnchors,
        webAnchors: webAnchors,
        standaloneVideo: false);
  }
  return (
    value: text,
    links: combineTextLinks(text,
        imageAnchors: imageAnchors, webAnchors: webAnchors)
  );
}

/// A single lazily parsed DOM for the lifetime of one post conversion.
class PostMarkup {
  PostMarkup(this.source);
  final String source;
  late final bool hasAnchors = source.contains('<a') || source.contains('<A');
  late final dom.DocumentFragment fragment = html.parseFragment(source);

  bool get hasFullTextMarker {
    if (!hasAnchors && !source.contains('<span')) return false;
    for (final element in fragment.querySelectorAll('a, span.expand')) {
      final label = element.text.trim();
      if (element.localName == 'span') {
        if (const {'展开', '全文', '查看全文', '展开全文'}.contains(label)) return true;
        continue;
      }
      if (!const {'全文', '查看全文', '展开全文'}.contains(label)) continue;
      for (final key in const ['href', 'data-url']) {
        final url = element.attributes[key]?.trim();
        if (url == null) continue;
        if (_fullTextPath.hasMatch(Uri.tryParse(url)?.path ?? url)) return true;
      }
    }
    return false;
  }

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
    bool isShort(String url) => isFeedShortLink(Uri.parse(url));
    String linkKey(String url) {
      final uri = Uri.parse(url);
      return isFeedShortLink(uri) ? '${uri.host}${uri.path}' : url;
    }

    final targets =
        <String, ({String label, String url, bool video, bool topic})>{};
    final directImages = <String>{};
    final entityImages = <String, String>{};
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
        if (isPhotoUrlStructEntity(entity, label)) {
          final sources = <String>[
            if (long != null) long,
            if (h5 != null) h5,
            if (short != null) short
          ];
          final url = resolveEntityInlineImageUrl(entity, sources);
          if (url == null) continue;
          if (!fallback) entityImages[url] = label;
          final target = (label: label, url: url, video: false, topic: false);
          for (final source in sources) {
            final parsedSource = Uri.tryParse(source);
            if (parsedSource != null &&
                !isFeedShortLink(parsedSource) &&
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
          final topic = _entitySuperTopicId(entity) != null;
          final video = entity['object_type'] == 'video' ||
              isVideoPage(url) ||
              label.contains('微博视频');
          for (final source in sources) {
            targets.putIfAbsent(
              linkKey(source),
              () => (
                label: topic ? _formatSuperTopicLabel(label) : label,
                url: video ? _videoOwnerUrl(url, entity) : url,
                video: video,
                topic: topic
              ),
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
      Iterable<String> sources =
          {hrefUrl, dataUrl, unwrappedHref, unwrappedData}.whereType<String>();
      if ([hrefAttr, dataUrlAttr, ...sources].any((value) =>
          isMentionAnchorHref(value) || superTopicContainerId(value) != null)) {
        continue;
      }
      final image = postImageAnchorInfo(anchor);
      if (image != null) {
        final title =
            webUrl(anchor.querySelector('img[title]')?.attributes['title']);
        if (title != null && isShort(title)) sources = [...sources, title];
      }
      final nonShort = [unwrappedHref, unwrappedData]
          .whereType<String>()
          .where((url) => !isShort(url))
          .firstOrNull;
      final resolvedUrl = image?.url ?? nonShort ?? hrefUrl ?? dataUrl;
      if (resolvedUrl == null) continue;
      final label = image?.label ?? plainText(anchor.innerHtml).trim();
      if (image != null) {
        directImages.addAll(sources.where((url) => !isShort(url)));
        // A desktop anchor can expose just the cover while its title identifies
        // a complete album in url_struct. Keep that association for HTML-only text.
        for (final source in sources.where(isShort)) {
          final entity = targets[linkKey(source)];
          if (entity != null &&
              isInlinePostImageLabel(entity.label) &&
              _preferAlbum(resolvedUrl, entity.url) == entity.url) {
            targets.putIfAbsent(linkKey(resolvedUrl), () => entity);
          }
        }
      }
      if (label.isEmpty || _shortLink.hasMatch(label)) continue;
      final target = (
        label: label,
        url: resolvedUrl,
        video: label.contains('微博视频'),
        topic: false
      );
      for (final source in {...sources, resolvedUrl}) {
        final key = linkKey(source);
        final existing = targets[key];
        if (existing == null ||
            (image != null &&
                isInlinePostImageLabel(existing.label) &&
                _preferAlbum(resolvedUrl, existing.url) == resolvedUrl &&
                resolvedUrl != existing.url)) {
          targets[key] = target;
        }
      }
    }
    final pageTitle =
        embedText(pageInfo['content1']) ?? embedText(pageInfo['page_title']);
    if (pageTitle != null &&
        !isInlinePostImageLabel(pageTitle) &&
        !const {'微博视频', '查看视频'}.contains(pageTitle)) {
      for (final url in [
        webUrl(pageInfo['page_url']),
        webUrl(pageInfo['short_url']),
        webUrl(asMap(pageInfo['media_info'])['h5_url']),
      ].whereType<String>().where(isShort)) {
        targets.putIfAbsent(linkKey(url),
            () => (label: pageTitle, url: url, video: false, topic: false));
      }
    }
    StringBuffer? output;
    final links = <String, String>{};
    var cursor = 0;
    final edits = <(int, int, int)>[];
    if (targets.isNotEmpty) {
      final matches = <Match>[
        ..._shortLink.allMatches(text),
        for (final url in directImages) ...url.allMatches(text),
      ];
      if (directImages.isNotEmpty) {
        matches.sort((a, b) => a.start == b.start
            ? b.end.compareTo(a.end)
            : a.start.compareTo(b.start));
      }
      for (final match in matches) {
        if (match.start < cursor) continue;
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
        if (!target.topic) links['$start:${output.length}'] = target.url;
        if (identical(text, parsed)) {
          edits.add(
              (match.start, match.end, target.label.length - short.length));
        }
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
        var offset = 0;
        if (edits.isNotEmpty) {
          if (edits.any((edit) => edit.$1 < end && edit.$2 > start)) continue;
          for (final edit in edits) {
            if (edit.$2 <= start) offset += edit.$3;
          }
        }
        // HTML offsets can only be reused where the rendered prefix agrees.
        if (end + offset <= value.length &&
            end <= parsed.length &&
            (edits.isNotEmpty || prefixMatches(end))) {
          final target = targets[linkKey(url)];
          if (target?.topic == true) continue;
          final key = '${start + offset}:${end + offset}';
          if (imageOnly) {
            final candidate =
                target != null && isInlinePostImageLabel(target.label)
                    ? _preferAlbum(url, target.url)
                    : url;
            links[key] = _preferAlbum(candidate, links[key] ?? candidate);
          } else {
            links.putIfAbsent(
                key,
                () => target != null &&
                        (isFeedShortLink(Uri.parse(url)) || target.video)
                    ? target.url
                    : url);
          }
        }
      }
    }

    mergeAnchorMap(imageAnchors, imageOnly: true);
    mergeAnchorMap(webAnchors);
    if (links.isEmpty && entityImages.length == 1) {
      final label = entityImages.values.single;
      final start = value.indexOf(label);
      if (start >= 0 && start == value.lastIndexOf(label)) {
        links['$start:${start + label.length}'] = entityImages.keys.single;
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
    final anchors = <int, ({String label, String url})>{};
    final rawWebAnchors = <(int, int, String)>[];
    void visit(dom.Node node, [StringBuffer? target]) {
      final buf = target ?? output;
      if (node is dom.Text) {
        buf.write(node.data);
      } else if (node is dom.Element) {
        if (node.localName == 'script' || node.localName == 'style') return;
        final url = imageAnchors != null && node.localName == 'a'
            ? postImageAnchorInfo(node)
            : null;
        if (url != null) {
          if (target == null) anchors[buf.length] = url;
          buf.write(url.label);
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
            final visible = labelBuf.toString().trim();
            if (visible.isNotEmpty) {
              buf.write(visible.startsWith('#') && visible.endsWith('#')
                  ? labelBuf.toString()
                  : _formatSuperTopicLabel(visible));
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
        final end = start + entry.value.label.length;
        if (start >= 0 && end <= trimmed.length) {
          imageAnchors![(start, end)] = entry.value.url;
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
