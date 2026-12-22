import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../../emoji/emoji_catalog.dart';
import '../../l10n/ui_text.dart';
import '../../supertopics/supertopic_link.dart';
import '../../text/mention_links.dart';
import '../../text/topic_links.dart';

import 'post_embeds_model.dart';
import 'post_image_media.dart';
import 'post_video_model.dart';

const postImageLinkLabel = '查看图片';

final _imageExtension =
    RegExp(r'\.(?:avif|gif|heic|jpeg|jpg|png|webp)$', caseSensitive: false);

bool _isWeiboHost(String host) {
  final normalized = host.toLowerCase();
  return normalized == 'weibo.cn' ||
      normalized.endsWith('.weibo.cn') ||
      normalized == 'weibo.com' ||
      normalized.endsWith('.weibo.com');
}

Map<String, String> _safeInlineQueryParams(Uri uri) {
  try {
    return uri.queryParameters;
  } on FormatException {
    return const {};
  } on ArgumentError {
    return const {};
  }
}

/// Converts a Weibo [id] (`pic_id` / `pid`) into CDN image URLs matching
/// Weibo's shard + extension rules.
PostImage? weiboImageFromPicId(String id) {
  if (!RegExp(r'^[A-Za-z0-9]{20,64}$').hasMatch(id)) return null;
  final String Function(String) url;
  final isModern =
      id[9] == 'w' || id[9] == 'y' || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(id);
  if (isModern) {
    // Match the desktop site's image shard and GIF selection for Weibo IDs.
    var crc = 0xffffffff;
    for (final value in id.codeUnits) {
      crc ^= value;
      for (var bit = 0; bit < 8; bit++) {
        crc = (crc >>> 1) ^ ((crc & 1) != 0 ? 0xedb88320 : 0);
      }
    }
    final shard = ((crc ^ 0xffffffff) & 3) + 1;
    final host = id[9] == 'w' ? 'ww' : 'wx';
    final extension = id.length > 21 && id[21] == 'g' ? 'gif' : 'jpg';
    url = (size) => 'https://$host$shard.sinaimg.cn/$size/$id.$extension';
  } else {
    final suffix = int.tryParse(id.substring(id.length - 2), radix: 16);
    if (suffix == null) return null;
    final shard = (suffix & 15) + 1;
    url = (size) => 'https://ss$shard.sinaimg.cn/$size/$id&690';
  }
  return PostImage(
    thumbnailUrl: url('orj360'),
    viewerUrl: url('large'),
    fullUrl: url('mw2000'),
    picId: id,
  );
}

String? _validWeiboPicId(String? candidate) {
  if (candidate == null) return null;
  final trimmed = candidate.trim();
  if (!RegExp(r'^(?=.*[A-Za-z])[A-Za-z0-9]{20,64}$|^[0-9a-fA-F]{32}$')
      .hasMatch(trimmed)) {
    return null;
  }
  return weiboImageFromPicId(trimmed) != null ? trimmed : null;
}

