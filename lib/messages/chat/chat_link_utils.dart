import '../../feed/feed_data.dart';
import '../../performance/fast_patterns.dart';

final _liveIdPattern = RegExp(r'^[a-zA-Z0-9:_-]{4,80}$');
final _shareHtmlPath = RegExp(r'^/share/(?:\d+,)?([1-9]\d{0,19})\.html$');
final _weiboFxShortPath =
    RegExp(r'^/fx/[A-Za-z0-9_-]{6,64}(?:\.html)?$', caseSensitive: false);
final _weiboPageStatusToken =
    RegExp(r'^1000\d{2}([1-9]\d{4,19})_([A-Za-z0-9]{1,20})$');
final _urlPattern = RegExp(
  r'''(?:https?|sinaweibo)://[^\s<>"'，。！？、；：）】《》「」]+|(?<![a-zA-Z0-9._/@:-])(?:(?:(?:m|www)\.)?weibo\.(?:com|cn)|(?:mapp|share)\.api\.weibo\.cn|t\.cn)/[^\s<>"'，。！？、；：）】《》「」]+''',
  caseSensitive: false,
);
final _trailingPunctuation = RegExp(r'[.,!?;:)\]]+$');

const _postSlugAlphabet =
    '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';

bool isChatNumericId20(String? value) =>
    value != null && value.length <= 20 && isPositiveNumericId(value);

bool isChatNumericUid5To20(String? value) =>
    value != null &&
    value.length >= 5 &&
    value.length <= 20 &&
    isPositiveNumericId(value);

bool _isDigits20(String? value) =>
    value != null && value.length <= 20 && isAsciiDigits(value);

int _base62DigitValue(int unit) {
  if (unit >= 0x30 && unit <= 0x39) return unit - 0x30;
  if (unit >= 0x61 && unit <= 0x7a) return unit - 0x61 + 10;
  if (unit >= 0x41 && unit <= 0x5a) return unit - 0x41 + 36;
  return -1;
}

bool isChatBase62Slug(String value, {int minLength = 1, int maxLength = 11}) {
  if (value.length < minLength || value.length > maxLength) return false;
  for (var i = 0; i < value.length; i++) {
    if (_base62DigitValue(value.codeUnitAt(i)) < 0) return false;
  }
  return true;
}

Map<String, String> _safeQueryParams(Uri uri) {
  try {
    return uri.queryParameters;
  } on FormatException {
    return const {};
  } on ArgumentError {
    return const {};
  }
}

({String first, String? second})? _nonEmptyPathSegmentsUpToTwo(Uri uri) {
  try {
    String? first;
    String? second;
    for (final segment in uri.pathSegments) {
      if (segment.isEmpty) continue;
      if (first == null) {
        first = segment;
      } else if (second == null) {
        second = segment;
      } else {
        return null;
      }
    }
    return first == null ? null : (first: first, second: second);
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

/// Unwraps Weibo redirect wrappers (`sinaurl`, `openapp`, `share.api.weibo.cn`,
/// `sinaweibo://`) to the underlying HTTP/HTTPS destination when available.
String? unwrapWeiboRedirectUrl(String value) {
  var current = value.trim();
  if (current.isEmpty || current.length > 4096) return null;
  for (var hop = 0; hop < 4; hop++) {
    final uri = Uri.tryParse(webUrl(current) ?? current);
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    if (scheme == 'sinaweibo') {
      final params = _safeQueryParams(uri);
      final target = params['url'] ?? params['u'] ?? params['scheme'];
      if (target != null && target.trim().isNotEmpty) {
        current = target.trim();
        continue;
      }
      if (host == 'detail' || host == 'status' || host == 'mblog') {
        final postId = params['mblogid'] ?? params['id'] ?? params['mid'];
        if (postId != null &&
            (isChatNumericId20(postId) || isChatBase62Slug(postId))) {
          return 'https://m.weibo.cn/detail/$postId';
        }
      } else if (host == 'userinfo' || host == 'user') {
        final uid = params['uid'];
        if (isChatNumericId20(uid)) {
          return 'https://m.weibo.cn/u/$uid';
        }
      } else if (host == 'live' || host == 'wblive') {
        final liveId = params['live_id'] ?? params['id'];
        if (liveId != null && _liveIdPattern.hasMatch(liveId)) {
          return 'https://weibo.com/l/wblive/p/show/$liveId';
        }
      }
      return null;
    }
    if (scheme != 'http' && scheme != 'https') return null;
    final path = uri.path.toLowerCase();
    if ((const {'weibo.cn', 'm.weibo.cn', 'weibo.com', 'www.weibo.com'}
                .contains(host) &&
            (path == '/sinaurl' ||
                path.startsWith('/sinaurl/') ||
                path == '/openapp')) ||
        const {'share.api.weibo.cn', 'mapp.api.weibo.cn', 'open.weibo.com'}
            .contains(host)) {
      final params = _safeQueryParams(uri);
      final target = params['u'] ??
          params['toasturl'] ??
          params['url'] ??
          params['target'] ??
          params['scheme'];
      if (target != null &&
          target.trim().isNotEmpty &&
          target.trim() != current) {
        current = target.trim();
        continue;
      }
    }
    return webUrl(current);
  }
  return webUrl(current);
}

bool isCanonicalWeiboChatUrl(String url) {
  if (sharedWeiboPostId(url) != null || sharedWeiboProfileId(url) != null) {
    return true;
  }
  final uri = Uri.tryParse(url);
  return uri != null && weiboLiveIdFromUri(uri) != null;
}

bool isWeiboShortenerChatUrl(String url) =>
    isWeiboShortenerUri(Uri.tryParse(url));

bool isWeiboShortenerUri(Uri? uri) {
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) return false;
  final host = uri.host;
  return host == 't.cn' ||
      (const {'weibo.cn', 'm.weibo.cn', 'weibo.com', 'www.weibo.com'}
              .contains(host) &&
          uri.path.toLowerCase().startsWith('/sinaurl')) ||
      (const {'mapp.api.weibo.cn', 'share.api.weibo.cn'}.contains(host) &&
          _weiboFxShortPath.hasMatch(uri.path));
}

String? normalizedChatWebUrl(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed.length > 4096) return null;
  final web = webUrl(trimmed);
  return unwrapWeiboRedirectUrl(web ?? trimmed) ?? web;
}

