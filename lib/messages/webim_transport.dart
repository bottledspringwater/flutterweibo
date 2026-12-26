import 'dart:async';
import '../session/request_scheduler.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as web;

import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../diagnostics/diagnostic_log.dart';

import '../session/native_http_client.dart';
import '../session/web_session.dart';
import '../session/weibo_site.dart';
import '../settings/photo_exif_settings.dart';

/// The WebIM API has its own cookie scope and identity. Desktop login alone
/// does not authorize it. No credential, URL, body, or local path is logged.
class WebImTransport {
  static const _authErrorCodes = {
    10006,
    21301,
    21302,
    21314,
    21315,
    21316,
    21317,
    21319,
    21327,
    21332,
    21336
  };
  WebImTransport({
    required this.session,
    required String? Function() owner,
    Future<List<web.Cookie>> Function(Uri)? cookiesFor,
    HttpClient Function()? client,
    DiagnosticLog? diagnostics,
  })  : _owner = owner,
        _usesNativeCookies = cookiesFor == null,
        _cookiesFor = cookiesFor ?? _nativeCookies,
        _client = (client ?? NativeWeiboHttpClient.createDefault)(),
        _diagnostics = diagnostics ?? DiagnosticLog.app {
    _client.connectionTimeout = _timeout;
    if (_usesNativeCookies) _activeNativeTransports++;
  }

  static int _activeNativeTransports = 0;
  final bool _usesNativeCookies;
  final WebSession session;
  final String? Function() _owner;
  final Future<List<web.Cookie>> Function(Uri) _cookiesFor;
  final HttpClient _client;
  final DiagnosticLog _diagnostics;
  Future<T> _operation<T>(
      DiagnosticEvent event, Future<T> Function() action) async {
    final span = _diagnostics.begin(event, source: DiagnosticSource.desktop);
    try {
      final result = await action();
      span.finish(DiagnosticOutcome.succeeded);
      return result;
    } on FeedException catch (error) {
      span.finish(
        error.rateLimited
            ? DiagnosticOutcome.rateLimited
            : error.needsSession
                ? DiagnosticOutcome.needsSession
                : DiagnosticOutcome.failed,
        path: error.endpoint,
        http: error.httpStatus,
        code: error.weiboCode,
        errorType: error.errorType,
      );
      rethrow;
    } catch (e) {
      span.finish(
        e is TimeoutException
            ? DiagnosticOutcome.timedOut
            : DiagnosticOutcome.failed,
        errorType: DiagnosticLog.sanitizeErrorType('${e.runtimeType}'),
      );
      rethrow;
    }
  }

  bool _disposed = false;
  static const _timeout = Duration(seconds: 20);
  static final _chatReferer = Uri.https('api.weibo.com', '/chat/');

  static const _identityCacheTtl = Duration(minutes: 5);
  ({_Context context, DateTime expiresAt})? _cachedIdentity;
  static const _identityPath = '/webim/query_primary_info.json';
  static const _source = '209678993';
  static const _maxFileBytes = 100 * 1024 * 1024;
  static const _readPaths = {
    '/webim/2/direct_messages/conversation.json',
    '/webim/2/direct_messages/messageboxsearch.json',
    '/webim/query_group.json',
    '/webim/query_bilateral_friends.json',
    '/webim/groupchat/query.json',
    '/webim/groupchat/query_message.json',
    '/webim/groupchat/query_nick.json',
    '/webim/groupchat/is_members.json',
  };
  static const _unreadWritePaths = {
    '/webim/2/direct_messages/set_unread_count.json',
    '/webim/2/direct_messages/public/set_unread_count.json',
    '/webim/2/direct_messages/public/reset_unread_count.json',
    '/webim/groupchat/clear_unread.json',
    '/webim/groupchat/clear_sys_unread.json',
  };
  static const _messageActionPaths = {
    '/webim/2/direct_messages/recall.json',
    '/webim/2/direct_messages/destroy.json',
    '/webim/groupchat/recall.json',
    '/webim/groupchat/delete_message.json',
    '/webim/groupchat/attitude.json',
  };
  static const _writePaths = {
    '/webim/groupchat/set_group_owner.json',
    '/webim/2/direct_messages/destroy_batch.json',
    '/webim/2/direct_messages/public/destroy_batch.json',
    '/webim/groupchat/update.json',
    '/webim/groupchat/create.json',
    '/webim/groupchat/join.json',
    '/webim/groupchat/exit.json',
    '/webim/groupchat/kick.json',
    '/webim/groupchat/add_admin.json',
    '/webim/groupchat/delete_admin.json',
    '/webim/2/direct_messages/new.json',
    '/webim/groupchat/send_message.json',
    ..._messageActionPaths,
    ..._unreadWritePaths,
  };