/// Extracts a `pic_id` from a Weibo photo/image URI when present.
String? extractWeiboPicIdFromUri(Uri uri) {
  if (!_isWeiboHost(uri.host)) return null;
  final params = _safeInlineQueryParams(uri);
  for (final key in const ['pic_id', 'picid', 'pid']) {
    final picId = _validWeiboPicId(params[key]);
    if (picId != null) return picId;
  }
  final host = uri.host.toLowerCase();
  if (host == 'photo.weibo.com' || host.endsWith('.photo.weibo.com')) {
    final List<String> segments;
    try {
      segments = uri.pathSegments;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    for (var i = 0; i < segments.length - 1; i++) {
      final key = segments[i].toLowerCase();
      if (const {'pic_id', 'picid', 'pid', 'pic', 'compic_id'}.contains(key)) {
        final picId = _validWeiboPicId(segments[i + 1]);
        if (picId != null) return picId;
      }
    }
  }
  return null;
}

/// Unwraps Weibo intermediate redirect wrappers (`sinaurl`, `openapp`, etc.).
String? unwrapWeiboInlineRedirectUrl(String? rawUrl) {
  var current = webUrl(rawUrl);
  if (current == null) return null;
  final seen = <String>{};
  for (var hop = 0; hop < 4; hop++) {
    if (!seen.add(current!)) break;
    final uri = Uri.tryParse(current);
    if (uri == null || !_isWeiboHost(uri.host)) break;
    final path = uri.path.toLowerCase();
    if (!path.contains('sinaurl') &&
        !path.contains('openapp') &&
        !path.contains('dispatch')) {
      break;
    }
    final params = _safeInlineQueryParams(uri);
    String? next;
    for (final key in const [
      'u',
      'url',
      'toasturl',
      'target',
      'target_url',
      'redirect',
      'redirect_url',
    ]) {
      next = webUrl(params[key]);
      if (next != null) break;
    }
    if (next == null) {
      final scheme = params['scheme'];
      if (scheme != null && scheme.toLowerCase().startsWith('sinaweibo://')) {
        final schemeUri = Uri.tryParse(scheme);
        if (schemeUri != null) {
          final schemeParams = _safeInlineQueryParams(schemeUri);
          next = webUrl(schemeParams['url'] ?? schemeParams['u']);
          if (next == null) {
            final picId = _validWeiboPicId(
              schemeParams['pic_id'] ??
                  schemeParams['picid'] ??
                  schemeParams['pid'],
            );
            if (picId != null) {
              next = weiboImageFromPicId(picId)?.viewerUrl;
            }
          }
        }
      }
    }
    if (next == null) break;
    current = next;
  }
  return current;
}

final _missingSinaimgAsset =
    RegExp(r'^(?:null|undefined)(?:[.&]|$)', caseSensitive: false);

bool _isMalformedSinaimgUri(Uri uri) {
  final host = uri.host.toLowerCase();
  if (host != 'sinaimg.cn' &&
      !host.endsWith('.sinaimg.cn') &&
      host != 'sinaimg.com' &&
      !host.endsWith('.sinaimg.com')) {
    return false;
  }
  try {
    final segments = uri.pathSegments;
    if (segments.isEmpty || uri.path.endsWith('/')) return true;
    final last = segments.last.trim();
    return last.isEmpty ||
        last.startsWith('&') ||
        last.startsWith('.') ||
        _missingSinaimgAsset.hasMatch(last);
  } on FormatException {
    return true;
  } on ArgumentError {
    return true;
  }
}

bool isPostImageUrl(Uri uri) =>
    !_isMalformedSinaimgUri(uri) &&
    (uri.host == 'sinaimg.cn' ||
        uri.host.endsWith('.sinaimg.cn') ||
        _imageExtension.hasMatch(uri.path));

bool isPostImageLink(Uri uri) {
  if (uri.host == 't.cn' || isPostImageUrl(uri)) return true;
  final unwrapped = unwrapWeiboInlineRedirectUrl(uri.toString());
  final target = unwrapped != null ? (Uri.tryParse(unwrapped) ?? uri) : uri;
  if (target.host == 't.cn' || isPostImageUrl(target)) return true;
  final host = target.host.toLowerCase();
  if (!_isWeiboHost(host)) return false;
  return host == 'photo.weibo.com' ||
      host.endsWith('.photo.weibo.com') ||
      target.path.toLowerCase().startsWith('/sinaurl') ||
      extractWeiboPicIdFromUri(target) != null;
}

String? _resolveEntityInlineImageUrl(
    Map<String, dynamic> entity, List<String> sources) {
  final candidates = <String>[
    for (final source in sources) source,
    for (final source in sources)
      if (unwrapWeiboInlineRedirectUrl(source) case final unwrapped?
          when unwrapped != source)
        unwrapped,
  ];
  for (final url in candidates) {
    final uri = Uri.tryParse(url);
    if (uri != null && isPostImageUrl(uri)) return url;
  }
  final picInfos = entity['pic_infos'];
  if (picInfos is Map) {
    for (final entry in picInfos.entries) {
      final image =
          parsePostImageInfo(asMap(entry.value), picId: '${entry.key}');
      if (image != null) return image.viewerUrl;
    }
  }
  final picIds = entity['pic_ids'];
  if (picIds is List) {
    for (final entry in picIds) {
      final picId = _validWeiboPicId('$entry');
      final url = picId == null ? null : weiboImageFromPicId(picId)?.viewerUrl;
      if (url != null) return url;
    }
  }
  final entityPicId = _validWeiboPicId('${entity['pic_id'] ?? ''}');
  if (entityPicId != null) {
    final url = weiboImageFromPicId(entityPicId)?.viewerUrl;
    if (url != null) return url;
  }
  for (final url in candidates) {
    final uri = Uri.tryParse(url);
    if (uri == null) continue;
    final picId = extractWeiboPicIdFromUri(uri);
    if (picId != null) {
      final resolved = weiboImageFromPicId(picId)?.viewerUrl;
      if (resolved != null) return resolved;
    }
  }
  for (final url in candidates) {
    final uri = Uri.tryParse(url);
    if (uri != null && isPostImageLink(uri)) return url;
  }
  return null;
}

({String value, Map<String, String> links}) labelShortLinks(
    String text, String markup, Map<String, dynamic> json,
    {required String parsed,
    required Map<(int, int), String> imageAnchors,
    required Map<(int, int), String> webAnchors,
    required bool standaloneVideo,
    Object? fallbackEntities,
    Map<String, dynamic> pageInfo = const {}}) {
  const shortPattern = r'https?://t\.cn/[A-Za-z0-9_-]+';
  final shortLink = RegExp(shortPattern, caseSensitive: false);
  bool isShort(String url) => Uri.parse(url).host == 't.cn';
  String linkKey(String url) => isShort(url) ? Uri.parse(url).path : url;

  final targets = <String, ({String label, String url, bool video})>{};
  final directImages = <String>{};
  final entityImages = <String>{};
  void registerEntities(Object? entities, {bool fallback = false}) {
    if (entities is! List) return;
    for (final entity in entities.map(asMap)) {
      final short = webUrl(entity['short_url']);
      final long = webUrl(entity['long_url']);
      final h5 = webUrl(entity['h5_target_url']);
      final label =
          plainText('${entity['url_title'] ?? entity['title'] ?? ''}');
      if (label.isEmpty) continue;
      if (label == postImageLinkLabel) {
        final sources = [long, h5, short].whereType<String>().toList();
        final url = _resolveEntityInlineImageUrl(entity, sources);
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
        final sources = [short, long, h5].whereType<String>().toList();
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
  for (final anchor in html.parseFragment(markup).querySelectorAll('a')) {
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
    final image = _postImageAnchor(anchor);
    final nonShort = [unwrappedHref, unwrappedData]
        .whereType<String>()
        .where((url) => !isShort(url))
        .firstOrNull;
    final resolvedUrl = image ?? nonShort ?? hrefUrl ?? dataUrl;
    if (resolvedUrl == null) continue;
    final label =
        image == null ? plainText(anchor.innerHtml).trim() : postImageLinkLabel;
    if (image != null) {
      directImages.addAll(sources.where((url) => !isShort(url)));
    }
    if (label.isEmpty || shortLink.hasMatch(label)) continue;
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
  final output = StringBuffer();
  final links = <String, String>{};
  var cursor = 0;
  final pattern = directImages.isEmpty
      ? shortLink
      : RegExp(
          [
            ...directImages.map(RegExp.escape),
            shortPattern,
          ].join('|'),
          caseSensitive: false);
  for (final match in pattern.allMatches(text)) {
    final short = match[0]!;
    final target = targets[linkKey(short)];
    if (target == null) continue;
    if (standaloneVideo && target.video && text.trim() == short) {
      return (value: '', links: const {});
    }
    output.write(text.substring(cursor, match.start));
    final start = output.length;
    output.write(target.label);
    links['$start:${output.length}'] = target.url;
    cursor = match.end;
  }
  output.write(text.substring(cursor));
  final value = output.toString();
  void mergeAnchorMap(Map<(int, int), String> anchors,
      {bool imageOnly = false}) {
    for (final MapEntry(key: (start, end), value: url) in anchors.entries) {
      // HTML offsets can only be reused where the rendered prefix agrees.
      if (end <= value.length &&
          end <= parsed.length &&
          value.startsWith(parsed.substring(0, end))) {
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
  return (value: value, links: Map.unmodifiable(links));
}

/// Only web links are navigable. Relative links belong to the mobile site.
String? webUrl(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  final raw = value.trim();
  if (RegExp(r'[\x00-\x20\\]').hasMatch(raw)) return null;
  final normalized = raw.startsWith('//')
      ? 'https:$raw'
      : raw.startsWith('/')
          ? 'https://m.weibo.cn$raw'
          : raw;
  final uri = Uri.tryParse(normalized);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      !['http', 'https'].contains(uri.scheme)) return null;
  return uri.toString();
}

/// Validates a media URL and upgrades cleartext HTTP to HTTPS so Android/iOS
/// players, disk caching, and Sina CDN referer checks all accept it.
String? mediaUrl(Object? value) {
  final url = webUrl(value);
  if (url == null) return null;
  final uri = Uri.parse(url);
  return uri.scheme == 'http' ? uri.replace(scheme: 'https').toString() : url;
}

Map<String, dynamic> asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};

bool? weiboFlag(Object? value) => switch (value) {
      true || 1 || '1' => true,
      false || 0 || '0' => false,
      _ => null,
    };

int? integer(Object? value) => value is int ? value : int.tryParse('$value');

String? imageUrl(Object? value) {
  if (value is! String || value.isEmpty) return null;
  final normalized = value.startsWith('//') ? 'https:$value' : value;
  final uri = Uri.tryParse(normalized);
  if (uri == null ||
      uri.host.isEmpty ||
      _isMalformedSinaimgUri(uri) ||
      uri.userInfo.isNotEmpty ||
      !['http', 'https'].contains(uri.scheme)) return null;
  return uri.replace(scheme: 'https').toString();
}

String? _postImageAnchor(dom.Element anchor) {
  final label = anchor.querySelector('.surl-text')?.text ?? anchor.text;
  if (label.trim() != postImageLinkLabel) return null;
  final attrPicId = _validWeiboPicId(
    anchor.attributes['data-pid'] ??
        anchor.attributes['pic-id'] ??
        anchor.attributes['pic_id'],
  );
  if (attrPicId != null) {
    final direct = weiboImageFromPicId(attrPicId)?.viewerUrl;
    if (direct != null) return direct;
  }
  for (final attr in [
    anchor.attributes['href'],
    anchor.attributes['data-url']
  ]) {
    final rawUrl = webUrl(attr);
    if (rawUrl == null) continue;
    final unwrapped = unwrapWeiboInlineRedirectUrl(rawUrl) ?? rawUrl;
    final uri = Uri.tryParse(unwrapped);
    if (uri == null || !isPostImageLink(uri)) continue;
    final picId = extractWeiboPicIdFromUri(uri);
    if (picId != null) {
      final direct = weiboImageFromPicId(picId)?.viewerUrl;
      if (direct != null) return direct;
    }
    return unwrapped;
  }
  return null;
}

String plainText(String value,
    {Map<String, String>? emojiImages,
    Map<(int, int), String>? imageAnchors,
    Map<(int, int), String>? webAnchors}) {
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
          ? _postImageAnchor(node)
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
            final visible = buf.toString().substring(rawStart, rawEnd).trim();
            final uri = Uri.tryParse(resolvedUrl);
            final isFullTextLink =
                const {'全文', '查看全文', '展开全文'}.contains(visible) &&
                    uri != null &&
                    RegExp(r'^/(?:status|detail)/').hasMatch(uri.path);
            final isTopicSearch = RegExp(r'^#[^#\n]+#$').hasMatch(visible) &&
                isWeiboTopicSearchUri(uri);
            if (visible.isNotEmpty && !isFullTextLink && !isTopicSearch) {
              rawWebAnchors.add((rawStart, rawEnd, resolvedUrl));
            }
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
        if (['p', 'div', 'li'].contains(node.localName)) buf.writeln();
      }
    }
  }

  for (final node in html.parseFragment(value).nodes) {
    visit(node);
  }
  final raw = output.toString();
  final newlines = RegExp(r'\n{3,}');
  String normalize(String text) => text.replaceAll(newlines, '\n\n');
  final normalized = normalize(raw);
  final trimmed = normalized.trim();
  if (anchors.isNotEmpty || rawWebAnchors.isNotEmpty) {
    final leading = normalized.length - normalized.trimLeft().length;
    for (final entry in anchors.entries) {
      final start = normalize(raw.substring(0, entry.key)).length - leading;
      if (start >= 0 && start + postImageLinkLabel.length <= trimmed.length) {
        imageAnchors![(start, start + postImageLinkLabel.length)] = entry.value;
      }
    }
    for (final (rawStart, rawEnd, linkUrl) in rawWebAnchors) {
      final segment = raw.substring(rawStart, rawEnd);
      final leadTrim = segment.length - segment.trimLeft().length;
      final trailTrim = segment.length - segment.trimRight().length;
      final adjustedStart = rawStart + leadTrim;
      final adjustedEnd = rawEnd - trailTrim;
      if (adjustedStart >= adjustedEnd) continue;
      final start = normalize(raw.substring(0, adjustedStart)).length - leading;
      final end = normalize(raw.substring(0, adjustedEnd)).length - leading;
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

DateTime? parseWeiboTime(String value) {
  final match = RegExp(
          r'^\w{3} (\w{3})\s+(\d{1,2}) (\d{2}):(\d{2}):(\d{2}) ([+-])(\d{2})(\d{2}) (\d{4})$')
      .firstMatch(value);
  if (match == null) return DateTime.tryParse(value);
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];
  final month = months.indexOf(match[1]!);
  if (month < 0) return null;
  final local = DateTime.utc(
      int.parse(match[9]!),
      month + 1,
      int.parse(match[2]!),
      int.parse(match[3]!),
      int.parse(match[4]!),
      int.parse(match[5]!));
  final offset = Duration(
      minutes: (int.parse(match[7]!) * 60 + int.parse(match[8]!)) *
          (match[6] == '+' ? 1 : -1));
  return local.subtract(offset);
}

Object formatWeiboTime(String raw, {DateTime? parsed}) {
  final date = (parsed ?? parseWeiboTime(raw.trim()))?.toLocal();
  if (date == null) {
    if (raw.trim() == '刚刚') return Copy.justNow;
    final relative = RegExp(r'^(\d+)(分钟前|小时前|天前)$').firstMatch(raw.trim());
    if (relative == null) return raw;
    return CopyMessage(
        switch (relative[2]) {
          '分钟前' => Copy.message0minago,
          '小时前' => Copy.message0hrago,
          _ => Copy.message0daysago,
        },
        [relative[1]!]);
  }
  final now = DateTime.now();
  String two(int value) => '$value'.padLeft(2, '0');
  final clock = '${two(date.hour)}:${two(date.minute)}';
  if (date.year == now.year && date.month == now.month && date.day == now.day)
    return CopyMessage(Copy.todayAt, [clock]);
  return '${date.year == now.year ? '' : '${date.year}-'}${two(date.month)}-${two(date.day)} $clock';
}

/// Normalizes a Weibo IP location label ("发布于 北京", "来自广东" -> "北京").
String normalizeRegion(Object? value) {
  var text = plainText('${value ?? ''}').trim();
  text = text.replaceFirst(RegExp(r'^(发布于|来自)\s*'), '').trim();
  return text;
}

final _bareUrlPattern = RegExp(
  r'''https?://[^\s<>"'，。！？、；：）】《》「」]+''',
  caseSensitive: false,
);
final _bareUrlTrailingPunct = RegExp(r'[.,!?;:)\]]+$');

/// Scans [text] for bare `http(s)://...` URLs that do not overlap [existing]
/// `start:end` ranges, returning `start:end -> validatedUrl`.
Map<String, String> extractBareWebLinks(
  String text, {
  Map<String, String> existing = const {},
}) {
  if (!text.contains('http://') &&
      !text.contains('https://') &&
      !text.contains('HTTP://') &&
      !text.contains('HTTPS://')) {
    return const {};
  }
  final occupied = <(int, int)>[];
  for (final key in existing.keys) {
    final parts = key.split(':');
    if (parts.length != 2) continue;
    final a = int.tryParse(parts.first);
    final b = int.tryParse(parts.last);
    if (a != null && b != null && a < b) occupied.add((a, b));
  }
  final result = <String, String>{};
  for (final match in _bareUrlPattern.allMatches(text)) {
    final raw = match[0]!.replaceFirst(_bareUrlTrailingPunct, '');
    if (raw.isEmpty) continue;
    final start = match.start;
    final end = start + raw.length;
    if (occupied.any((range) => start < range.$2 && end > range.$1)) continue;
    final url = webUrl(raw);
    if (url == null) continue;
    result['$start:$end'] = url;
    occupied.add((start, end));
  }
  return result.isEmpty ? const {} : Map.unmodifiable(result);
}

/// Combines parsed HTML image/web anchors with bare URLs inside [text],
/// filtering out any anchor ranges truncated past `text.length`.
Map<String, String> combineTextLinks(
  String text, {
  Map<(int, int), String> imageAnchors = const {},
  Map<(int, int), String> webAnchors = const {},
}) {
  final links = <String, String>{
    for (final entry in imageAnchors.entries)
      if (entry.key.$1 >= 0 &&
          entry.key.$1 < entry.key.$2 &&
          entry.key.$2 <= text.length)
        '${entry.key.$1}:${entry.key.$2}': entry.value,
    for (final entry in webAnchors.entries)
      if (entry.key.$1 >= 0 &&
          entry.key.$1 < entry.key.$2 &&
          entry.key.$2 <= text.length)
        '${entry.key.$1}:${entry.key.$2}': entry.value,
  };
  for (final entry in extractBareWebLinks(text, existing: links).entries) {
    links.putIfAbsent(entry.key, () => entry.value);
  }
  return links.isEmpty ? const {} : Map.unmodifiable(links);
}
