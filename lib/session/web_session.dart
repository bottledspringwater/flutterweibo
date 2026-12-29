import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import 'cookie_backup.dart';
import 'request_scheduler.dart';
import 'web_session_store.dart';
import 'weibo_site.dart';

export 'web_session_store.dart';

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
  static const _loginTokenCookieNames = {
    'SSOLoginState',
    'MLOGIN',
    'ALF',
    'ALC',
    'SCF',
  };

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
  String? get loginFingerprint {
    if (!canOpenContent) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    return fingerprint(_cookies.where((c) => _usable(c, now)));
  }

  static String? fingerprint(Iterable<Cookie> cookies) {
    for (final cookie in cookies) {
      if (cookie.name == 'SUB') {
        final value = '${cookie.value}';
        if (value.isEmpty) return null;
        return sha256.convert(utf8.encode(value)).toString();
      }
    }
    return null;
  }

  // Only export a jar from the current generation. Include response updates
  // when they still belong to the verified credential.
  List<Cookie> exportCookies() {
    if (!canOpenContent) return const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    final activeFingerprint =
        fingerprint(_cookies.where((c) => _usable(c, now)));
    final knownFingerprint =
        fingerprint(_knownCookies.where((c) => _usable(c, now)));
    final cookies =
        knownFingerprint == activeFingerprint ? _knownCookies : _cookies;
    return List.unmodifiable([
      for (final cookie in cookies)
        if (_usable(cookie, now)) cloneWebViewCookie(cookie),
    ]);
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
      final now = DateTime.now().millisecondsSinceEpoch;
      final usable = [
        for (final cookie in cookies)
          if (_usable(cookie, now)) cookie,
      ];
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
    if (_disposed) return;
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
      final now = DateTime.now().millisecondsSinceEpoch;
      final known = [
        for (final cookie in _knownCookies)
          if (_usable(cookie, now)) cookie,
      ];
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
          final now = DateTime.now().millisecondsSinceEpoch;
          final knownSnapshot = _knownCookies;
          for (final cookie in knownSnapshot) {
            if (!current()) return false;
            if (!_usable(cookie, now) ||
                native.any((c) => c.name == cookie.name && _usable(c, now))) {
              continue;
            }
            await _store.restoreCookie(cookie);
            restoredMissing.add(cookie);
          }
        }
        if (!current()) return false;
        final wasHydrated = _hydrated;
        _hydrated = true;
        var cookies = _withKnownMetadata(await _store.read(controller));
        if (controller == null &&
            _webFlows == 0 &&
            (!wasHydrated || restoredMissing.isNotEmpty)) {
          // Cold start trusts valid encrypted backup over an unverified native
          // SUB, and WebKit may acknowledge writes before the next read sees them.
          final now = DateTime.now().millisecondsSinceEpoch;
          if (!wasHydrated) {
            final backupSub = _knownCookies
                .where((c) => c.name == 'SUB' && _usable(c, now))
                .firstOrNull;
            final nativeSub = cookies
                .where((c) => c.name == 'SUB' && _usable(c, now))
                .firstOrNull;
            if (_shouldPreferBackupSub(
                _knownCookies, native, backupSub, nativeSub, now)) {
              // Restore every companion auth cookie with the SUB so the
              // backup SUB never stays paired with a visitor SUBP.
              final companions = [
                for (final c in _knownCookies)
                  if (_isAuthCompanion(c.name) &&
                      _usable(c, now) &&
                      !native.any((n) =>
                          n.name == c.name &&
                          n.value == c.value &&
                          _usable(n, now)))
                    c,
              ];
              for (final c in companions) {
                if (!current()) return false;
                if (restoredMissing.any(
                    (r) => r.name == c.name && r.value == c.value)) continue;
                await _store.restoreCookie(c);
              }
              final names = {for (final c in companions) c.name};
              cookies = [
                ...cookies.where((c) => !names.contains(c.name)),
                ...companions,
              ];
            }
          }
          for (final c in restoredMissing) {
            if (_usable(c, now) && !cookies.any((x) => x.name == c.name)) {
              cookies.add(c);
            }
          }
        }
        final userAgent = _userAgent ?? await _store.userAgent();
        if (!current()) return false;
        // A passive read must never replace a vault holding a usable SUB with
        // a jar that lost it (cold or flaky WebKit); keep it in memory too.
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final keepVault = controller == null &&
            _webFlows == 0 &&
            !_requiresClear &&
            fingerprint(_knownCookies.where((c) => _usable(c, nowMs))) !=
                null &&
            fingerprint(cookies.where((c) => _usable(c, nowMs))) == null;
        if (keepVault) {
          cookies = [
            ...cookies,
            for (final c in _knownCookies)
              if (_usable(c, nowMs) && !cookies.any((x) => x.name == c.name)) c,
          ];
        }
        _cookies = cookies;
        _knownCookies = List.of(cookies);
        _userAgent = userAgent;
        _needsRestore = false;
        restoreFailed = false;
        persistenceFailed = false;
        var saveFailed = false;
        try {
          if (!keepVault) await _backup?.write(cookies);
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

  static bool _isAuthCompanion(String name) =>
      name == 'SUB' || name == 'SUBP' || _loginTokenCookieNames.contains(name);

  bool _shouldPreferBackupSub(
    List<Cookie> known,
    List<Cookie> nativeBeforeRestore,
    Cookie? backupSub,
    Cookie? nativeSub,
    int now,
  ) {
    if (backupSub == null ||
        nativeSub == null ||
        nativeSub.value == backupSub.value) {
      return false;
    }
    final backupHasToken = known
        .any((c) => _loginTokenCookieNames.contains(c.name) && _usable(c, now));
    final nativeHasToken = nativeBeforeRestore
        .any((c) => _loginTokenCookieNames.contains(c.name) && _usable(c, now));
    if (backupHasToken && !nativeHasToken) return true;
    final backupHasSubp = known.any((c) => c.name == 'SUBP' && _usable(c, now));
    final nativeHasSubp =
        nativeBeforeRestore.any((c) => c.name == 'SUBP' && _usable(c, now));
    return !nativeHasToken &&
        !nativeHasSubp &&
        (backupHasSubp ||
            (backupSub.expiresDate != null && nativeSub.expiresDate == null));
  }

  List<Cookie> _withKnownMetadata(List<Cookie> native) =>
      mergeKnownCookieMetadata(native, _knownCookies, site);

  SessionSnapshot get snapshot {
    if (!canOpenContent) {
      throw const FeedException(Copy.updatingTheWebSessionReturnToThe,
          needsSession: true);
    }
    if (!hasCookies || _userAgent == null) {
      throw FeedException(Copy.noSavedSessionPleaseLogInFirst,
          needsSession: true);
    }
    String? xsrfToken;
    final header = StringBuffer();
    var first = true;
    for (final cookie in _cookies) {
      if (!first) header.write('; ');
      first = false;
      header.write(cookie.name);
      header.write('=');
      header.write(cookie.value);
      if (xsrfToken == null && cookie.name == 'XSRF-TOKEN') {
        xsrfToken = '${cookie.value}';
      }
    }
    return SessionSnapshot(
      cookieHeader: header.toString(),
      userAgent: _userAgent!,
      xsrfToken: xsrfToken,
      generation: _generation,
    );
  }

  Future<void> acceptResponseCookies(List<io.Cookie> cookies, int generation) {
    if (cookies.isEmpty || _webFlows > 0 || _disposed) return Future.value();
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
        final expiresMs = cookieExpiresMs(cookie);
        final deleted = isDeletedCookieValue(cookie.value) ||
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
      if (!current() || !changed) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      final priorUsable = [
        for (final cookie in _cookies)
          if (_usable(cookie, now)) cookie,
      ];
      final hadSub = priorFingerprint != null;
      final touchedNames = {
        for (final c in cookies)
          if (site.acceptsDomain(c.domain)) c.name,
      };
      List<Cookie> latest;
      try {
        latest = _withKnownMetadata(await _store.read(null));
      } catch (_) {
        // The response was already accepted; keep it in memory and report
        // that the native store could not be verified or persisted.
        if (!current()) return;
        _cookies = _withKnownMetadata(_knownCookies);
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
      if (missingPrior.isNotEmpty) latest.insertAll(0, missingPrior);
      if (!current()) return;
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
    });
    return _writes;
  }

  static bool hasCookieValue(Cookie cookie) =>
      !isDeletedCookieValue('${cookie.value}');

  bool _usable(Cookie cookie, [int? nowMs]) =>
      isUsableSessionCookie(cookie, site, nowMs: nowMs);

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
        if (!deleted) {
          throw const FeedException(Copy.unableToClearWebSessionTryAgain);
        }
      } catch (error) {
        failure ??= error;
      }
      if (failure != null) {
        throw const FeedException(Copy.unableToFullyClearTheSessionTry);
      }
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
    onAuthenticationRejected = null;
    super.dispose();
  }
}
