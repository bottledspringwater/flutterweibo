import 'dart:async';
import 'dart:convert';
import 'dart:io' show IOException;

import '../feed/feed_data.dart';
import '../l10n/copy.dart';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    hide AndroidOptions;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../performance/fast_patterns.dart';
import '../diagnostics/diagnostic_log.dart';
import '../performance/background_work.dart';
import 'cookie_backup.dart';
import 'native_cookie_access.dart';
import 'request_scheduler.dart';
import 'saved_accounts_store.dart';
import 'session_credential_vault.dart';
import 'web_session.dart';
import 'weibo_site.dart';

final _trailingSlashes = RegExp(r'/+$');

abstract interface class CookiePort {
  Future<List<Cookie>> getAll(String origin);
  Future<void> setCookie(String origin, Cookie cookie);
}

class _NativeCookies implements CookiePort {
  Future<T> _withManager<T>(
      T fallback, Future<T> Function(CookieManager) work) async {
    if (!useBackgroundWork || InAppWebViewPlatform.instance == null)
      return fallback;
    try {
      return await work(CookieManager.instance());
    } on MissingPluginException {
      return fallback;
    } on AssertionError {
      return fallback;
    } on UnimplementedError {
      return fallback;
    }
  }

  @override
  Future<List<Cookie>> getAll(String origin) => _withManager<List<Cookie>>(
      const [], (_) => readNativeCookiesWithWarmup(WebUri(origin)));

  @override
  Future<void> setCookie(String origin, Cookie cookie) async {
    final stored = await _withManager(
        true,
        (manager) => manager.setCookie(
            url: WebUri(origin),
            name: cookie.name,
            value: '${cookie.value}',
            domain: cookie.domain,
            path: cookie.path ?? '/',
            expiresDate: cookie.expiresDate,
            isSecure: cookie.isSecure ?? true,
            isHttpOnly: cookie.isHttpOnly,
            sameSite: cookie.sameSite));
    if (!stored) throw StateError('SSO cookie restore failed');
  }
}

class _SsoBackup implements CookieBackup {
  static const _key = 'weibo.cookies.v1.sso';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
    iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  static final _vault = SessionCredentialVault.instance;
  @override
  Future<List<Cookie>> read() async {
    final value =
        await _vault.read('cookies.sso', legacy: _storage, legacyKey: _key);
    if (value == null || value.isEmpty) return const [];
    return [
      for (final item in jsonDecode(value) as List) Cookie.fromMap(item)!
    ];
  }

  @override
  Future<void> write(List<Cookie> cookies) => _vault.write(
      'cookies.sso', jsonEncode(cookies.map((c) => c.toMap()).toList()),
      legacy: _storage, legacyKey: _key);
  @override
  Future<void> clear() =>
      _vault.delete('cookies.sso', legacy: _storage, legacyKey: _key);
}

class SsoCookieVault {
  SsoCookieVault({CookieBackup? backup, CookiePort? port})
      : _backup = backup ?? _SsoBackup(),
        _port = port ?? _NativeCookies();

  final CookieBackup _backup;
  final CookiePort _port;
  static const _cn = 'https://passport.weibo.cn/';
  static const _com = 'https://passport.weibo.com/';
  static const _sina = 'https://login.sina.com.cn/';

  // An older capture must finish before an account handoff clears its backup.
  Future<void> _tail = Future.value();
  Future<T> _serial<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static (String, String, String) _key(Cookie c) =>
      (c.name, normalizedSsoDomain(c)!, c.path ?? '/');

  static Cookie normalizeNativeSsoCookie(String origin, Cookie cookie) {
    if (cookie.domain?.trim().isNotEmpty == true) return cookie;
    const weiboAuth = {
      'ALF',
      'SCF',
      'SSO',
      'SSOLoginState',
      'SUB',
      'SUBP',
      'SUP',
      'SUS'
    };
    const sinaAuth = {
      'ALC',
      'ALF',
      'LT',
      'SCF',
      'SSO',
      'SUB',
      'SUBP',
      'SUP',
      'SUS'
    };
    final domain = switch (origin) {
      _sina =>
        sinaAuth.contains(cookie.name) ? '.sina.com.cn' : 'login.sina.com.cn',
      _com =>
        weiboAuth.contains(cookie.name) ? '.weibo.com' : 'passport.weibo.com',
      _cn =>
        weiboAuth.contains(cookie.name) ? '.weibo.cn' : 'passport.weibo.cn',
      _ => null,
    };
    if (domain == null) return cookie;
    return Cookie.fromMap({...cookie.toMap(), 'domain': domain})!;
  }

