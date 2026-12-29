import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import 'native_cookie_access.dart';
import 'weibo_site.dart';

/// Returns whether a cookie value represents deletion or emptiness.
bool isDeletedCookieValue(String value) =>
    value.isEmpty || value.toLowerCase() == 'deleted';

/// Resolves the cookie's effective expiration timestamp in epoch milliseconds.
int? cookieExpiresMs(io.Cookie cookie) {
  final age = cookie.maxAge;
  if (age == null) return cookie.expires?.millisecondsSinceEpoch;
  return age <= 0
      ? 0
      : DateTime.now().add(Duration(seconds: age)).millisecondsSinceEpoch;
}

/// Creates a detached [Cookie] copy, optionally overriding [domain].
Cookie cloneWebViewCookie(Cookie cookie, {String? domain}) => Cookie(
      name: cookie.name,
      value: cookie.value,
      domain: domain ?? cookie.domain,
      path: cookie.path,
      expiresDate: cookie.expiresDate,
      isSecure: cookie.isSecure,
      isHttpOnly: cookie.isHttpOnly,
      isSessionOnly: cookie.isSessionOnly,
      sameSite: cookie.sameSite,
    );

/// Checks whether [cookie] is non-deleted, scoped to [site], and unexpired.
bool isUsableSessionCookie(Cookie cookie, WeiboSite site, {int? nowMs}) {
  if (isDeletedCookieValue('${cookie.value}')) return false;
  if (!site.acceptsDomain(cookie.domain)) return false;
  if (cookie.path != null && cookie.path != '/') return false;
  final expires = cookie.expiresDate;
  if (expires == null) return true;
  return expires > (nowMs ?? DateTime.now().millisecondsSinceEpoch);
}

/// Preserves previously known attributes when older WebViews return sparse cookies.
List<Cookie> mergeKnownCookieMetadata(
  List<Cookie> native,
  List<Cookie> knownCookies,
  WeiboSite site, {
  int? nowMs,
}) {
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final merged = <Cookie>[];
  for (final cookie in native) {
    var candidate = cookie;
    final missingCoreAttrs = cookie.isSessionOnly == null &&
        (cookie.domain == null || cookie.path == null);
    final missingUnexpiredExpiry = cookie.expiresDate == null;
    if (missingCoreAttrs || missingUnexpiredExpiry) {
      for (final known in knownCookies) {
        if (known.name == cookie.name &&
            known.value == cookie.value &&
            (cookie.domain == null || known.domain == cookie.domain)) {
          final preserveKnownExpiry =
              known.expiresDate != null && known.expiresDate! > now;
          final resolvedExpires = cookie.expiresDate ??
              (missingCoreAttrs || preserveKnownExpiry
                  ? known.expiresDate
                  : null);
          candidate = Cookie(
            name: cookie.name,
            value: cookie.value ?? known.value,
            domain: cookie.domain ?? known.domain,
            path: cookie.path ?? known.path,
            expiresDate: resolvedExpires,
            isSecure: cookie.isSecure ?? known.isSecure,
            isHttpOnly: cookie.isHttpOnly ?? known.isHttpOnly,
            isSessionOnly: missingUnexpiredExpiry && preserveKnownExpiry
                ? false
                : (cookie.isSessionOnly ?? known.isSessionOnly),
            sameSite: cookie.sameSite ?? known.sameSite,
          );
          break;
        }
      }
    }
    if (isUsableSessionCookie(candidate, site, nowMs: now)) {
      merged.add(candidate);
    }
  }
  return merged;
}

class SessionSnapshot {
  const SessionSnapshot(
      {required this.cookieHeader,
      required this.userAgent,
      required this.generation,
      this.xsrfToken});

  final String cookieHeader;
  final String userAgent;
  final String? xsrfToken;
  final int generation;
}

abstract class SessionCookieStore {
  Future<List<Cookie>> read(InAppWebViewController? controller);
  Future<String> userAgent();
  Future<void> write(io.Cookie cookie);
  Future<void> restoreCookie(Cookie cookie) async {
    if (isDeletedCookieValue('${cookie.value}')) return;
    final restored = io.Cookie(cookie.name, '${cookie.value}')
      ..domain = cookie.domain
      ..path = cookie.path ?? '/'
      ..secure = cookie.isSecure ?? true
      ..httpOnly = cookie.isHttpOnly ?? false;
    if (cookie.expiresDate case final expires?) {
      restored.expires = DateTime.fromMillisecondsSinceEpoch(expires);
    }
    await write(restored);
  }

  Future<bool> clear();
}

