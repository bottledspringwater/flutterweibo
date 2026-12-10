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
  static HttpClient? _sharedClient;

  static HttpClient _defaultSharedClient() => _sharedClient ??= HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..maxConnectionsPerHost = 4;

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
        await verifyWebIm!(uid);
        ensureCurrent();
      }
      // Ask the native jar for this exact URL: host-only desktop cookies must
      // not be forwarded to its attachment subdomain.
      final cookies = await _cookiesFor(uri);
      ensureCurrent();
      if (cookies.isEmpty)
        throw const HttpException('Private attachment login unavailable');
      final client = _defaultSharedClient();
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 20));
      ensureCurrent();
      request.followRedirects = false;
      request.headers.set(HttpHeaders.cookieHeader,
          cookies.map((cookie) => '${cookie.name}=${cookie.value}').join('; '));
      request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      request.headers.set(HttpHeaders.refererHeader, 'https://api.weibo.com/');
      final response =
          await request.close().timeout(const Duration(seconds: 20));
      http = response.statusCode;
      ensureCurrent();
      final contentType = response.headers.contentType;
      if (response.statusCode != HttpStatus.ok ||
          contentType == null ||
          const {
            'text/html',
            'application/xhtml+xml',
            'application/javascript',
            'text/javascript'
          }.contains(contentType.mimeType)) {
        await response
            .listen((_) {})
            .cancel()
            .then<void>((_) {}, onError: (_) {});
        throw const HttpException('Private attachment unavailable');
      }
      Stream<List<int>> bytes() async* {
        try {
          await for (final chunk
              in response.timeout(const Duration(seconds: 30))) {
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

      return MediaResponse(
          bytes: bytes(),
          contentType: contentType.mimeType,
          length: response.contentLength,
          close: () {
            span.finish(DiagnosticOutcome.cancelled, http: http);
          });
    } catch (_) {
      span.finish(
          current() ? DiagnosticOutcome.failed : DiagnosticOutcome.cancelled,
          http: http);
      rethrow;
    }
  }
}