  Future<List<Cookie>> _native() async {
    final jars = await Future.wait([
      for (final origin in [_cn, _com, _sina])
        _port.getAll(origin).then((cookies) =>
            cookies.map((cookie) => normalizeNativeSsoCookie(origin, cookie)))
    ]);
    return List.unmodifiable({
      for (final cookie in usableSsoCookies(jars.expand((jar) => jar)))
        _key(cookie): cookie,
    }.values);
  }

  Future<List<Cookie>> captureFromNative() => _serial(() async {
        final native = await _native();
        final stored = usableSsoCookies(
            await _backup.read().catchError((Object _) => const <Cookie>[]));
        final cookies = List<Cookie>.unmodifiable({
          for (final cookie in [...stored, ...native]) _key(cookie): cookie,
        }.values);
        await _backup.write(cookies);
        return cookies;
      });

  Future<List<Cookie>> readStored() =>
      _serial(() async => usableSsoCookies(await _backup.read()));

  Future<void> restoreToNative([List<Cookie>? explicit]) => _serial(() async {
        final cookies = usableSsoCookies(explicit ?? await _backup.read());
        if (explicit != null) await _backup.write(cookies);
        final present = (await _native()).map(_key).toSet();
        for (final cookie in cookies) {
          if (!present.add(_key(cookie))) continue;
          final domain = normalizedSsoDomain(cookie)!;
          final origin = domain.endsWith('sina.com.cn')
              ? _sina
              : domain.endsWith('weibo.cn')
                  ? _cn
                  : _com;
          await _port.setCookie(origin, cookie);
        }
      });

  Future<void> clear() => _serial(_backup.clear);
}

typedef _RenewalKey = (WeiboSite, String);

class SilentSsoRenewer {
  SilentSsoRenewer({
    required this.mobileSession,
    required this.desktopSession,
    required this.ssoVault,
    this.restoreSavedSso,
    DiagnosticLog? diagnostics,
    HeadlessInAppWebView Function()? createWebView,
    DateTime Function()? now,
    Future<bool> Function(WeiboSite site, String expectedUid)? runAttempt,
    bool? allowInTests,
  })  : _diagnostics = diagnostics ?? DiagnosticLog.app,
        _create = createWebView,
        _now = now ?? DateTime.now,
        _attempt = runAttempt,
        _allowInTests = allowInTests == true;

  final WebSession mobileSession, desktopSession;
  final SsoCookieVault ssoVault;
  final Future<void> Function(String uid)? restoreSavedSso;
  final _transient = <_RenewalKey>{};
  String? _lastMobileUid;
  bool get lastMobileTransient =>
      _transient.contains((WeiboSite.mobile, _lastMobileUid));
  bool wasLastFailureTransient(WeiboSite site, String uid) =>
      _transient.contains((site, uid));
  final DiagnosticLog _diagnostics;
  final HeadlessInAppWebView Function()? _create;
  final DateTime Function() _now;
  final Future<bool> Function(WeiboSite, String)? _attempt;
  final bool _allowInTests;
  final _failures = <_RenewalKey, DateTime>{};
  final _pending = <_RenewalKey, Future<bool>>{};
  Future<void> _tail = Future.value();
  bool _disposed = false;
  Completer<bool>? _active;

  Future<bool> renewMobile(String expectedUid) =>
      _renew(WeiboSite.mobile, expectedUid);
  Future<bool> renewDesktop(String expectedUid) =>
      _renew(WeiboSite.desktop, expectedUid);
  void resetCooldown() {
    _failures.clear();
    _transient.clear();
  }

  void dispose() {
    _disposed = true;
    final active = _active;
    if (active != null && !active.isCompleted) active.complete(false);
  }

