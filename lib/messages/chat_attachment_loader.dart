import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../diagnostics/diagnostic_log.dart';
import '../reading/media_cache.dart';
import '../session/web_session.dart';
import '../session/weibo_site.dart';

/// Private attachments belong to the .weibo.com cookie jar, unlike the H5 API.
/// Never attach those credentials to public images or follow a redirect.
class ChatAttachmentLoader {
  ChatAttachmentLoader({
    required this.session,
    required this.owner,
    required this.getJson,
    this.verifyWebIm,
    Future<List<Cookie>> Function(Uri)? cookiesFor,
  }) : _cookiesFor = cookiesFor ??
            ((uri) =>
                CookieManager.instance().getCookies(url: WebUri.uri(uri)));
  final WebSession session;
  final String? Function() owner;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<void> Function(String)? verifyWebIm;
  final Future<List<Cookie>> Function(Uri) _cookiesFor;
  (String, int, String?)? _identity;
  Future<void>? _verification;
  (String, int, String?)? _webImIdentity;
  Future<void>? _webImVerification;
  HttpClient? _client;

  HttpClient _ensureClient() {
    final existing = _client;
    if (existing != null) return existing;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      client.maxConnectionsPerHost = 4;
    } on NoSuchMethodError {
      // Test HttpClient mocks may omit maxConnectionsPerHost.
    }
    return _client = client;
  }

  Future<MediaResponse> fetch(Uri uri, String uid) async {
    if (!MediaCache.isPrivateAttachment(uri))
      throw const FormatException('Unsupported private attachment');
    final snapshot = session.snapshot;
    final fingerprint = session.loginFingerprint;
    bool current() =>
        owner() == uid &&
        session.generation == snapshot.generation &&
        session.loginFingerprint == fingerprint;
    void ensureCurrent() {
      if (!current()) throw const MediaCacheCancelled();
    }

    ensureCurrent();
    final span = DiagnosticLog.app.begin(DiagnosticEvent.chatPhotoRead);
    int? http;
    // Tracked so every exit path can release the pooled socket (aborting the
    // request also tears down its response): the shared client allows only a
    // few connections per host.
    HttpClientRequest? request;
    var handedOff = false;
    try {
      final key = (uid, snapshot.generation, fingerprint);
      if (_identity != key || _verification == null) {
        _identity = key;
        _verification = () async {
          final identity = await getJson(
              Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
          ensureCurrent();
          if (identity['ok'] != 1 || '${identity['data']}' != uid)
            throw const HttpException('Private attachment account mismatch');
        }();
      }
      try {
        await _verification;
      } catch (_) {
        if (_identity == key) _verification = null;
        rethrow;
      }
      ensureCurrent();
      if (uri.host != 'attachment.api.weibo.com') {
        if (verifyWebIm == null)
          throw const HttpException('Attachment account unavailable');
        if (_webImIdentity != key || _webImVerification == null) {
          _webImIdentity = key;
          _webImVerification = Future.sync(() => verifyWebIm!(uid));
        }
        final verification = _webImVerification;
        try {
          await verification;
        } catch (_) {
          if (_webImIdentity == key &&
              identical(verification, _webImVerification)) {
            _webImVerification = null;
          }
          rethrow;
        }
        ensureCurrent();
      }
      // Ask the native jar for this exact URL: host-only desktop cookies must
      // not be forwarded to its attachment subdomain.
      var cookies = _usableCookies(await _cookiesFor(uri));
      ensureCurrent();
      if (!cookies.any((c) => c.name == 'SUB') &&
          session.canOpenContent &&
          session.loginFingerprint != null) {
        await session.reassertKnownCookies();
        ensureCurrent();
        await session.restore();
        ensureCurrent();
        cookies = _usableCookies(await _cookiesFor(uri));
        ensureCurrent();
      }
      if (cookies.isEmpty)
        throw const HttpException('Private attachment login unavailable');
      final client = _ensureClient();
      final opened = request =
          await client.getUrl(uri).timeout(const Duration(seconds: 20));
      ensureCurrent();
      opened.followRedirects = false;
      opened.headers.set(HttpHeaders.cookieHeader,
          cookies.map((cookie) => '${cookie.name}=${cookie.value}').join('; '));
      opened.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
      opened.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      opened.headers.set(HttpHeaders.refererHeader, 'https://api.weibo.com/');
      final received =
          await opened.close().timeout(const Duration(seconds: 20));
      http = received.statusCode;
      ensureCurrent();
      final contentType = received.headers.contentType;
      if (received.statusCode != HttpStatus.ok ||
          contentType == null ||
          const {
            'text/html',
            'application/xhtml+xml',
            'application/javascript',
            'text/javascript'
          }.contains(contentType.mimeType)) {
        await received
            .listen((_) {})
            .cancel()
            .then<void>((_) {}, onError: (_) {});
        throw const HttpException('Private attachment unavailable');
      }
      var consumed = false;
      Stream<List<int>> bytes() async* {
        consumed = true;
        try {
          await for (final chunk
              in received.timeout(const Duration(seconds: 30))) {
            ensureCurrent();
            yield chunk;
          }
          ensureCurrent();
          span.finish(DiagnosticOutcome.succeeded, http: http, count: 1);
        } catch (_) {
          span.finish(
              current()
                  ? DiagnosticOutcome.failed
                  : DiagnosticOutcome.cancelled,
              http: http);
          rethrow;
        }
      }

      handedOff = true;
      return MediaResponse(
          bytes: bytes(),
          contentType: contentType.mimeType,
          length: received.contentLength,
          close: () {
            // An unconsumed body keeps its socket checked out; abort it.
            if (!consumed) _abort(opened);
            span.finish(DiagnosticOutcome.cancelled, http: http);
          });
    } catch (_) {
      if (!handedOff) {
        // Covers MediaCacheCancelled after getUrl/close(), timeouts and
        // rejected responses: nothing else will ever read this connection.
        _abort(request);
      }
      span.finish(
          current() ? DiagnosticOutcome.failed : DiagnosticOutcome.cancelled,
          http: http);
      rethrow;
    }
  }

  static void _abort(HttpClientRequest? request) {
    try {
      request?.abort();
    } catch (_) {
      // Aborting an already-finished request is a no-op.
    }
  }

  static final _cookieNameToken = RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$");
  // RFC 6265 cookie-octets: no controls, whitespace, quotes, commas,
  // semicolons or backslashes.
  static final _cookieValueOctets =
      RegExp(r'^[\x21\x23-\x2B\x2D-\x3A\x3C-\x5B\x5D-\x7E]*$');

  /// Drops expired and malformed cookies, which must never be sent.
  static List<Cookie> _usableCookies(List<Cookie> cookies) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      for (final cookie in cookies)
        if (_cookieNameToken.hasMatch(cookie.name) &&
            cookie.value is String &&
            WebSession.hasCookieValue(cookie) &&
            _cookieValueOctets.hasMatch(cookie.value as String) &&
            !(cookie.isSessionOnly != true &&
                cookie.expiresDate != null &&
                cookie.expiresDate! > 0 &&
                cookie.expiresDate! <= now))
          cookie
    ];
  }
}
