import 'package:html/dom.dart' as dom;

import 'post_image_media.dart';
import 'weibo_primitives.dart';

const postImageLinkLabel = '查看图片';

final _fxShortPath =
    RegExp(r'^/fx/[A-Za-z0-9_-]{6,64}(?:\.html)?$', caseSensitive: false);

bool isFeedShortLink(Uri uri) =>
    uri.host == 't.cn' ||
    (const {'mapp.api.weibo.cn', 'share.api.weibo.cn'}.contains(uri.host) &&
        const {'http', 'https'}.contains(uri.scheme) &&
        uri.userInfo.isEmpty &&
        !uri.hasPort &&
        _fxShortPath.hasMatch(uri.path));

final _countedPostImageLabel = RegExp(r'^查看\s*\d+\s*张图片$');
final _picSeparator = RegExp(r'[,\s]+');

bool isInlinePostImageLabel(String label) {
  final trimmed = label.trim();
  return const {postImageLinkLabel, '查看动图', '评论配图', '实况图片', '图片评论'}
          .contains(trimmed) ||
      _countedPostImageLabel.hasMatch(trimmed);
}

bool isPhotoUrlStructEntity(Map<String, dynamic> entity, String label) =>
    isInlinePostImageLabel(label) ||
    ('${entity['url_type_pic'] ?? ''}'.contains('timeline_card_small_photo') &&
        (entity['pic_ids'] is List || entity['pic_infos'] is Map));