  Future<bool> _renew(WeiboSite site, String uid) {
    if (site == WeiboSite.mobile) _lastMobileUid = uid;
    final target = site == WeiboSite.mobile ? mobileSession : desktopSession;
    if (_disposed ||
        (!useBackgroundWork && _attempt == null && !_allowInTests) ||
        !target.canOpenContent ||
        !isPositiveNumericId(uid)) return Future.value(false);
    final key = (site, uid);
    final last = _failures[key];
    if (last != null && _now().difference(last) < const Duration(minutes: 10))
      return Future.value(false);
    final mobile = mobileSession.generation,
        desktop = desktopSession.generation;
    bool current() =>
        !_disposed &&
        mobile == mobileSession.generation &&
        desktop == desktopSession.generation &&
        target.canOpenContent;
    return _pending.putIfAbsent(key, () {
      final pauseRevision = target.requests.pauseRevision;
      _transient.remove(key);
      final result = _tail.then((_) async {
        if (!current()) return false;
        final gate = target.requests;
        final ownerGate = target.requestScope?.forRenewal(uid) ?? gate;
        if (await gate.hasServerPause() ||
            (ownerGate != gate && await ownerGate.hasServerPause())) {
          if (ownerGate != gate &&
              target.loginFingerprint != null &&
              ownerGate.remainingServerPause != null &&
              gate.remainingServerPause == null) {
            gate.inherit(ownerGate);
          }
          if (current()) _transient.add(key);
          return false;
        }
        if (!current() || gate != target.requests) return false;
        var success = false;
        var transient = false;
        try {
          success = await (_attempt?.call(site, uid) ??
              _visit(target, uid, current, ownerGate));
        } catch (error) {
          transient = error is TimeoutException ||
              error is IOException ||
              (error is FeedException &&
                  (error.effectiveKind == FeedErrorKind.network ||
                      error.effectiveKind == FeedErrorKind.timeout));
        }
        if (!current()) return false;
        if (!success && ownerGate.remainingServerPause != null) {
          final mirrorGate =
              ownerGate != gate && target.loginFingerprint != null;
          if (mirrorGate) gate.inherit(ownerGate);
          await Future.wait([
            ownerGate.persisted,
            if (mirrorGate) gate.persisted,
          ]);
          if (!current()) return false;
          transient = true;
        }
        if (success) {
          await target.requests.clearAuthRateLimit(upToRevision: pauseRevision);
          if (!current()) return false;
          _failures.remove(key);
          _diagnostics.record(
              DiagnosticEvent.sessionCheck, DiagnosticOutcome.authenticated,
              source: site == WeiboSite.mobile
                  ? DiagnosticSource.mobile
                  : DiagnosticSource.desktop);
        } else if (transient) {
          _failures.remove(key);
          _transient.add(key);
        } else {
          _failures[key] = _now();
        }
        return success;
      }).whenComplete(() {
        _pending.remove(key);
      });
      _tail = result.then<void>((_) {}, onError: (Object _) {});
      return result;
    });
  }

  static const _credentials = {
    'SUBP',
    'ALF',
    'SCF',
    'ALC',
    'SSO',
    'SUP',
    'SUS',
    'LT'
  };
  Future<bool> _prepare(
      WebSession target, String expectedUid, bool Function() current) async {
    if (await _hasCredentials(target, current)) return current();
    final restore = restoreSavedSso;
    if (restore == null || !current()) return false;
    await restore(expectedUid);
    return current() && await _hasCredentials(target, current);
  }

  Future<bool> _hasCredentials(
      WebSession target, bool Function() current) async {
    await ssoVault.restoreToNative();
    if (!current()) return false;
    for (final session in [mobileSession, desktopSession]) {
      if (!session.canOpenContent) return false;
      await session.restore();
      if (!current()) return false;
      if (session.restoreFailed) throw StateError('Session unavailable');
    }
    final other = target == mobileSession ? desktopSession : mobileSession;
    final stored = await ssoVault.readStored();
    if (!current()) return false;
    final native = await ssoVault._native();
    return current() &&
        (other.loginFingerprint != null ||
            [
              ...target.exportCookies(),
              ...other.exportCookies(),
              ...stored,
              ...native
            ].any((c) =>
                _credentials.contains(c.name) ||
                (c.name == 'SUB' &&
                    !target.site.acceptsDomain(normalizedSsoDomain(c)))));
  }

  static const _mobileUrls = [
    'https://login.sina.com.cn/sso/login.php?url=https%3A%2F%2Fm.weibo.cn%2F',
    'https://passport.weibo.cn/signin/welcome?entry=mweibo&r=https%3A%2F%2Fm.weibo.cn%2F',
  ];
  static const _desktopUrls = [
    'https://login.sina.com.cn/sso/login.php?url=https%3A%2F%2Fweibo.com%2F',
    'https://passport.weibo.com/visitor/visitor?entry=miniblog&a=enter&url=https%3A%2F%2Fweibo.com%2F',
  ];
  static bool _allowed(Uri? url) =>
      url != null && url.scheme == 'https' && ssoDomains.contains(url.host);
  static bool _interactive(Uri url) => const {
        'passport.weibo.cn/signin/login',
        'passport.weibo.cn/sso/signin',
        'weibo.com/newlogin',
        'passport.weibo.com/sso/signin',
      }.contains('${url.host}${url.path}'.replaceFirst(_trailingSlashes, ''));

