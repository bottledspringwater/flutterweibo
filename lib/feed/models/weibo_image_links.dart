import 'package:html/dom.dart' as dom;

import 'post_image_media.dart';
import 'weibo_primitives.dart';

const postImageLinkLabel = '查看图片';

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
  final isModern =
      id[9] == 'w' || id[9] == 'y' || !_hexOnly.hasMatch(id);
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

String? resolveEntityInlineImageUrl(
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

String? postImageAnchor(dom.Element anchor) {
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
