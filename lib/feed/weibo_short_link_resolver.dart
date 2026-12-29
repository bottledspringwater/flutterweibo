import 'dart:convert';
import 'dart:io';

import '../session/weibo_site.dart';
import 'feed_data.dart';

final _fxShortPath = RegExp(
  r'^/fx/[A-Za-z0-9_-]{6,64}(?:\.html)?$',
  caseSensitive: false,
);
final _metaRefreshRedirect = RegExp(
  r'''<meta[^>]+http-equiv=["']?refresh["']?[^>]+content=["'][^"']*url=([^"'\s>]+)''',
  caseSensitive: false,
);
final _jsLocationRedirect = RegExp(
  r'''(?:location\.replace|window\.location(?:\.href)?\s*=|location\.href\s*=)\s*\(?\s*["']([^"']+)["']''',
  caseSensitive: false,
);

Future<String?> _readRedirect(HttpClientResponse response) async {
  const limit = 16 * 1024;
  final bytes = <int>[];
  await for (final chunk in response) {
    bytes.addAll(chunk.take(limit - bytes.length));
    if (bytes.length == limit) break;
  }
  final html = utf8.decode(bytes, allowMalformed: true);
  final match = _metaRefreshRedirect.firstMatch(html) ??
      _jsLocationRedirect.firstMatch(html);
  return match?.group(1)?.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
}

bool _isShortOrSinaurlUri(Uri uri) {
  if (!const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort) return false;
  final host = uri.host.toLowerCase();
  if (const {'mapp.api.weibo.cn', 'share.api.weibo.cn'}.contains(host) &&
      _fxShortPath.hasMatch(uri.path)) return true;
  if (host == 't.cn') return true;
  return const {'weibo.cn', 'm.weibo.cn', 'weibo.com', 'www.weibo.com'}
          .contains(host) &&
      uri.path.toLowerCase().startsWith('/sinaurl');
}

/// Resolves a Weibo short URL (max 5 redirect hops) without
/// executing HTML/JS.
Future<Uri?> resolveWeiboShortLinkRedirect(
  Uri uri, {
  required HttpClient Function() clientFactory,
  required Duration timeout,
}) async {
  if (!_isShortOrSinaurlUri(uri)) return uri;
  final client = clientFactory();
  try {
    var current = uri.replace(scheme: 'https');
    final seen = <Uri>{};
    for (var hop = 0; hop < 5; hop++) {
      if (!seen.add(current)) return null;
      final request = await client.getUrl(current).timeout(timeout);
      request.followRedirects = false;
      request.headers
          .set(HttpHeaders.userAgentHeader, WeiboSite.mobileUserAgent);
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      request.headers.set(HttpHeaders.refererHeader, 'https://m.weibo.cn/');
      final response = await request.close().timeout(timeout);
      const redirects = {301, 302, 303, 307, 308};
      String? location;
      if (response.statusCode == HttpStatus.ok &&
          const {null, 'text/html', 'text/plain', 'application/xhtml+xml'}
              .contains(response.headers.contentType?.mimeType)) {
        location = await _readRedirect(response).timeout(timeout);
      } else {
        if (redirects.contains(response.statusCode)) {
          location = response.headers.value(HttpHeaders.locationHeader);
        }
        await response.listen((_) {}).cancel();
      }
      if (location == null || location.isEmpty) return null;
      final resolvedNext = current.resolve(location);
      if (webUrl(resolvedNext.toString()) == null ||
          _isBlockedHost(resolvedNext.host)) {
        return null;
      }
      final unwrapped = unwrapWeiboInlineRedirectUrl(resolvedNext.toString());
      final next = unwrapped != null
          ? (Uri.tryParse(unwrapped) ?? resolvedNext)
          : resolvedNext;
      if (webUrl(next.toString()) == null ||
          _isBlockedHost(next.host) ||
          !const {'http', 'https'}.contains(next.scheme)) return null;
      current = next.replace(scheme: 'https');
      if (!_isShortOrSinaurlUri(current)) {
        return current;
      }
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

bool _isBlockedHost(String host) {
  final lower = host.toLowerCase();
  return lower == 'localhost' ||
      lower == '127.0.0.1' ||
      lower == '::1' ||
      lower == '0.0.0.0' ||
      lower.endsWith('.local');
}
