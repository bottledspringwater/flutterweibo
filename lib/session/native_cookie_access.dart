import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;

import '../performance/background_work.dart';

const webImCookieAttemptTimeout = Duration(seconds: 4);
const webImCookieMaxAttempts = 3;

int _activeNativeTransports = 0;
Future<void> _nativeCookieQueue = Future.value();

/// Counts a transport that reads cookies from the native WebView store.
void registerNativeWebImTransport() => _activeNativeTransports++;

/// Releases one native-cookie transport; the last one frees the keep-alive.
void releaseNativeWebImTransport() {
  _activeNativeTransports = max(0, _activeNativeTransports - 1);
  if (_activeNativeTransports == 0) _scheduleReleaseIosCookieKeepAlive();
}

Future<T> _serializeNativeCookieOp<T>(Future<T> Function() action) {
  final previous = _nativeCookieQueue;
  final done = Zone.root.run(Completer<void>.new);
  _nativeCookieQueue = done.future;
  Future<T> runAction() async {
    await previous.catchError((Object _) {});
    try {
      return await action();
    } finally {
      Zone.root.run(() {
        if (!done.isCompleted) done.complete();
      });
    }
  }

  return runAction();
}

Future<List<web.Cookie>> readCookiesWithRetry(
  Future<List<web.Cookie>> Function() read, {
  Duration attemptTimeout = webImCookieAttemptTimeout,
  int maxAttempts = webImCookieMaxAttempts,
  Duration? totalBudget,
  Future<void> Function()? beforeAttempt,
  Future<void> Function()? onTimeout,
}) {
  assert(maxAttempts >= 1);
  final watch = totalBudget == null ? null : (Stopwatch()..start());
  return _serializeNativeCookieOp(() async {
    Object? lastError;
    StackTrace? lastStack;
    Duration stepTimeout() {
      if (totalBudget == null || watch == null) return attemptTimeout;
      final remaining = totalBudget - watch.elapsed;
      final minSlice = attemptTimeout < const Duration(milliseconds: 10)
          ? const Duration(milliseconds: 1)
          : const Duration(milliseconds: 5);
      if (remaining <= Duration.zero || remaining < minSlice) {
        Error.throwWithStackTrace(
            lastError ?? TimeoutException('Cookie read budget exhausted'),
            lastStack ?? StackTrace.current);
      }
      return remaining < attemptTimeout ? remaining : attemptTimeout;
    }

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (beforeAttempt != null) {
        final prepareTimeout = stepTimeout();
        try {
          await beforeAttempt().timeout(prepareTimeout);
        } on TimeoutException catch (e, s) {
          lastError = e;
          lastStack = s;
        } catch (_) {}
      }
      final readTimeout = stepTimeout();
      try {
        return await read().timeout(readTimeout);
      } on TimeoutException catch (e, s) {
        lastError = e;
        lastStack = s;
        if (attempt + 1 < maxAttempts && onTimeout != null) {
          final recoverTimeout = stepTimeout();
          try {
            await onTimeout().timeout(recoverTimeout);
          } on TimeoutException catch (te, ts) {
            lastError = te;
            lastStack = ts;
          } catch (_) {}
        }
      }
    }
    Error.throwWithStackTrace(
        lastError ?? TimeoutException('Cookie read timed out'),
        lastStack ?? StackTrace.current);
  });
}

// Keep WebKit awake between scoped cookie reads without caching credentials.
const _iosCookieKeepAliveIdle = Duration(seconds: 20);
web.HeadlessInAppWebView? _iosCookieKeepAlive;
Timer? _iosCookieKeepAliveTimer;

Future<void> _disposeIosView(web.HeadlessInAppWebView view) =>
    view.dispose().timeout(webImCookieAttemptTimeout).catchError((Object _) {});