class NativeSessionCookieStore extends SessionCookieStore {
  NativeSessionCookieStore({this.site = WeiboSite.mobile});
  final WeiboSite site;
  WebUri get _url => WebUri(site.origin);
  static const crossSubdomainAuthCookies = {
    'SUB',
    'SUBP',
    'ALF',
    'SCF',
    'ALC',
    'SSOLoginState',
    'SSO',
    'SUP',
    'SUS',
  };

  String? effectiveCookieDomain(String name, String? rawDomain) {
    if (crossSubdomainAuthCookies.contains(name)) {
      final lower = rawDomain?.trim().toLowerCase();
      final clean =
          lower != null && lower.startsWith('.') ? lower.substring(1) : lower;
      if (clean == null || clean.isEmpty || clean == site.cookieDomain) {
        return '.${site.cookieDomain}';
      }
    }
    return rawDomain;
  }

  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async {
    final cookies =
        await readNativeCookiesWithWarmup(_url, controller: controller);
    if (controller == null) return cookies;
    List<Cookie>? normalized;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final (index, cookie) in cookies.indexed) {
      if (isDeletedCookieValue('${cookie.value}') ||
          (cookie.expiresDate != null && cookie.expiresDate! <= now) ||
          !crossSubdomainAuthCookies.contains(cookie.name) ||
          cookie.domain?.startsWith('.') == true) continue;
      final domain = effectiveCookieDomain(cookie.name, cookie.domain);
      if (domain == cookie.domain) continue;
      try {
        await restoreCookie(cookie);
        (normalized ??= cookies.toList())[index] =
            cloneWebViewCookie(cookie, domain: domain);
      } catch (_) {
        // Keep the original login cookie if promotion is unavailable.
      }
    }
    return normalized ?? cookies;
  }

  @override
  Future<String> userAgent() async {
    if (site != WeiboSite.desktop) {
      try {
        final ua = await InAppWebViewController.getDefaultUserAgent();
        if (ua.trim().isNotEmpty) return ua;
      } catch (_) {
        // Fall back to the platform mobile UA if WebView init fails at startup.
      }
      return WeiboSite.mobileUserAgent;
    }
    String? defaultUa;
    try {
      defaultUa = await InAppWebViewController.getDefaultUserAgent();
    } catch (_) {
      // Fall back to the platform's default desktop engine version.
    }
    return WeiboSite.desktopUserAgentFor(
        platform: defaultTargetPlatform, systemWebViewUserAgent: defaultUa);
  }

  @override
  Future<void> write(io.Cookie cookie) async {
    final expiresDate = cookieExpiresMs(cookie);
    if (isDeletedCookieValue(cookie.value) ||
        (expiresDate != null &&
            expiresDate <= DateTime.now().millisecondsSinceEpoch)) {
      for (final domain in {cookie.domain, '.${site.cookieDomain}', null}) {
        try {
          await CookieManager.instance().deleteCookie(
              url: _url,
              name: cookie.name,
              domain: domain,
              path: cookie.path ?? '/');
        } catch (_) {
          // Try each scope independently, even if the first deletion failed.
        }
      }
      return;
    }

    final stored = await CookieManager.instance().setCookie(
      url: _url,
      name: cookie.name,
      value: cookie.value,
      domain: effectiveCookieDomain(cookie.name, cookie.domain),
      path: cookie.path ?? '/',
      expiresDate: expiresDate,
      maxAge: cookie.maxAge,
      isSecure: cookie.secure,
      isHttpOnly: cookie.httpOnly,
    );
    if (!stored) {
      throw const FeedException(Copy.unableToRestoreWebviewCookiesYourSaved);
    }
  }

  @override
  Future<void> restoreCookie(Cookie cookie) async {
    if (isDeletedCookieValue('${cookie.value}')) return;
    final stored = await CookieManager.instance().setCookie(
        url: _url,
        name: cookie.name,
        value: '${cookie.value}',
        domain: effectiveCookieDomain(cookie.name, cookie.domain),
        path: cookie.path ?? '/',
        expiresDate: cookie.expiresDate,
        isSecure: cookie.isSecure ?? true,
        isHttpOnly: cookie.isHttpOnly,
        sameSite: cookie.sameSite);
    if (!stored) {
      throw const FeedException(Copy.unableToRestoreWebviewCookiesYourSaved);
    }
  }

  @override
  Future<bool> clear() async {
    // Android's callback is false when the jar was already empty, not an error.
    await CookieManager.instance().deleteAllCookies();
    return (await read(null)).isEmpty;
  }
}