  Future<bool> _visit(WebSession target, String uid, bool Function() current,
      RequestScheduler ownerGate) async {
    final done = _active = Completer<bool>();
    bool live() => !done.isCompleted && current();
    void finish(bool success) {
      if (!done.isCompleted) done.complete(success && current());
    }

    final mobile = target == mobileSession;
    final urls = mobile ? _mobileUrls : _desktopUrls;
    var sawConfirmedReject = false;
    var sawTransportFailure = false;
    var timedOut = false;
    void transportFailure() {
      if (!live()) return;
      sawTransportFailure = true;
      finish(false);
    }

    final timer = Timer(const Duration(seconds: 12), () {
      timedOut = true;
      finish(false);
    });
    HeadlessInAppWebView? view;
    Timer? redirect;
    var index = 0;
    var verifying = false;
    var unverified = false;
    void checkGeneration() {
      if (!current()) finish(false);
    }

    Future<void> rollback() async {
      if (!unverified || !current()) return;
      await Future.wait([
        mobileSession.reassertKnownCookies(),
        desktopSession.reassertKnownCookies(),
      ]);
      unverified = false;
    }

    late String script;
    late Future<void> Function(InAppWebViewController) advance;

    bool paused() =>
        ownerGate.remainingServerPause != null ||
        target.requests.remainingServerPause != null;

    Future<void> loaded(InAppWebViewController controller, WebUri? url) async {
      if (!live() || verifying || url == null || !_allowed(url)) return;
      if (paused()) return finish(false);
      redirect?.cancel();
      if (_interactive(url)) {
        sawConfirmedReject = true;
        redirect = Timer(
            const Duration(milliseconds: 1200), () => advance(controller));
        return;
      }
      if (url.host != target.site.host) return;
      verifying = true;
      try {
        final result = await controller
            .callAsyncJavaScript(functionBody: script, arguments: {
          'origin': 'https://${target.site.host}',
          'path': mobile ? '/api/config' : '/ajax/statuses/config',
          'mobile': mobile,
          'expectedUid': uid,
        });
        if (!live()) return;
        if (ownerGate.observeLoginResult(result?.value)) return finish(false);
        if (result?.error == null && result?.value == true) {
          unverified = false;
          final ready = await target.restore(controller: controller);
          if (!live() || !ready || target.loginFingerprint == null)
            return transportFailure();
          await ssoVault.captureFromNative();
          finish(target.loginFingerprint != null);
          return;
        }
        if (result?.error == null && result?.value == false) {
          sawConfirmedReject = true;
        } else {
          sawTransportFailure = true;
        }
        await rollback();
        verifying = false;
        await advance(controller);
      } catch (_) {
        transportFailure();
      }
    }

    advance = (controller) async {
      if (!live() || index >= urls.length || paused()) return finish(false);
      try {
        unverified = true;
        await controller.loadUrl(
            urlRequest: URLRequest(url: WebUri(urls[index++])));
        // Injected views are already constructed and have no load-stop callback.
        if (_create != null && live())
          await loaded(controller, await controller.getUrl());
      } catch (_) {
        transportFailure();
      }
    };

    Future<void> start() async {
      if (!await _prepare(target, uid, live) || !live()) return finish(false);
      script = await rootBundle.loadString('assets/login_status.js');
      if (!live()) return;
      final ua = mobile ? null : await desktopSession.resolveUserAgent();
      if (!live()) return;
      final web = _create?.call() ??
          HeadlessInAppWebView(
            initialSettings: InAppWebViewSettings(
              useShouldOverrideUrlLoading: true,
              userAgent: ua,
              preferredContentMode: mobile
                  ? UserPreferredContentMode.MOBILE
                  : UserPreferredContentMode.DESKTOP,
            ),
            shouldOverrideUrlLoading: (_, action) async =>
                live() && _allowed(action.request.url)
                    ? NavigationActionPolicy.ALLOW
                    : NavigationActionPolicy.CANCEL,
            onLoadStop: loaded,
            onReceivedError: (_, request, error) {
              if (request.isForMainFrame == true) transportFailure();
            },
            onReceivedHttpError: (_, request, response) {
              if (live() && request.isForMainFrame == true) {
                ownerGate.observeWebViewLimit(
                    response.statusCode, response.headers);
                transportFailure();
              }
            },
          );
      // The native dispose call is a no-op until run completes. A view
      // starting after the deadline must close without navigating.
      try {
        await web.run();
      } finally {
        if (done.isCompleted) {
          await web.dispose().timeout(const Duration(seconds: 5));
        } else {
          view = web;
        }
      }
      if (!live()) return finish(false);
      final controller = web.webViewController;
      if (controller == null) return transportFailure();
      await advance(controller);
    }

    mobileSession.addListener(checkGeneration);
    desktopSession.addListener(checkGeneration);
    try {
      unawaited(start().catchError((Object _) => transportFailure()));
      final success = await done.future;
      if (!success &&
          !sawConfirmedReject &&
          (timedOut || sawTransportFailure)) {
        if (timedOut) throw TimeoutException('SSO renewal timed out');
        throw const FeedException(Copy.unableToConnectToWeiboCheckYour,
            kind: FeedErrorKind.network);
      }
      return success;
    } finally {
      timer.cancel();
      redirect?.cancel();
      mobileSession.removeListener(checkGeneration);
      desktopSession.removeListener(checkGeneration);
      _active = null;
      try {
        await view?.dispose().timeout(const Duration(seconds: 5));
      } finally {
        await rollback();
      }
    }
  }
}