final _picIdShape = RegExp(r'^[A-Za-z0-9]{20,64}$');
final _hexOnly = RegExp(r'^[0-9a-fA-F]+$');
final _validPicIdShape =
    RegExp(r'^(?=.*[A-Za-z])[A-Za-z0-9]{20,64}$|^[0-9a-fA-F]{32}$');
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
  if (!_picIdShape.hasMatch(id)) return null;
  final String Function(String) url;
  final isModern = id[9] == 'w' || id[9] == 'y' || !_hexOnly.hasMatch(id);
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
  if (!_validPicIdShape.hasMatch(trimmed)) {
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

List<String> _uniqueIds(Iterable<String> values) =>
    values.map(_validWeiboPicId).whereType<String>().toSet().toList();

String? encodeWeiboMultiPicUri(List<String> picIds, {Uri? basePhotoUri}) {
  final ids = _uniqueIds(picIds);
  if (ids.isEmpty) return null;
  if (ids.length == 1 && basePhotoUri == null) {
    return weiboImageFromPicId(ids.single)?.viewerUrl;
  }
  final base = basePhotoUri != null &&
          basePhotoUri.host == 'photo.weibo.com' &&
          basePhotoUri.userInfo.isEmpty &&
          !basePhotoUri.hasPort
      ? basePhotoUri.replace(scheme: 'https')
      : Uri.https('photo.weibo.com', '/h5/index/index');
  return base.replace(queryParameters: {
    ..._safeInlineQueryParams(base),
    'pic_ids': ids.join(','),
  }).toString();
}

List<String> extractWeiboPicIdsFromUri(Uri uri) {
  if (!_isWeiboHost(uri.host)) return const [];
  final params = _safeInlineQueryParams(uri);
  final ids = _uniqueIds([
    for (final key in const ['pic_ids', 'pids'])
      ...?params[key]?.split(_picSeparator),
  ]);
  if (ids.isNotEmpty) return ids;
  final single = extractWeiboPicIdFromUri(uri);
  return single == null ? const [] : [single];
}

List<PostImage> weiboImagesFromInlineUri(Uri uri) {
  final raw = unwrapWeiboInlineRedirectUrl(uri.toString());
  if (raw == null) return const [];
  final target = Uri.parse(raw);
  final ids = extractWeiboPicIdsFromUri(target);
  if (ids.isNotEmpty) return ids.map((id) => weiboImageFromPicId(id)!).toList();
  if (isFeedShortLink(target) || !isPostImageUrl(target)) return const [];
  if (target.host == 'sinaimg.cn' || target.host.endsWith('.sinaimg.cn')) {
    final stem = target.pathSegments.last.split('.').first.split('&').first;
    final id = _validWeiboPicId(stem);
    if (id != null) return [weiboImageFromPicId(id)!];
  }
  return [PostImage(thumbnailUrl: raw, fullUrl: raw).withLargeFallback()];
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
  if (isFeedShortLink(uri) || isPostImageUrl(uri)) return true;
  final unwrapped = unwrapWeiboInlineRedirectUrl(uri.toString());
  final target = unwrapped != null ? (Uri.tryParse(unwrapped) ?? uri) : uri;
  if (isFeedShortLink(target) || isPostImageUrl(target)) return true;
  final host = target.host.toLowerCase();
  if (!_isWeiboHost(host)) return false;
  return host == 'photo.weibo.com' ||
      host.endsWith('.photo.weibo.com') ||
      target.path.toLowerCase().startsWith('/sinaurl') ||
      extractWeiboPicIdsFromUri(target).isNotEmpty;
}

String? resolveEntityInlineImageUrl(
    Map<String, dynamic> entity, List<String> sources) {
  final candidates = <String>[
    for (final source in sources) source,
    for (final source in sources)
      if (unwrapWeiboInlineRedirectUrl(source) case final unwrapped?
          when unwrapped != source)
        unwrapped,
  ];
  final infos = asMap(entity['pic_infos']);
  final listed = entity['pic_ids'];
  final ids = _uniqueIds([
    if (listed is List) ...listed.map((id) => '$id'),
    ...infos.keys,
  ]);
  final uris = candidates.map(Uri.tryParse).whereType<Uri>();
  final base = uris.where((uri) => uri.host == 'photo.weibo.com').firstOrNull;
  if (ids.length > 1) return encodeWeiboMultiPicUri(ids, basePhotoUri: base);
  for (final uri in uris) {
    final linked = extractWeiboPicIdsFromUri(uri);
    if (linked.length > 1)
      return encodeWeiboMultiPicUri(linked, basePhotoUri: base);
  }
  if (ids.isNotEmpty) {
    final id = ids.single;
    return parsePostImageInfo(asMap(infos[id]), picId: id)?.viewerUrl ??
        weiboImageFromPicId(id)?.viewerUrl;
  }
  for (final uri in uris) {
    if (isPostImageUrl(uri)) return uri.toString();
  }
  for (final entry in infos.entries) {
    final image = parsePostImageInfo(asMap(entry.value), picId: entry.key);
    if (image != null) return image.viewerUrl;
  }
  final entityPicId = _validWeiboPicId('${entity['pic_id'] ?? ''}');
  if (entityPicId != null) {
    final url = weiboImageFromPicId(entityPicId)?.viewerUrl;
    if (url != null) return url;
  }
  for (final url in candidates) {
    final uri = Uri.tryParse(url);
    if (uri == null) continue;
    final picId = extractWeiboPicIdsFromUri(uri).firstOrNull;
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

String? postImageAnchor(dom.Element anchor) => postImageAnchorInfo(anchor)?.url;

({String label, String url})? postImageAnchorInfo(dom.Element anchor) {
  final label =
      (anchor.querySelector('.surl-text')?.text ?? anchor.text).trim();
  if (!isInlinePostImageLabel(label)) return null;
  final ids = _uniqueIds([
    for (final key in const [
      'data-pids',
      'pic_ids',
      'pids',
      'data-pid',
      'pic-id',
      'pic_id'
    ])
      ...?anchor.attributes[key]?.split(_picSeparator),
  ]);
  if (ids.length > 1) return (label: label, url: encodeWeiboMultiPicUri(ids)!);
  String? fallback = encodeWeiboMultiPicUri(ids);
  for (final key in const ['href', 'data-url']) {
    final unwrapped = unwrapWeiboInlineRedirectUrl(anchor.attributes[key]);
    if (unwrapped == null) continue;
    final uri = Uri.parse(unwrapped);
    if (!isPostImageLink(uri)) continue;
    final linked = extractWeiboPicIdsFromUri(uri);
    if (linked.length > 1) return (label: label, url: unwrapped);
    fallback ??= encodeWeiboMultiPicUri(linked) ?? unwrapped;
  }
  return fallback == null ? null : (label: label, url: fallback);
}