Future<void> _acquireIosCookieKeepAlive({bool forceRestart = false}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
  _iosCookieKeepAliveTimer?.cancel();
  final lease = _iosCookieKeepAliveTimer = Zone.root.run<Timer>(
      () => Timer(_iosCookieKeepAliveIdle, _scheduleReleaseIosCookieKeepAlive));
  final prev = _iosCookieKeepAlive;
  if (forceRestart && prev != null) {
    _iosCookieKeepAlive = null;
    await _disposeIosView(prev);
  }
  if (!lease.isActive || _iosCookieKeepAlive != null) return;
  web.HeadlessInAppWebView? view;
  try {
    view = web.HeadlessInAppWebView(
      initialData: web.InAppWebViewInitialData(data: ''),
      initialSettings: web.InAppWebViewSettings(javaScriptEnabled: false),
    );
    await view.run();
    // A timed-out start can finish after a restart or the last dispose.
    if (!lease.isActive) return await _disposeIosView(view);
    _iosCookieKeepAlive = view;
  } catch (_) {
    if (lease.isActive) {
      lease.cancel();
      _iosCookieKeepAliveTimer = null;
    }
    if (view != null) await _disposeIosView(view);
  }
}

void _scheduleReleaseIosCookieKeepAlive() {
  _iosCookieKeepAliveTimer?.cancel();
  _iosCookieKeepAliveTimer = null;
  if (_iosCookieKeepAlive == null) return;
  Zone.root.run(() {
    unawaited(_serializeNativeCookieOp(() async {
      if (_iosCookieKeepAliveTimer != null && _activeNativeTransports > 0) {
        return;
      }
      _iosCookieKeepAliveTimer?.cancel();
      _iosCookieKeepAliveTimer = null;
      final view = _iosCookieKeepAlive;
      _iosCookieKeepAlive = null;
      if (view != null) await _disposeIosView(view);
    }));
  });
}

/// Reads cookies from the native WebView store within the 18s total budget.
Future<List<web.Cookie>> nativeWebImCookies(Uri uri) => readCookiesWithRetry(
      () => web.CookieManager.instance()
          .getCookies(url: web.WebUri(uri.toString())),
      totalBudget: const Duration(seconds: 18),
      beforeAttempt: _acquireIosCookieKeepAlive,
      onTimeout: () => _acquireIosCookieKeepAlive(forceRestart: true),
    );

bool get _needsIosWarmup =>
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.iOS &&
    useBackgroundWork &&
    web.InAppWebViewPlatform.instance != null;

/// Reads the jar for [url], first waking a cold iOS WKHTTPCookieStore (which
/// can answer empty or hang until a web view exists); a cold empty or timed-out
/// read retries once after a forced keep-alive restart. Elsewhere: direct read.
Future<List<web.Cookie>> readNativeCookiesWithWarmup(web.WebUri url,
    {web.InAppWebViewController? controller,
    Duration attemptTimeout = webImCookieAttemptTimeout}) async {
  Future<List<web.Cookie>> read() => web.CookieManager.instance()
      .getCookies(url: url, webViewController: controller);
  if (controller != null || !_needsIosWarmup) return read();
  bool? wasWarm;
  final first = await readCookiesWithRetry(read,
      attemptTimeout: attemptTimeout,
      maxAttempts: 2,
      beforeAttempt: () {
        // A preceding queued read may have warmed WebKit while we waited.
        wasWarm ??= _iosCookieKeepAlive != null;
        return _acquireIosCookieKeepAlive();
      },
      onTimeout: () => _acquireIosCookieKeepAlive(forceRestart: true));
  // An empty answer from an already-warm store is a genuinely empty jar.
  if (first.isNotEmpty || wasWarm != false) return first;
  try {
    return await readCookiesWithRetry(read,
        attemptTimeout: attemptTimeout,
        maxAttempts: 1,
        beforeAttempt: () => _acquireIosCookieKeepAlive(forceRestart: true));
  } on TimeoutException {
    return first;
  }
}