bool isInlineChatRef(String url, String title) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !const {'weibo.com', 'www.weibo.com', 'm.weibo.cn'}.contains(uri.host)) {
    return false;
  }
  if (uri.path.startsWith('/n/') || uri.path.startsWith('/k/')) return true;
  final label = plainText(title).trim();
  if (uri.path.startsWith('/u/')) {
    return label.startsWith('@') || label.startsWith('%40');
  }
  return uri.path == '/search' &&
      (label.startsWith('#') || label.startsWith('%23')) &&
      (_safeQueryParams(uri)['containerid']?.startsWith('100103') ?? false);
}

bool isInlineChatReferenceLink(String url, String title) {
  final target = normalizedChatWebUrl(url);
  return target != null && isInlineChatRef(target, title);
}

String? shortenerCanonicalChatKey(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !isWeiboShortenerUri(uri)) return null;
  if (_weiboFxShortPath.hasMatch(uri.path) && uri.host != 't.cn') {
    return 'fx:${uri.host.toLowerCase()}${uri.path.toLowerCase()}';
  }
  if (uri.host.toLowerCase() == 't.cn') {
    try {
      final seg = uri.pathSegments.where((s) => s.isNotEmpty).firstOrNull;
      return seg == null ? null : 't.cn/$seg';
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
  return 'sinaurl:${uri.path.toLowerCase()}${uri.hasQuery ? '?${uri.query}' : ''}';
}

String chatLinkDedupKey(String value) {
  final url = normalizedChatWebUrl(value) ?? value.trim();
  final postId = sharedWeiboPostId(url);
  if (postId != null) return 'post:$postId';
  final profileId = sharedWeiboProfileId(url);
  if (profileId != null) return 'profile:$profileId';
  final uri = Uri.tryParse(url);
  if (uri != null) {
    final liveId = weiboLiveIdFromUri(uri);
    if (liveId != null) return 'live:$liveId';
    final shortKey = shortenerCanonicalChatKey(url);
    if (shortKey != null) return 'short:$shortKey';
    if ((uri.scheme == 'http' || uri.scheme == 'https') && !uri.hasPort) {
      return 'web://${uri.host.toLowerCase()}${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}${uri.hasFragment ? '#${uri.fragment}' : ''}';
    }
  }
  return url;
}

Iterable<String> extractChatUrlsInText(String text) sync* {
  for (final match in _urlPattern.allMatches(text)) {
    final cleaned = match[0]!.replaceFirst(_trailingPunctuation, '');
    if (cleaned.isEmpty) continue;
    final lower = cleaned.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('sinaweibo://')) {
      yield cleaned;
    } else {
      yield 'https://$cleaned';
    }
  }
}

/// Return the first recognizable Weibo status URL in share copy.
({String id, String slug})? firstSharedWeiboPost(String text) {
  for (final url in extractChatUrlsInText(text)) {
    if (_sharedWeiboPost(url) case final post?) return post;
  }
  return null;
}

/// Numeric profile links that can open the native Weibo profile page.
String? sharedWeiboProfileId(String value) {
  final target = unwrapWeiboRedirectUrl(value) ?? value;
  final uri = Uri.tryParse(target);
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.port != (uri.scheme == 'https' ? 443 : 80) ||
      !const {'m.weibo.cn', 'weibo.com', 'www.weibo.com'}.contains(uri.host)) {
    return null;
  }
  final segments = _nonEmptyPathSegmentsUpToTwo(uri);
  if (segments == null) return null;
  final second = segments.second;
  if (second == null) {
    return isChatNumericUid5To20(segments.first) ? segments.first : null;
  }
  if (segments.first != 'u' &&
      !(uri.host == 'm.weibo.cn' && segments.first == 'profile')) {
    return null;
  }
  return isChatNumericId20(second) ? second : null;
}