  static Future<void> _nativeCookieQueue = Future.value();
  static const _cookieAttemptTimeout = Duration(seconds: 4);
  static const _cookieMaxAttempts = 3;

  static Future<T> _serializeNativeCookieOp<T>(Future<T> Function() action) {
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

  static Future<List<web.Cookie>> readCookiesWithRetry(
    Future<List<web.Cookie>> Function() read, {
    Duration attemptTimeout = _cookieAttemptTimeout,
    int maxAttempts = _cookieMaxAttempts,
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
  static const _iosCookieKeepAliveIdle = Duration(seconds: 20);
  static web.HeadlessInAppWebView? _iosCookieKeepAlive;
  static Timer? _iosCookieKeepAliveTimer;

  static Future<void> _disposeIosView(web.HeadlessInAppWebView view) async {
    try {
      await view.dispose().timeout(_cookieAttemptTimeout);
    } catch (_) {}
  }

  static Future<void> _acquireIosCookieKeepAlive({
    bool forceRestart = false,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;

    _iosCookieKeepAliveTimer?.cancel();
    final lease = _iosCookieKeepAliveTimer =
        Zone.root.run<Timer>(() => Timer(
            _iosCookieKeepAliveIdle, _scheduleReleaseIosCookieKeepAlive));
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
      if (!lease.isActive) {
        await _disposeIosView(view);
        return;
      }
      _iosCookieKeepAlive = view;
    } catch (_) {
      if (lease.isActive) {
        lease.cancel();
        _iosCookieKeepAliveTimer = null;
      }
      if (view != null) await _disposeIosView(view);
    }
  }

  static void _scheduleReleaseIosCookieKeepAlive() {
    _iosCookieKeepAliveTimer?.cancel();
    _iosCookieKeepAliveTimer = null;
    if (_iosCookieKeepAlive == null) return;
    Zone.root.run(() {
      _serializeNativeCookieOp(() async {
        if (_iosCookieKeepAliveTimer != null && _activeNativeTransports > 0) {
          return;
        }
        _iosCookieKeepAliveTimer?.cancel();
        _iosCookieKeepAliveTimer = null;
        final view = _iosCookieKeepAlive;
        _iosCookieKeepAlive = null;
        if (view != null) await _disposeIosView(view);
      });
    });
  }

  static Future<List<web.Cookie>> _nativeCookies(Uri uri) =>
      readCookiesWithRetry(
        () => web.CookieManager.instance()
            .getCookies(url: web.WebUri(uri.toString())),
        totalBudget: const Duration(seconds: 18),
        beforeAttempt: _acquireIosCookieKeepAlive,
        onTimeout: () => _acquireIosCookieKeepAlive(forceRestart: true),
      );

  /// Revalidates the WebIM identity before a separately guarded private read.
  Future<void> verifyAccount(String uid) async {
    await _identify(uid);
  }

  Future<Map<String, dynamic>> get(
    String path,
    Map<String, String> params,
    String uid,
  ) =>
      _operation(DiagnosticEvent.chatDirectory, () async {
        _allow(path, _readPaths);
        final uri = _getUri(path, params);
        final context = await _identify(uid, allowCache: true);
        return _sharedRead(context, uri);
      });

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, String> fields,
    String uid, {
    bool allowCachedIdentity = false,
  }) =>
      _operation(
          path.startsWith('/webim/groupchat/')
              ? DiagnosticEvent.chatGroupWrite
              : DiagnosticEvent.chatFileSend, () async {
        _allow(path, _writePaths);
        final useCache =
            allowCachedIdentity && _unreadWritePaths.contains(path);
        final context = await _identify(uid, allowCache: useCache);
        final json = await _request(context, Uri.https('api.weibo.com', path),
            fields: {...fields, 'source': _source});
        if (!_acknowledged(path, json) &&
            !(_messageActionPaths.contains(path) &&
                _messageActionRejected(json))) {
          _unconfirmed();
        }
        return json;
      });

  void _allow(String path, Set<String> paths) {
    // Accept a literal source-confirmed path, never a caller-controlled URL,
    // query, escaped separator, fragment, or path-normalization alias.
    if (!paths.contains(path)) {
      throw const FeedException(Copy.actionsCannotBeSubmittedToThisAddress);
    }
  }

  Uri _getUri(String path, Map<String, String> params) =>
      Uri.https('api.weibo.com', path, {
        ...params,
        'source': _source,
        't': DateTime.now().millisecondsSinceEpoch.toString(),
      });

  void _current(String uid, int generation) {
    if (_disposed ||
        session.site != WeiboSite.desktop ||
        _owner() != uid ||
        session.generation != generation) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
  }

  Future<_Context> _identify(String uid, {bool allowCache = false}) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(uid) ||
        _owner() != uid ||
        _disposed ||
        session.site != WeiboSite.desktop) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
    final generation = session.generation;
    if (!session.isReadyForRequests) {
      await session.restore();
    }
    _current(uid, generation);
    if (session.restoreFailed) {
      throw const FeedException(Copy.unableToReadYourSavedLoginTry);
    }
    final snapshot = session.snapshot;
    final identityUri = _getUri(_identityPath, const {});
    final jar = await _jar(identityUri, uid, generation);
    _current(uid, generation);
    final cached = allowCache ? _cachedIdentity : null;
    if (cached != null &&
        DateTime.now().isBefore(cached.expiresAt) &&
        cached.context.uid == uid &&
        cached.context.generation == generation &&
        cached.context.jar.fingerprint == jar.fingerprint) {
      RequestStats.app.hits++;
      return cached.context;
    }
    final context = _Context(uid, generation, jar, snapshot.userAgent);
    final result = allowCache
        ? await _sharedRead(context, identityUri)
        : await _request(context, identityUri);
    final profile = result['profile'];
    if (profile is! Map) {
      _cachedIdentity = null;
      session.reportAuthenticationRejection(generation);
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    if ('${profile['id']}' != uid) {
      _cachedIdentity = null;
      session.reportAuthenticationRejection(generation);
      throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent,
          needsSession: true);
    }
    await _guard(context, identityUri);
    _cachedIdentity = (
      context: context,
      expiresAt: DateTime.now().add(_identityCacheTtl),
    );
    return context;
  }

