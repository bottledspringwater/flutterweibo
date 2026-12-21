import '../l10n/copy.dart';
import 'dart:async';
import 'request_scheduler.dart';
import 'dart:convert';
import 'dart:io' as io;

import 'package:crypto/crypto.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../feed/feed_data.dart';
import 'cookie_backup.dart';
import 'weibo_site.dart';

bool _isDeletedCookieValue(String value) =>
    value.isEmpty || value.toLowerCase() == 'deleted';

int? _cookieExpiresMs(io.Cookie cookie) {
  final age = cookie.maxAge;
  if (age == null) return cookie.expires?.millisecondsSinceEpoch;
  return age <= 0
      ? 0
      : DateTime.now().add(Duration(seconds: age)).millisecondsSinceEpoch;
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
    if (_isDeletedCookieValue('${cookie.value}')) return;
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
      final clean =
          rawDomain?.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');
      if (clean == null || clean.isEmpty || clean == site.cookieDomain)
        return '.${site.cookieDomain}';
    }
    return rawDomain;
  }

  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async {
    final cookies = await CookieManager.instance()
        .getCookies(url: _url, webViewController: controller);
    if (controller == null) return cookies;
    final normalized = cookies.toList();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final (index, cookie) in cookies.indexed) {
      if (_isDeletedCookieValue('${cookie.value}') ||
          (cookie.expiresDate != null && cookie.expiresDate! <= now) ||
          !crossSubdomainAuthCookies.contains(cookie.name) ||
          cookie.domain?.startsWith('.') == true) continue;
      final domain = effectiveCookieDomain(cookie.name, cookie.domain);
      if (domain == cookie.domain) continue;
      try {
        await restoreCookie(cookie);
        normalized[index] =
            Cookie.fromMap({...cookie.toMap(), 'domain': domain})!;
      } catch (_) {
        // Keep the original login cookie if promotion is unavailable.
      }
    }
    return normalized;
  }

  @override
  Future<String> userAgent() async {
    if (site != WeiboSite.desktop) {
      return InAppWebViewController.getDefaultUserAgent();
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
    final expiresDate = _cookieExpiresMs(cookie);
    if (_isDeletedCookieValue(cookie.value) ||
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
    if (!stored)
      throw const FeedException(Copy.unableToRestoreWebviewCookiesYourSaved);
  }

  @override
  Future<void> restoreCookie(Cookie cookie) async {
    if (_isDeletedCookieValue('${cookie.value}')) return;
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
    if (!stored)
      throw const FeedException(Copy.unableToRestoreWebviewCookiesYourSaved);
  }

  @override
  Future<bool> clear() async {
    // Android's callback is false when the jar was already empty, not an error.
    await CookieManager.instance().deleteAllCookies();
    return (await read(null)).isEmpty;
  }
}

/// Native cookies plus a secure backup for cookies lost on process/device exit.
class WebSession extends ChangeNotifier {
  WebSession(
      {this.requestScope,
      SessionCookieStore? store,
      CookieBackup? backup,
      this.site = WeiboSite.mobile})
      : _store = store ?? NativeSessionCookieStore(site: site),
        _backup = backup ?? (store == null ? SecureCookieBackup(site) : null);
  final WeiboSite site;
  final RequestScope? requestScope;
  late final _localScheduler = RequestScheduler();
  RequestScheduler get requests => requestScope?.current ?? _localScheduler;
  final CookieBackup? _backup;
  bool _hydrated = false;
  bool persistenceFailed = false;
  final SessionCookieStore _store;
  List<Cookie> _cookies = [];
  List<Cookie> _knownCookies = [];
  String? _userAgent;
  int _generation = 0;
  int _webFlows = 0;
  int _clearRevision = 0;
  bool _requiresClear = false;
  bool _needsRestore = true;
  bool _disposed = false;
  bool restoreFailed = false;
  Future<void> _writes = Future.value();
  String status = '正在读取本应用已有的网页会话…';

  bool get hasCookies => _cookies.isNotEmpty;
  bool get canOpenContent => !_disposed && !_requiresClear && _webFlows == 0;
  bool get isReadyForRequests =>
      _hydrated &&
      !_needsRestore &&
      !restoreFailed &&
      canOpenContent &&
      hasCookies &&
      _userAgent != null;
  String? get loginFingerprint =>
      canOpenContent ? fingerprint(_cookies.where(_usable)) : null;

  static String? fingerprint(Iterable<Cookie> cookies) {
    final login = cookies.where((cookie) => cookie.name == 'SUB').firstOrNull;
    if (login == null || '${login.value}'.isEmpty) return null;
    return sha256.convert(utf8.encode('${login.value}')).toString();
  }

  // Only export a jar from the current generation. Include response updates
  // when they still belong to the verified credential.
  List<Cookie> exportCookies() {
    if (!canOpenContent) return const [];
    final cookies =
        fingerprint(_knownCookies.where(_usable)) == loginFingerprint
            ? _knownCookies
            : _cookies;
    return List.unmodifiable(cookies
        .where(_usable)
        .map((cookie) => Cookie.fromMap(cookie.toMap())!));
  }

  /// Called inside a coordinated web flow after both native jars are cleared.
  Future<void> installCookies(List<Cookie> cookies) {
    if (_webFlows == 0 || _requiresClear || _disposed) {
      throw StateError('Cookie install requires a cleared web flow');
    }
    final generation = _generation;
    final operation = _writes.then((_) async {
      void check() {
        if (_disposed || generation != _generation || _requiresClear) {
          throw StateError('Cookie install superseded');
        }
      }

      check();
      final usable = cookies.where(_usable).toList();
      for (final cookie in usable) {
        await _store.restoreCookie(cookie);
        check();
      }
      await _backup?.write(usable);
      check();
      _hydrated = true;
      _knownCookies = usable;
    });
    _writes = operation;
    return operation;
  }

  int get cookieCount => _cookies.length;
  int get generation => _generation;

  /// The UA restored with the session, which also drives explicit requests.
  String? get userAgent => _userAgent;

  /// The UA a login WebView should present so later API calls stay coherent.
  Future<String> resolveUserAgent() async =>
      _userAgent ?? await _store.userAgent();
  VoidCallback? onAuthenticationRejected;

  void reportAuthenticationRejection(int generation) {
    if (!_disposed && _generation == generation && _webFlows == 0) {
      onAuthenticationRejected?.call();
    }
  }

  Future<void> beginWebFlow({
    bool clearExisting = false,
    Future<void>? beforeClear,
  }) async {
    _generation++;
    _webFlows++;
    status = '正在准备网页会话…';
    if (!_disposed) notifyListeners();
    if (clearExisting) {
      await clear(beforeClear: beforeClear);
    } else {
      await restore();
    }
    // A native write already in progress must finish before the WebView loads.
    await _writes.catchError((Object _) {});
  }

  void endWebFlow({bool deferNotification = false}) {
    if (_webFlows == 0) return;
    _webFlows--;
    _generation++;
    _needsRestore = true;
    if (deferNotification) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    } else if (!_disposed) {
      notifyListeners();
    }
  }

  /// Roll back unverified WebView writes without importing the native jar.
  Future<void> reassertKnownCookies() {
    final generation = _generation;
    if (!canOpenContent) return Future.value();
    return _writes = _writes.catchError((Object _) {}).then((_) async {
      bool current() => canOpenContent && generation == _generation;
      if (!current() || !_hydrated) return;
      final known = _knownCookies.where(_usable);
      // A failed SSO redirect can create a SUB where none existed. Without
      // removing it, the next foreground restore would import that identity.
      if (fingerprint(known) == null) {
        await _store.write(io.Cookie('SUB', '')..maxAge = 0);
      }
      for (final cookie in known) {
        if (!current()) return;
        await _store.restoreCookie(cookie);
      }
    });
  }

  Future<bool> restore({InAppWebViewController? controller}) {
    final generation = _generation;
    final operation = _writes.catchError((Object _) {}).then((_) async {
      bool current() => !_disposed && generation == _generation;
      if (!current()) return false;
      if (_requiresClear) {
        restoreFailed = true;
        return false;
      }
      try {
        if (!_hydrated) {
          final saved = await _backup?.read() ?? <Cookie>[];
          if (!current()) return false;
          _knownCookies = saved;
        }
        final native = await _store.read(null);
        if (!current()) return false;
        final restoredMissing = <Cookie>[];
        if (controller == null && _webFlows == 0) {
          for (final cookie in List<Cookie>.of(_knownCookies)) {
            if (!current()) return false;
            if (!_usable(cookie) ||
                native.any((c) => c.name == cookie.name && _usable(c))) {
              continue;
            }
            await _store.restoreCookie(cookie);
            restoredMissing.add(cookie);
          }
        }
        if (!current()) return false;
        _hydrated = true;
        var cookies = _withKnownMetadata(await _store.read(controller));
        if (controller == null &&
            _webFlows == 0 &&
            restoredMissing.isNotEmpty) {
          // WebKit may acknowledge writes before the next read sees them.
          cookies = [
            ...cookies,
            for (final c in restoredMissing)
              if (_usable(c) && !cookies.any((x) => x.name == c.name)) c,
          ];
        }
        final userAgent = _userAgent ?? await _store.userAgent();
        if (!current()) return false;
        _cookies = cookies;
        _knownCookies = List.of(cookies);
        _userAgent = userAgent;
        _needsRestore = false;
        restoreFailed = false;
        persistenceFailed = false;
        var saveFailed = false;
        try {
          await _backup?.write(cookies);
        } catch (_) {
          saveFailed = true;
        }
        if (!current()) return false;
        persistenceFailed = saveFailed;
        status = persistenceFailed
            ? '会话已读取，但安全保存失败，请重试。'
            : hasCookies
                ? '已自动读取并安全保存会话，登录状态以接口验证为准。'
                : '尚未保存会话，请先登录。';
        notifyListeners();
        return hasCookies;
      } catch (_) {
        if (current()) {
          restoreFailed = true;
          status = '暂时无法读取保存的会话，凭证已保留，请重试。';
          notifyListeners();
        }
        return false;
      }
    });
    _writes = operation.then((_) {});
    return operation;
  }

  // Older Android WebViews return name/value only. Keep any previously known
  // attributes for that exact value instead of erasing its expiration date.
  List<Cookie> _withKnownMetadata(List<Cookie> native) => native
      .map((cookie) {
        if (cookie.isSessionOnly != null ||
            (cookie.domain != null && cookie.path != null)) return cookie;
        final known = _knownCookies.where((c) =>
            c.name == cookie.name &&
            c.value == cookie.value &&
            (cookie.domain == null || c.domain == cookie.domain));
        if (known.isEmpty) return cookie;
        final map = known.first.toMap();
        for (final entry in cookie.toMap().entries) {
          if (entry.value != null) map[entry.key] = entry.value;
        }
        return Cookie.fromMap(map)!;
      })
      .where(_usable)
      .toList();

  SessionSnapshot get snapshot {
    if (!canOpenContent) {
      throw const FeedException(Copy.updatingTheWebSessionReturnToThe,
          needsSession: true);
    }
    if (!hasCookies || _userAgent == null) {
      throw FeedException(Copy.noSavedSessionPleaseLogInFirst,
          needsSession: true);
    }
    final xsrf = _cookies.where((cookie) => cookie.name == 'XSRF-TOKEN');
    return SessionSnapshot(
      cookieHeader:
          _cookies.map((cookie) => '${cookie.name}=${cookie.value}').join('; '),
      userAgent: _userAgent!,
      xsrfToken: xsrf.isEmpty ? null : '${xsrf.first.value}',
      generation: _generation,
    );
  }

  Future<void> acceptResponseCookies(List<io.Cookie> cookies, int generation) {
    if (cookies.isEmpty || _webFlows > 0) return Future.value();
    _writes = _writes.catchError((Object _) {}).then((_) async {
      bool current() =>
          !_disposed &&
          !_requiresClear &&
          _webFlows == 0 &&
          generation == _generation;
      if (!current()) return;
      final priorFingerprint = loginFingerprint;
      var changed = false;
      for (final cookie in cookies) {
        if (!site.acceptsDomain(cookie.domain)) continue;
        if (!current()) return;
        try {
          await _store.write(cookie);
        } catch (_) {
          // A rejected or malformed Set-Cookie must not abort an already-received response.
          continue;
        }
        if (!current()) return;
        changed = true;
        final expiresMs = _cookieExpiresMs(cookie);
        final deleted = _isDeletedCookieValue(cookie.value) ||
            (expiresMs != null &&
                expiresMs <= DateTime.now().millisecondsSinceEpoch);
        _knownCookies.removeWhere((c) => c.name == cookie.name);
        if (!deleted) {
          _knownCookies.add(Cookie(
              name: cookie.name,
              value: cookie.value,
              domain: cookie.domain,
              path: cookie.path ?? '/',
              isSecure: cookie.secure,
              isHttpOnly: cookie.httpOnly,
              expiresDate: expiresMs));
        }
      }
      if (current() && changed) {
        final priorUsable = _cookies.where(_usable).toList();
        final hadSub = priorFingerprint != null;
        final touchedNames = {
          for (final c in cookies)
            if (site.acceptsDomain(c.domain)) c.name,
        };
        var latest = <Cookie>[];
        var readFailed = false;
        try {
          latest = _withKnownMetadata(await _store.read(null));
        } catch (_) {
          // The response was already accepted; keep it in memory and report
          // that the native store could not be verified or persisted.
          readFailed = true;
        }
        if (readFailed) {
          if (!current()) return;
          _cookies = _withKnownMetadata(List<Cookie>.of(_knownCookies));
          persistenceFailed = true;
          if (hadSub && loginFingerprint != priorFingerprint) {
            notifyListeners();
          }
          return;
        }
        final missingPrior = [
          for (final c in priorUsable)
            if (!touchedNames.contains(c.name) &&
                !latest.any((x) => x.name == c.name))
              c,
        ];
        for (final c in missingPrior) {
          if (!current()) return;
          try {
            await _store.restoreCookie(c);
          } catch (_) {
            // Keep the backup so a foreground restore can retry.
          }
        }
        latest = [...missingPrior, ...latest];
        if (current()) {
          _cookies = latest;
          _knownCookies = List.of(latest);
          var saveFailed = false;
          try {
            await _backup?.write(latest);
          } catch (_) {
            saveFailed = true;
          }
          if (current()) {
            persistenceFailed = saveFailed;
            if (hadSub && loginFingerprint != priorFingerprint) {
              notifyListeners();
            }
          }
        }
      }
    });
    return _writes;
  }

  static bool hasCookieValue(Cookie cookie) =>
      !_isDeletedCookieValue('${cookie.value}');

  bool _usable(Cookie cookie) =>
      hasCookieValue(cookie) &&
      site.acceptsDomain(cookie.domain) &&
      (cookie.path == null || cookie.path == '/') &&
      (cookie.expiresDate == null ||
          cookie.expiresDate! > DateTime.now().millisecondsSinceEpoch);

  Future<void> clear({Future<void>? beforeClear}) async {
    final revision = ++_clearRevision;
    _generation++;
    _requiresClear = true;
    _needsRestore = true;
    _cookies = [];
    _knownCookies = [];
    _hydrated = true;
    restoreFailed = false;
    persistenceFailed = false;
    status = '正在清除网页会话…';
    // Observe a shared handoff immediately, even when an old disk write is pending.
    final preparation = beforeClear?.then<Object?>((_) => null,
        onError: (Object error, StackTrace _) => error);
    final operation = _writes.catchError((Object _) {}).then((_) async {
      Object? failure = await preparation;
      try {
        await _backup?.clear();
      } catch (error) {
        failure ??= error;
      }
      try {
        final deleted = await _store.clear();
        if (!deleted)
          throw const FeedException(Copy.unableToClearWebSessionTryAgain);
      } catch (error) {
        failure ??= error;
      }
      if (failure != null)
        throw const FeedException(Copy.unableToFullyClearTheSessionTry);
      if (revision == _clearRevision) _requiresClear = false;
    });
    _writes = operation;
    if (!_disposed) notifyListeners();
    try {
      await operation;
      if (revision == _clearRevision) status = '已清除会话，请重新打开微博网页。';
    } catch (_) {
      if (revision == _clearRevision) {
        restoreFailed = true;
        status = '网页会话清除失败，请重试。';
      }
      rethrow;
    } finally {
      if (!_disposed && revision == _clearRevision) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
