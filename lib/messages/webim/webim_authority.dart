import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;

import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../session/web_session.dart';
import '../../session/weibo_site.dart';
import 'webim_transport.dart';
import 'webim_models.dart';

final _cookieNameToken = RegExp(r'^[!#$%&\x27*+\-.^_`|~0-9a-zA-Z]+$');
final _cookieValueForbidden = RegExp(r'[\x00-\x20\x7f;]');

bool _matchesAllowedCookieDomain(String? rawDomain) {
  if (rawDomain == null) return true;
  final trimmed = rawDomain.startsWith('.') ? rawDomain.substring(1) : rawDomain;
  if (trimmed.length == 9) return trimmed.toLowerCase() == 'weibo.com';
  if (trimmed.length == 13) return trimmed.toLowerCase() == 'api.weibo.com';
  return false;
}

bool _hasSubCookie(List<web.Cookie> cookies) {
  for (final cookie in cookies) {
    if (cookie.name == 'SUB') return true;
  }
  return false;
}

/// Account/session guard for one WebIM transport: checks that the logged-in
/// account, session generation and scoped cookies have not changed, and
/// owns the short-lived verified-identity cache.
class WebImAuthority {
  WebImAuthority({
    required this.session,
    required String? Function() owner,
    required Future<List<web.Cookie>> Function(Uri) cookiesFor,
  })  : _owner = owner,
        _cookiesFor = cookiesFor;

  final WebSession session;
  final String? Function() _owner;
  final Future<List<web.Cookie>> Function(Uri) _cookiesFor;

  bool disposed = false;
  WebImCachedIdentity? cachedIdentity;

  String? get owner => _owner();

  void current(String uid, int generation) {
    if (disposed ||
        session.site != WeiboSite.desktop ||
        _owner() != uid ||
        session.generation != generation) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
  }

  Future<WebImJar> jar(Uri uri, String uid, int generation) async {
    Future<List<web.Cookie>> readScoped() async {
      final List<web.Cookie> cookies;
      try {
        cookies = await _cookiesFor(uri).timeout(webImTimeout);
      } catch (_) {
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      return cookies.where((cookie) {
        final path = cookie.path ?? '/';
        return WebSession.hasCookieValue(cookie) &&
            _matchesAllowedCookieDomain(cookie.domain) &&
            (uri.path == path ||
                (uri.path.startsWith(path) &&
                    (path.endsWith('/') ||
                        uri.path.startsWith('/', path.length)))) &&
            (cookie.expiresDate == null || cookie.expiresDate! > now);
      }).toList();
    }

    var scoped = await readScoped();
    current(uid, generation);
    if (!_hasSubCookie(scoped) &&
        session.canOpenContent &&
        session.loginFingerprint != null) {
      await session.restore();
      current(uid, generation);
      scoped = await readScoped();
      current(uid, generation);
      if (!_hasSubCookie(scoped) &&
          session.canOpenContent &&
          session.loginFingerprint != null) {
        await session.reassertKnownCookies();
        current(uid, generation);
        await session.restore();
        current(uid, generation);
        scoped = await readScoped();
        current(uid, generation);
      }
    }
    if (!_hasSubCookie(scoped)) {
      cachedIdentity = null;
      session.reportAuthenticationRejection(generation);
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    for (final cookie in scoped) {
      if (!_cookieNameToken.hasMatch(cookie.name) ||
          _cookieValueForbidden.hasMatch('${cookie.value}')) {
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      }
    }
    final entries = [
      for (final c in scoped)
        jsonEncode([
          c.name,
          '${c.value}',
          c.domain,
          c.path,
          c.expiresDate,
          c.isSecure,
        ]),
    ]..sort();
    scoped.sort((a, b) => a.name.compareTo(b.name));
    final header = StringBuffer();
    for (var i = 0; i < scoped.length; i++) {
      if (i > 0) header.write('; ');
      final c = scoped[i];
      header
        ..write(c.name)
        ..write('=')
        ..write(c.value);
    }
    return WebImJar(header.toString(),
        sha256.convert(utf8.encode(entries.join('\n'))).toString());
  }

  Future<void> guard(WebImContext context, Uri uri) async {
    current(context.uid, context.generation);
    final jar = await this.jar(uri, context.uid, context.generation);
    current(context.uid, context.generation);
    if (jar.fingerprint != context.jar.fingerprint) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
  }
}