/// Convert the public link's base-62 slug to the decimal ID used by statuses/show.
String? sharedWeiboPostId(String value) => _sharedWeiboPost(value)?.id;

({String id, String slug})? _sharedWeiboPost(String value) {
  final target = unwrapWeiboRedirectUrl(value) ?? value;
  final uri = Uri.tryParse(target);
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.port != (uri.scheme == 'https' ? 443 : 80)) return null;
  if (uri.host == 'share.api.weibo.cn') {
    final params = _safeQueryParams(uri);
    final qid = params['weibo_id'] ?? params['id'] ?? params['mid'];
    if (isChatNumericId20(qid)) {
      return (id: qid!, slug: qid);
    }
    if (qid != null) {
      final decoded = _decodeBase62PostSlug(qid);
      if (decoded != null) return decoded;
    }
    final match = _shareHtmlPath.firstMatch(uri.path);
    if (match != null) {
      final id = match.group(1)!;
      return (id: id, slug: id);
    }
    return null;
  }
  if (!const {'m.weibo.cn', 'weibo.com', 'www.weibo.com'}.contains(uri.host)) {
    return null;
  }
  final segments = _nonEmptyPathSegmentsUpToTwo(uri);
  if (segments == null) return null;
  final second = segments.second;
  if (second == null) {
    if (!const {'detail', 'status', 'statuses'}.contains(segments.first))
      return null;
    final params = _safeQueryParams(uri);
    final qid = params['id'] ?? params['mid'] ?? params['mblogid'];
    if (qid == null || qid.isEmpty) return null;
    if (isChatNumericId20(qid)) {
      return (id: qid, slug: qid);
    }
    return _decodeBase62PostSlug(qid);
  }
  final prefix = segments.first;
  if (prefix == 'p') {
    final match = _weiboPageStatusToken.firstMatch(second);
    if (match == null || !isChatNumericUid5To20(match.group(1))) return null;
    final slug = match.group(2)!;
    if (isChatNumericId20(slug)) return (id: slug, slug: slug);
    return _decodeBase62PostSlug(slug);
  }
  if (!const {'detail', 'status', 'statuses'}.contains(prefix) &&
      !_isDigits20(prefix)) {
    return null;
  }
  if (isChatNumericId20(second)) return (id: second, slug: second);
  return _decodeBase62PostSlug(second);
}

String? encodeWeiboPostSlug(String id) {
  if (!isChatNumericId20(id)) return null;
  var result = '';
  for (var end = id.length; end > 0; end -= 7) {
    final start = end > 7 ? end - 7 : 0;
    var number = int.parse(id.substring(start, end));
    var chunk = '';
    do {
      chunk = _postSlugAlphabet[number % 62] + chunk;
      number ~/= 62;
    } while (number > 0);
    result = (start > 0 ? chunk.padLeft(4, '0') : chunk) + result;
  }
  return result;
}

String? weiboNativeChatPostUrl({required String postId, String? authorUid}) {
  final uid = authorUid?.trim();
  if (!isChatNumericId20(uid)) return null;
  final slug = encodeWeiboPostSlug(postId.trim());
  return slug == null ? null : 'http://weibo.com/$uid/$slug';
}

({String id, String slug})? _decodeBase62PostSlug(String slug) {
  if (!isChatBase62Slug(slug)) return null;
  var result = '';
  for (var end = slug.length; end > 0; end -= 4) {
    final start = end > 4 ? end - 4 : 0;
    var number = 0;
    for (var i = start; i < end; i++) {
      number = number * 62 + _base62DigitValue(slug.codeUnitAt(i));
    }
    if (start > 0 && number >= 10000000) return null;
    result = (start == 0 ? '$number' : '$number'.padLeft(7, '0')) + result;
  }
  return isChatNumericId20(result) ? (id: result, slug: slug) : null;
}

/// Deep-link URIs for jumping to the matching conversation in the official
/// Weibo client when a DM link cannot be parsed natively in-app.
List<Uri> officialWeiboChatUris({required String id, required bool group}) {
  final trimmed = id.trim();
  if (trimmed.isEmpty) return const [];
  if (group) {
    return [
      Uri(
          scheme: 'sinaweibo',
          host: 'groupchat',
          queryParameters: {'gid': trimmed}),
      Uri(
          scheme: 'sinaweibo',
          host: 'messagelist',
          queryParameters: {'gid': trimmed}),
    ];
  }
  return [
    Uri(
        scheme: 'sinaweibo',
        host: 'messagelist',
        queryParameters: {'uid': trimmed}),
    Uri(scheme: 'sinaweibo', host: 'chat', queryParameters: {'uid': trimmed}),
  ];
}