  Future<_Jar> _jar(Uri uri, String uid, int generation) async {
    Future<List<web.Cookie>> readScoped() async {
      final List<web.Cookie> cookies;
      try {
        cookies = await _cookiesFor(uri).timeout(_timeout);
      } catch (_) {
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      return cookies.where((cookie) {
        final domain =
            cookie.domain?.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
        final path = cookie.path ?? '/';
        return WebSession.hasCookieValue(cookie) &&
            (domain == null ||
                domain == 'weibo.com' ||
                domain == 'api.weibo.com') &&
            (uri.path == path ||
                (uri.path.startsWith(path) &&
                    (path.endsWith('/') ||
                        uri.path.substring(path.length).startsWith('/')))) &&
            (cookie.expiresDate == null || cookie.expiresDate! > now);
      }).toList();
    }

    var scoped = await readScoped();
    _current(uid, generation);
    if (!scoped.any((c) => c.name == 'SUB') &&
        session.canOpenContent &&
        session.loginFingerprint != null) {
      await session.restore();
      _current(uid, generation);
      scoped = await readScoped();
      _current(uid, generation);
      if (!scoped.any((c) => c.name == 'SUB') &&
          session.canOpenContent &&
          session.loginFingerprint != null) {
        await session.reassertKnownCookies();
        _current(uid, generation);
        await session.restore();
        _current(uid, generation);
        scoped = await readScoped();
        _current(uid, generation);
      }
    }
    if (!scoped.any((c) => c.name == 'SUB')) {
      _cachedIdentity = null;
      session.reportAuthenticationRejection(generation);
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    for (final cookie in scoped) {
      if (!RegExp(r'^[!#$%&\x27*+\-.^_`|~0-9a-zA-Z]+$').hasMatch(cookie.name) ||
          RegExp(r'[\x00-\x20\x7f;]').hasMatch('${cookie.value}')) {
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      }
    }
    final entries = scoped
        .map((c) => jsonEncode([
              c.name,
              '${c.value}',
              c.domain,
              c.path,
              c.expiresDate,
              c.isSecure,
            ]))
        .toList()
      ..sort();
    scoped.sort((a, b) => a.name.compareTo(b.name));
    return _Jar(scoped.map((c) => '${c.name}=${c.value}').join('; '),
        sha256.convert(utf8.encode(entries.join('\n'))).toString());
  }

  Future<void> _guard(_Context context, Uri uri) async {
    _current(context.uid, context.generation);
    final jar = await _jar(uri, context.uid, context.generation);
    _current(context.uid, context.generation);
    if (jar.fingerprint != context.jar.fingerprint) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
  }

  final _reads = <(String, int, String, Uri), Future<Map<String, dynamic>>>{};
  Future<Map<String, dynamic>> _sharedRead(_Context context, Uri uri) async {
    final sharedUri =
        uri.replace(queryParameters: Map.of(uri.queryParameters)..remove('t'));
    final key =
        (context.uid, context.generation, context.jar.fingerprint, sharedUri);
    final existing = _reads[key];
    if (existing != null) {
      RequestStats.app.merged++;
      final data = await existing;
      await _guard(context, uri);
      return jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
    }
    final operation = _request(context, uri);
    _reads[key] = operation;
    try {
      return await operation;
    } finally {
      _reads.remove(key);
    }
  }

  Future<Map<String, dynamic>> _request(
    _Context context,
    Uri uri, {
    Map<String, String>? fields,
    List<int>? multipart,
    String? boundary,
    bool intermediate = false,
  }) async {
    final write = fields != null || multipart != null;
    final safePath = DiagnosticLog.sanitizePath(uri.path);
    final httpSpan = _diagnostics.begin(
      DiagnosticEvent.http,
      source: DiagnosticSource.webim,
      path: safePath,
    );
    HttpClientRequest? request;
    int? httpStatus;
    var submitted = false;
    final gate = session.requests;
    var acquired = false;
    try {
      await gate.acquire(
          checkCurrent: () => _current(context.uid, context.generation),
          source: "webim",
          priority: write ? RequestPriority.write : RequestPriority.visible);
      acquired = true;

      await _guard(context, uri);
      gate.check();
      request = await (write ? _client.postUrl(uri) : _client.getUrl(uri))
          .timeout(_timeout);
      // In particular, opening a socket must not allow a switched account's
      // pending POST to send either its old credentials or its private body.
      await _guard(context, uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.cookieHeader, context.jar.header);
      request.headers.set(HttpHeaders.userAgentHeader, context.userAgent);
      request.headers
          .set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      request.headers.set(HttpHeaders.refererHeader, _chatReferer.toString());
      if (write) {
        request.headers.set('Origin', 'https://api.weibo.com');
      }
      WeiboSite.applyBrowserFetchHeaders(request.headers,
          userAgent: context.userAgent,
          target: uri,
          referer: _chatReferer,
          isNavigation: false);
      request.headers.set('X-Requested-With', 'XMLHttpRequest');
      await _guard(context, uri);
      // HttpClient can transmit buffered bytes before close() is called.
      gate.check();
      submitted = write;
      if (multipart != null) {
        request.headers.set(HttpHeaders.contentTypeHeader,
            'multipart/form-data; boundary=$boundary');
        request.contentLength = multipart.length;
        request.add(multipart);
      } else if (fields != null) {
        request.headers.set(HttpHeaders.contentTypeHeader,
            'application/x-www-form-urlencoded; charset=UTF-8');
        request.write(Uri(queryParameters: fields).query);
      }
      // There is intentionally no automatic retry at any stage.
      final response = await request.close().timeout(_timeout);
      httpStatus = response.statusCode;
      final authRejected = httpStatus == 401 ||
          (!write && httpStatus == 403) ||
          (httpStatus >= 300 && httpStatus < 400);
      if (const {418, 429, 432}.contains(httpStatus)) {
        gate.noteRateLimit(serverDelay(response));
        _cachedIdentity = null;
      } else if (authRejected) {
        _cachedIdentity = null;
        session.reportAuthenticationRejection(context.generation);
      }
      await _guard(context, uri);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(_timeout)) {
        if (bytes.length + chunk.length > 8 * 1024 * 1024) {
          throw const FormatException();
        }
        bytes.add(chunk);
      }
      await _guard(context, uri);
      if (response.statusCode != 200) {
        final status = response.statusCode;
        final writeForbidden = write && status == 403;
        if (writeForbidden) {
          int? code;
          try {
            final decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
            if (decoded is Map<String, dynamic>) {
              code = DiagnosticLog.numericCode(decoded['error_code']) ??
                  DiagnosticLog.numericCode(decoded['errno']) ??
                  DiagnosticLog.numericCode(decoded['ok']);
            }
          } on FormatException {
            // Treat unreadable 403 responses as challenges.
          }
          _cachedIdentity = null;
          if (code != null && _authErrorCodes.contains(code)) {
            session.reportAuthenticationRejection(context.generation);
            throw FeedException(Copy.aWebpageWasReturnedOpenTheLogin,
                needsSession: true,
                rateLimited: false,
                kind: FeedErrorKind.sessionExpired,
                httpStatus: status,
                weiboCode: code,
                endpoint: safePath,
                source: 'webim');
          }
          gate.noteRateLimit(serverDelay(response));
        }
        if (const {418, 429, 432}.contains(status)) {
          throw FeedException(
            Copy.weiboRateLimitedTryAgainLater,
            rateLimited: true,
            kind: FeedErrorKind.rateLimited,
            httpStatus: status,
            endpoint: safePath,
            source: 'webim',
          );
        }
        if (status >= 500) {
          throw FeedException(
            Copy.weiboServerErrorTryAgainLater,
            kind: FeedErrorKind.serverError,
            httpStatus: status,
            endpoint: safePath,
            source: 'webim',
          );
        }
        if (!writeForbidden && !authRejected) {
          throw FeedException(Copy.unableToLoadConversations,
              kind: FeedErrorKind.invalidResponse,
              httpStatus: status,
              endpoint: safePath,
              source: 'webim');
        }
        throw FeedException(
          Copy.aWebpageWasReturnedOpenTheLogin,
          needsSession: true,
          rateLimited: writeForbidden,
          kind: writeForbidden
              ? FeedErrorKind.wafChallenge
              : FeedErrorKind.sessionExpired,
          httpStatus: status,
          endpoint: safePath,
          source: 'webim',
        );
      }
      final decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (decoded is! Map<String, dynamic> ||
          (decoded.isEmpty && !intermediate)) {
        throw const FormatException();
      }
      if (restrictedResponse(decoded, webIm: true)) {
        gate.noteRateLimit(serverDelay(response));
        _cachedIdentity = null;
        throw FeedException(Copy.weiboRateLimitedTryAgainLater,
            rateLimited: true,
            httpStatus: httpStatus,
            weiboCode: DiagnosticLog.numericCode(
                decoded['error_code'] ?? decoded['errno']),
            kind: FeedErrorKind.rateLimited);
      }
      if (write &&
          _messageActionPaths.contains(uri.path) &&
          _messageActionRejected(decoded)) {
        httpSpan.finish(DiagnosticOutcome.failed,
            http: httpStatus,
            code: DiagnosticLog.numericCode(decoded['error_code']));
        return decoded;
      }
      if (decoded['error'] != null || decoded['error_code'] != null) {
        final code = DiagnosticLog.numericCode(decoded['error_code']) ??
            DiagnosticLog.numericCode(decoded['errno']);
        if (code != null && _authErrorCodes.contains(code)) {
          _cachedIdentity = null;
          session.reportAuthenticationRejection(context.generation);
          throw FeedException(Copy.logInToContinue,
              needsSession: true,
              kind: FeedErrorKind.sessionExpired,
              httpStatus: httpStatus,
              weiboCode: code,
              endpoint: safePath,
              source: 'webim');
        }
        throw FeedException(
          Copy.unableToLoadConversations,
          kind: FeedErrorKind.invalidResponse,
          httpStatus: httpStatus,
          weiboCode: code,
          endpoint: safePath,
          source: 'webim',
        );
      }
      gate.noteSuccess();
      httpSpan.finish(DiagnosticOutcome.succeeded, http: httpStatus);
      return decoded;
    } on FeedException catch (error) {
      request?.abort();
      final enriched = error.withContext(endpoint: safePath, source: 'webim');
      httpSpan.finish(
        enriched.rateLimited
            ? DiagnosticOutcome.rateLimited
            : enriched.needsSession
                ? DiagnosticOutcome.needsSession
                : enriched.effectiveKind == FeedErrorKind.serverError
                    ? DiagnosticOutcome.serverError
                    : DiagnosticOutcome.failed,
        http: enriched.httpStatus ?? httpStatus,
        code: enriched.weiboCode,
        reason: switch (enriched.effectiveKind) {
          FeedErrorKind.rateLimited => DiagnosticReason.rateLimited,
          FeedErrorKind.wafChallenge => DiagnosticReason.wafChallenge,
          FeedErrorKind.sessionExpired => DiagnosticReason.sessionExpired,
          FeedErrorKind.serverError => DiagnosticReason.serverError,
          FeedErrorKind.invalidResponse => DiagnosticReason.invalidResponse,
          _ => DiagnosticReason.unknown,
        },
        stage: DiagnosticStage.response,
        errorType: enriched.errorType,
      );
      if (submitted) throw _unconfirmedFrom(enriched);
      if (identical(enriched, error)) rethrow;
      throw enriched;
    } on FormatException catch (e) {
      request?.abort();
      final errType = DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ??
          'FormatException';
      httpSpan.finish(
        DiagnosticOutcome.parseError,
        http: httpStatus,
        reason: DiagnosticReason.parseError,
        stage: DiagnosticStage.decode,
        errorType: errType,
      );
      final failure = FeedException(
        Copy.unableToParseResponseTryAgain,
        kind: FeedErrorKind.parseError,
        httpStatus: httpStatus,
        endpoint: safePath,
        source: 'webim',
        errorType: errType,
      );
      throw submitted ? _unconfirmedFrom(failure) : failure;
    } on TimeoutException catch (e) {
      request?.abort();
      final errType = DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ??
          'TimeoutException';
      httpSpan.finish(
        DiagnosticOutcome.timedOut,
        http: httpStatus,
        reason: DiagnosticReason.timeout,
        stage: DiagnosticStage.request,
        errorType: errType,
      );
      final failure = FeedException(
        Copy.requestTimedOutCheckYourConnectionAnd,
        kind: FeedErrorKind.timeout,
        httpStatus: httpStatus,
        endpoint: safePath,
        source: 'webim',
        errorType: errType,
      );
      throw submitted ? _unconfirmedFrom(failure) : failure;
    } catch (e) {
      request?.abort();
      final errType =
          DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ?? 'Error';
      httpSpan.finish(
        DiagnosticOutcome.failed,
        http: httpStatus,
        reason: DiagnosticReason.network,
        stage: DiagnosticStage.request,
        errorType: errType,
      );
      final failure = FeedException(
        Copy.unableToConnectToWeiboCheckYour,
        kind: FeedErrorKind.network,
        httpStatus: httpStatus,
        endpoint: safePath,
        source: 'webim',
        errorType: errType,
      );
      throw submitted ? _unconfirmedFrom(failure) : failure;
    } finally {
      if (acquired) {
        gate.release();
        if (gate.isRateLimited) await gate.persisted;
      }
    }
  }

  // Let the typed message API translate explicit rejections. Connection
  // failures and replies without an acknowledgement still stay unconfirmed.
  static bool _messageActionRejected(Map<String, dynamic> json) =>
      (json['error'] != null && json['error'] != '') ||
      json['error_code'] != null ||
      const {false, 0, '0'}.contains(json['result']) ||
      const {false, 0, '0'}.contains(json['ok']) ||
      [json['error_msg'], json['msg']].whereType<String>().any((message) =>
          message.contains('三分钟') ||
          message.toLowerCase().contains('over 3 mins'));

  bool _acknowledged(String path, Map<String, dynamic> json) {
    if (json['ok'] == 0 ||
        json['ok'] == '0' ||
        json['ok'] == false ||
        json['result'] == false ||
        json['result'] == 0 ||
        json['result'] == '0') {
      return false;
    }
    if (path == '/webim/groupchat/create.json') {
      return RegExp(r'^[1-9]\d*$').hasMatch('${json['id']}');
    }
    if (path == '/webim/groupchat/join.json') {
      final pending = json['need_validate_invite_uids'];
      final values = pending is List
          ? pending
          : pending is String
              ? pending.split(',')
              : const [];
      if (values.isNotEmpty &&
          values.every((id) =>
              (id is String || id is int) &&
              RegExp(r'^[1-9]\d*$').hasMatch('$id'))) return true;
    }
    if (path == '/webim/2/direct_messages/new.json' ||
        path == '/webim/groupchat/send_message.json') {
      return [json['id'], json['idstr'], json['mid']]
          .any((id) => id != null && RegExp(r'^[1-9]\d*$').hasMatch('$id'));
    }
    if (_unreadWritePaths.contains(path)) {
      return json['result'] == true ||
          json['result'] == 1 ||
          json['result'] == '1' ||
          json['ok'] == 1 ||
          json['ok'] == true ||
          json['code'] == 0 ||
          json['code'] == '0' ||
          (json['result'] == null &&
              json['error'] == null &&
              json['error_code'] == null);
    }
    final result = json['result'];
    return result == true || result == 1 || result == '1';
  }

  /// Source: official app.15b59f04.js initfile/BeforeUpload/ChunkUploaded,
  /// plus the official page's embedded plupload defaults (file/name/chunk).
  /// This uploads a private generic file; sending its fid is a separate write.
  Future<String> uploadFile(
    File file,
    String uid, {
    required String target,
    required bool group,
    bool request = false,
    bool asImage = false,
    String? displayName,
  }) =>
      _operation(
          DiagnosticEvent.chatFileUpload,
          () => _uploadFile(file, uid,
              target: target,
              group: group,
              request: request,
              asImage: asImage,
              displayName: displayName));

  static const _imageExtensions = {
    'jpg',
    'jpeg',
    'jpe',
    'jfif',
    'png',
    'webp',
    'gif',
    'heic',
    'heif',
    'hif',
    'tif',
    'tiff',
    'bmp',
    'dib',
    'avif',
    'dng',
    'cr2',
    'nef',
    'arw',
    'orf',
    'rw2',
    'ico',
  };
  static const _heifBrands = {
    'heic',
    'heix',
    'hevc',
    'hevx',
    'heif',
    'mif1',
    'msf1',
    'avif',
    'avis',
  };

  static String? _fileExtension(String pathOrName) {
    final base = pathOrName.split(RegExp(r'[/\\]')).last;
    final dot = base.lastIndexOf('.');
    if (dot < 0 || dot == base.length - 1) return null;
    return base.substring(dot + 1).toLowerCase();
  }

  static Future<bool> _isImageUpload(
      File file, int fileSize, String? displayName) async {
    final nameExt = displayName == null ? null : _fileExtension(displayName);
    final pathExt = _fileExtension(file.path);
    if ((nameExt != null && _imageExtensions.contains(nameExt)) ||
        (pathExt != null && _imageExtensions.contains(pathExt))) {
      return true;
    }
    final handle = await file.open();
    final List<int> header;
    try {
      header = await handle.read(min(128, fileSize));
    } finally {
      await handle.close();
    }
    return _hasImageMagicBytes(header);
  }

  static bool _hasImageMagicBytes(List<int> header) {
    bool starts(List<int> prefix, [int offset = 0]) {
      if (header.length < offset + prefix.length) return false;
      for (var i = 0; i < prefix.length; i++) {
        if (header[offset + i] != prefix[i]) return false;
      }
      return true;
    }

    if (starts(const [0xFF, 0xD8, 0xFF])) return true;
    if (starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return true;
    }
    if (starts('GIF87a'.codeUnits) || starts('GIF89a'.codeUnits)) return true;
    if (starts('RIFF'.codeUnits) && starts('WEBP'.codeUnits, 8)) return true;
    if (starts(const [0x49, 0x49, 0x2A, 0x00]) ||
        starts(const [0x4D, 0x4D, 0x00, 0x2A]) ||
        starts(const [0x49, 0x49, 0x2B, 0x00]) ||
        starts(const [0x4D, 0x4D, 0x00, 0x2B])) {
      return true;
    }
    if (header.length >= 10 &&
        header[0] == 0x42 &&
        header[1] == 0x4D &&
        header[6] == 0 &&
        header[7] == 0 &&
        header[8] == 0 &&
        header[9] == 0) {
      return true;
    }
    if (header.length >= 12 && starts('ftyp'.codeUnits, 4)) {
      final boxSize =
          (header[0] << 24) | (header[1] << 16) | (header[2] << 8) | header[3];
      if (boxSize >= 12) {
        final major = String.fromCharCodes(header, 8, 12);
        if (_heifBrands.contains(major)) return true;
        final limit = min(boxSize, header.length);
        for (var offset = 16; offset + 4 <= limit; offset += 4) {
          final compat = String.fromCharCodes(header, offset, offset + 4);
          if (_heifBrands.contains(compat)) return true;
        }
      }
    }
    return false;
  }

  Future<String> _uploadFile(File file, String uid,
      {required String target,
      required bool group,
      bool request = false,
      bool asImage = false,
      String? displayName}) async {
    if (!RegExp(r'^[1-9]\d*$').hasMatch(target)) {
      throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
    }
    final maxBytes = asImage ? 25 * 1024 * 1024 : _maxFileBytes;
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
      throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
    }
    if (stat.size > maxBytes) {
      throw FeedException(asImage
          ? Copy.chatPhotoTooLarge
          : Copy.thisMessageTypeIsNotSupportedYet);
    }
    Uint8List? strippedBytes;
    if (PhotoExifSettings.enabled.value &&
        (asImage || await _isImageUpload(file, stat.size, displayName))) {
      final rawBytes = await file.readAsBytes();
      try {
        strippedBytes = stripImageExifStrict(rawBytes);
      } on FormatException {
        throw const FeedException(Copy.chatPhotoUnsupported);
      }
      if (strippedBytes.isEmpty || strippedBytes.length > maxBytes) {
        throw const FeedException(Copy.chatPhotoUnsupported);
      }
    }
    final uploadLength = strippedBytes?.length ?? stat.size;
    var name = (displayName ?? file.path)
        .split(RegExp(r'[/\\]'))
        .last
        .replaceAll(RegExp(r'[\x00-\x1f\x7f"\\]'), '_');
    if (name.isEmpty || name == '.' || name == '..') name = 'attachment';
    final context = await _identify(uid);
    final init = await _request(
        context, Uri.https('api.weibo.com', '/webim/fileplatform/init.json'),
        fields: {
          'extprops': jsonEncode({
            'uploadType': group ? 3 : (request ? 2 : 1),
            'recipientId': target
          }),
          'length': '$uploadLength',
          'name': name,
          'type': asImage ? 'dm_attachment_pic' : 'dm_attachment_default',
          'source': _source,
        });
    final token = init['fileToken'];
    final length = int.tryParse('${init['length']}');
    if (token is! String ||
        token.isEmpty ||
        token.length > 4096 ||
        RegExp(r'[\r\n]').hasMatch(token) ||
        length == null ||
        length <= 0 ||
        length > _maxFileBytes ~/ 1024) _unconfirmed();
    final chunkSize = length * 1024;
    final chunks = (uploadLength / chunkSize).ceil();
    final uploadUri = Uri.https('api.weibo.com', '/webim/uploadx.json',
        {'source': _source, 'is_chunk': '1'});
    final handle = strippedBytes == null ? await file.open() : null;
    try {
      for (var index = 0, offset = 0; offset < uploadLength; index++) {
        await _guard(context, uploadUri);
        if (handle != null) {
          final latest = await file.stat();
          if (latest.size != stat.size || latest.modified != stat.modified) {
            throw const FeedException(Copy.thisMessageTypeIsNotSupportedYet);
          }
        }
        final count = min(chunkSize, uploadLength - offset);
        final data = strippedBytes != null
            ? strippedBytes.sublist(offset, offset + count)
            : await handle!.read(count);
        if (data.length != count) _unconfirmed();
        await _guard(context, uploadUri);
        final boundary = '----WebIm${Random.secure().nextInt(1 << 32)}';
        final body = BytesBuilder(copy: false);
        final fields = {
          'name': name,
          'chunk': '$index',
          'chunks': '$chunks',
          'source': _source,
          'filelength': '',
          'filecheck': '',
          'filetoken': token,
          'startloc': '$offset',
          'selectId': target,
          'percent': '',
        };
        for (final field in fields.entries) {
          body.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; '
              'name="${field.key}"\r\n\r\n${field.value}\r\n'));
        }
        body.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; '
            'name="file"; filename="$name"\r\n'
            'Content-Type: application/octet-stream\r\n\r\n'));
        body.add(data);
        body.add(utf8.encode('\r\n--$boundary--\r\n'));
        final result = await _request(context, uploadUri,
            multipart: body.takeBytes(),
            boundary: boundary,
            intermediate: true);
        offset += count;
        if (offset == uploadLength) {
          final fid = result['fid'];
          if (fid != null &&
              (fid is String || fid is int) &&
              '$fid'.isNotEmpty &&
              '$fid' != '0' &&
              !RegExp(r'[\s\x00-\x1f\x7f]').hasMatch('$fid')) return '$fid';
          _unconfirmed();
        }
      }
      _unconfirmed();
    } finally {
      await handle?.close();
    }
  }

  Never _unconfirmed() =>
      throw const FeedException(Copy.deliveryCouldNotBeConfirmedRefreshThe);

  /// Converts a failure after bytes may have been sent into an unconfirmed
  /// delivery while keeping the response classification that callers (such as
  /// batch unread clearing) use to stop on rate limits or expired sessions.
  FeedException _unconfirmedFrom(FeedException error) => FeedException(
        Copy.deliveryCouldNotBeConfirmedRefreshThe,
        needsSession: error.needsSession,
        rateLimited: error.rateLimited,
        kind: error.kind,
        httpStatus: error.httpStatus,
        weiboCode: error.weiboCode,
        endpoint: error.endpoint,
        source: error.source,
        errorType: error.errorType,
      );

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _client.close(force: true);
    if (_usesNativeCookies) {
      _activeNativeTransports = max(0, _activeNativeTransports - 1);
      if (_activeNativeTransports == 0) _scheduleReleaseIosCookieKeepAlive();
    }
  }
}

class _Jar {
  const _Jar(this.header, this.fingerprint);
  final String header, fingerprint;
}

class _Context {
  const _Context(this.uid, this.generation, this.jar, this.userAgent);
  final String uid, userAgent;
  final int generation;
  final _Jar jar;
}
