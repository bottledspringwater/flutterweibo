import 'dart:io' show HttpHeaders;

import 'package:flutter/foundation.dart' show TargetPlatform;

final _leadingDot = RegExp(r'^\.');

enum WeiboSite {
  mobile('m.weibo.cn', 'weibo.cn', '移动微博'),
  desktop('weibo.com', 'weibo.com', '桌面微博');

  const WeiboSite(this.host, this.cookieDomain, this.label);
  final String host;
  final String cookieDomain;
  final String label;
  String get origin => 'https://$host/';
  bool acceptsDomain(String? domain) {
    final value = domain?.replaceFirst(_leadingDot, '') ?? host;
    return value == host || value == cookieDomain;
  }

  static const desktopUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36';
  static const mobileUserAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
  static const acceptLanguage = 'zh-CN,zh;q=0.9';

  /// Safari "Request Desktop Website" UA, matching iOS WKWebView's engine.
  static const safariDesktopUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15';
  static const _fallbackChromiumMajor = 134;
  static final _chromeMajor = RegExp(r'Chrome/(\d+)\.');

  /// A desktop-mode UA that matches the engine actually rendering/fetching:
  /// Android System WebView (Chromium) or Apple WebKit.
  static String desktopUserAgentFor({
    required TargetPlatform platform,
    String? systemWebViewUserAgent,
  }) {
    switch (platform) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return safariDesktopUserAgent;
      case TargetPlatform.android:
        final major =
            _chromeMajor.firstMatch(systemWebViewUserAgent ?? '')?.group(1) ??
                '$_fallbackChromiumMajor';
        return 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$major.0.0.0 Safari/537.36';
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return desktopUserAgent;
    }
  }

  static bool _sameSite(String a, String b) {
    bool under(String host, String domain) =>
        host == domain || host.endsWith('.$domain');
    for (final domain in const ['weibo.com', 'weibo.cn']) {
      if (under(a, domain) && under(b, domain)) return true;
    }
    return false;
  }

  /// Fetch metadata and (Chromium-only) client hints coherent with [userAgent].
  static void applyBrowserFetchHeaders(
    HttpHeaders headers, {
    required String userAgent,
    required Uri target,
    required Uri referer,
    required bool isNavigation,
  }) {
    final site = target.host == referer.host
        ? 'same-origin'
        : _sameSite(target.host, referer.host)
            ? 'same-site'
            : 'cross-site';
    headers.set('Sec-Fetch-Site', site);
    headers.set('Sec-Fetch-Mode', isNavigation ? 'navigate' : 'cors');
    headers.set('Sec-Fetch-Dest', isNavigation ? 'document' : 'empty');
    if (isNavigation) headers.set('Sec-Fetch-User', '?1');
    final major = _chromeMajor.firstMatch(userAgent)?.group(1);
    if (major == null) return;
    headers.set('sec-ch-ua',
        '"Chromium";v="$major", "Not:A-Brand";v="24", "Google Chrome";v="$major"');
    headers.set('sec-ch-ua-mobile', userAgent.contains('Mobile') ? '?1' : '?0');
    headers.set(
        'sec-ch-ua-platform',
        userAgent.contains('Android')
            ? '"Android"'
            : userAgent.contains('Linux')
                ? '"Linux"'
                : '"macOS"');
  }
}
