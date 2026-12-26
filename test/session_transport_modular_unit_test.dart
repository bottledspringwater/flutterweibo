import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as webview;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/session/http/native_http_headers.dart';
import 'package:flutterweibo/session/http/native_client_core.dart';
import 'package:flutterweibo/session/http/native_http_request.dart';
import 'package:flutterweibo/session/http/native_http_response.dart';
import 'package:flutterweibo/session/http/native_weibo_http_client.dart';
import 'package:flutterweibo/session/request_scheduler.dart';
import 'package:flutterweibo/session/transport/article_reader.dart';
import 'package:flutterweibo/session/transport/json_reader.dart';
import 'package:flutterweibo/session/transport/photo_upload_support.dart';
import 'package:flutterweibo/session/transport/search_html_reader.dart';
import 'package:flutterweibo/session/transport/session_coordinator.dart';
import 'package:flutterweibo/session/transport/transport_connection.dart';
import 'package:flutterweibo/session/transport/transport_policy.dart';
import 'package:flutterweibo/session/transport/weibo_json_codec.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

class _MemoryCookieStore extends SessionCookieStore {
  _MemoryCookieStore(this.site);

  final WeiboSite site;

  @override
  Future<List<webview.Cookie>> read(
      webview.InAppWebViewController? controller) async {
    final domain = site == WeiboSite.mobile ? '.weibo.cn' : '.weibo.com';
    return [
      webview.Cookie(name: 'SUB', value: 'sub-token', domain: domain),
      webview.Cookie(name: 'XSRF-TOKEN', value: 'xsrf-token', domain: domain),
    ];
  }

  @override
  Future<String> userAgent() async => WeiboSite.desktopUserAgent;

  @override
  Future<void> write(io.Cookie cookie) async {}

  @override
  Future<bool> clear() async => true;
}

class _FakeRequest extends Fake implements io.HttpClientRequest {
  _FakeRequest(this.method, this.uri, this._onClose);

  @override
  final String method;
  @override
  final Uri uri;
  final Future<io.HttpClientResponse> Function(_FakeRequest) _onClose;
  @override
  final NativeHttpHeaders headers = createNativeHttpHeaders();
  @override
  bool followRedirects = true;
  @override
  int contentLength = -1;
  final _bytes = <int>[];

  @override
  void add(List<int> data) => _bytes.addAll(data);

  @override
  void write(Object? object) => _bytes.addAll(utf8.encode('$object'));

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}

  @override
  Future<io.HttpClientResponse> close() => _onClose(this);
}

class _FakeResponse extends Stream<List<int>>
    implements io.HttpClientResponse {
  _FakeResponse(
    this.statusCode,
    List<List<int>> chunks, {
    List<(String, String)> rawHeaders = const [],
  }) : _chunks = chunks {
    for (final (name, value) in rawHeaders) {
      addRawNativeHeader(headers, name, value);
    }
    freezeNativeHttpHeaders(headers);
  }

  factory _FakeResponse.text(
    int statusCode,
    String body, {
    List<(String, String)> rawHeaders = const [],
  }) =>
      _FakeResponse(
        statusCode,
        body.isEmpty ? const [] : [utf8.encode(body)],
        rawHeaders: rawHeaders,
      );

  @override
  final int statusCode;
  final List<List<int>> _chunks;
  @override
  final NativeHttpHeaders headers = createNativeHttpHeaders();
  @override
  List<io.Cookie> get cookies => const [];

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.fromIterable(_chunks).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClient extends Fake implements io.HttpClient {
  _FakeHttpClient(this._handler);

  final FutureOr<io.HttpClientResponse> Function(_FakeRequest) _handler;
  final requests = <_FakeRequest>[];

  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 6);

  @override
  Future<io.HttpClientRequest> getUrl(Uri url) async {
    final req = _FakeRequest('GET', url, (r) async => await _handler(r));
    requests.add(req);
    return req;
  }

  @override
  Future<io.HttpClientRequest> postUrl(Uri url) async {
    final req = _FakeRequest('POST', url, (r) async => await _handler(r));
    requests.add(req);
    return req;
  }

  @override
  void close({bool force = false}) {}
}

Future<T> _withConnection<T>(
  WeiboSite site,
  _FakeHttpClient client,
  Future<T> Function(TransportConnection connection, WebSession session) run, {
  DiagnosticLog? diagnostics,
}) =>
    io.HttpOverrides.runZoned(() async {
      final session = WebSession(site: site, store: _MemoryCookieStore(site));
      final connection = TransportConnection(session, diagnostics: diagnostics);
      try {
        return await run(connection, session);
      } finally {
        connection.close();
        session.dispose();
      }
    }, createHttpClient: (_) => client);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('weibo_json_codec', () {
    test('decodeWeiboJson classifies HTTP status, WAF HTML, and JSON shapes',
        () {
      final ok = decodeWeiboJsonRecord(
          (200, '{"ok":1,"data":{"v":2}}', '/ajax/statuses/show/12345', 'desktop'));
      expect(ok['ok'], 1);
      expect(ok['data']['v'], 2);

      for (final shape in ['[]', 'null', '123', '"text"', 'true']) {
        expect(
          () => decodeWeiboJson(200, shape,
              endpoint: '/ajax/statuses/show', source: 'desktop'),
          throwsA(isA<FeedException>()
              .having((e) => e.kind, 'kind', FeedErrorKind.invalidResponse)
              .having((e) => e.needsSession, 'needsSession', isFalse)
              .having((e) => e.rateLimited, 'rateLimited', isFalse)
              .having((e) => e.httpStatus, 'httpStatus', 200)),
          reason: shape,
        );
      }

      for (final waf in ['', '<html>login</html>', '{"broken']) {
        expect(
          () => decodeWeiboJson(200, waf,
              endpoint: 'https://weibo.com/ajax/profile/info?uid=987654',
              source: 'desktop'),
          throwsA(isA<FeedException>()
              .having((e) => e.kind, 'kind', FeedErrorKind.wafChallenge)
              .having((e) => e.needsSession, 'needsSession', isTrue)
              .having((e) => e.rateLimited, 'rateLimited', isTrue)
              .having((e) => e.errorType, 'errorType', 'FormatException')
              .having((e) => e.endpoint, 'endpoint', '/ajax/profile/info')),
          reason: waf,
        );
      }

      for (final (status, kind, needsSession, rateLimited, copy) in [
        (301, FeedErrorKind.sessionExpired, true, false,
            Copy.yourWebSessionHasExpiredPleaseLog),
        (307, FeedErrorKind.sessionExpired, true, false,
            Copy.yourWebSessionHasExpiredPleaseLog),
        (401, FeedErrorKind.sessionExpired, true, false,
            Copy.yourWebSessionHasExpiredPleaseLog),
        (403, FeedErrorKind.rateLimited, true, true,
            Copy.weiboRateLimitedTryAgainLater),
        (418, FeedErrorKind.rateLimited, false, true,
            Copy.weiboRateLimitedTryAgainLater),
        (429, FeedErrorKind.rateLimited, false, true,
            Copy.weiboRateLimitedTryAgainLater),
        (432, FeedErrorKind.rateLimited, false, true,
            Copy.weiboRateLimitedTryAgainLater),
        (500, FeedErrorKind.serverError, false, false,
            Copy.weiboServerErrorTryAgainLater),
        (503, FeedErrorKind.serverError, false, false,
            Copy.weiboServerErrorTryAgainLater),
        (204, FeedErrorKind.serverError, false, false,
            Copy.networkRequestFailedTryAgainOrCheck),
        (404, FeedErrorKind.serverError, false, false,
            Copy.networkRequestFailedTryAgainOrCheck),
      ]) {
        expect(
          () => decodeWeiboJson(status, '',
              endpoint: '/ajax/statuses/show/99999', source: 'desktop'),
          throwsA(isA<FeedException>()
              .having((e) => e.kind, 'kind', kind)
              .having((e) => e.needsSession, 'needsSession', needsSession)
              .having((e) => e.rateLimited, 'rateLimited', rateLimited)
              .having((e) => e.displayMessage, 'displayMessage', copy)
              .having((e) => e.httpStatus, 'httpStatus', status)
              .having((e) => e.endpoint, 'endpoint', '/ajax/statuses/show/:id')
              .having((e) => e.source, 'source', 'desktop')),
          reason: 'HTTP $status',
        );
      }
    });

    test('decodeWeiboWriteJson handles /ajax/feed/throwbatch 200/204 and wraps errors',
        () {
      for (final (status, body) in [
        (200, ''),
        (200, '  \n '),
        (200, '1'),
        (200, 'ok'),
        (200, 'true'),
        (200, '[]'),
        (204, ''),
        (204, ' 1 '),
        (204, 'ok'),
        (204, 'true'),
        (204, '[]'),
        (204, '{"ok":1,"msg":"done"}'),
      ]) {
        final decoded = decodeWeiboWriteJson(status, body,
            endpoint: '/ajax/feed/throwbatch', source: 'desktop');
        expect(decoded['ok'], 1, reason: '$status:$body');
      }

      expect(
        decodeWeiboWriteJson(204, '{"ok":0,"errno":100005}',
            endpoint: '/ajax/feed/throwbatch')['errno'],
        100005,
      );

      expect(
        () => decodeWeiboWriteJson(204, '<html>login</html>',
            endpoint: '/ajax/feed/throwbatch', source: 'desktop'),
        throwsA(isA<FeedException>()
            .having((e) => e.displayMessage, 'msg',
                Copy.unableToConfirmTheResultRefreshBefore)
            .having((e) => e.kind, 'kind', FeedErrorKind.wafChallenge)
            .having((e) => e.needsSession, 'needsSession', isTrue)
            .having((e) => e.rateLimited, 'rateLimited', isTrue)
            .having((e) => e.httpStatus, 'httpStatus', 200)),
      );

      for (final (status, body, kind, needsSession, rateLimited) in [
        (204, '', FeedErrorKind.serverError, false, false),
        (200, '[]', FeedErrorKind.invalidResponse, false, false),
        (200, '<html>', FeedErrorKind.wafChallenge, true, true),
        (403, '', FeedErrorKind.rateLimited, true, true),
        (418, '', FeedErrorKind.rateLimited, false, true),
      ]) {
        expect(
          () => decodeWeiboWriteJson(status, body,
              endpoint: '/ajax/statuses/createFavorites', source: 'desktop'),
          throwsA(isA<FeedException>()
              .having((e) => e.displayMessage, 'msg',
                  Copy.unableToConfirmTheResultRefreshBefore)
              .having((e) => e.kind, 'kind', kind)
              .having((e) => e.needsSession, 'needsSession', needsSession)
              .having((e) => e.rateLimited, 'rateLimited', rateLimited)
              .having((e) => e.httpStatus, 'httpStatus', status)),
          reason: '$status:$body',
        );
      }
    });
  });

  group('transport_policy and rate-limit cooldown headers', () {
    test('writeAuthCode and writeAuthCodeFromBody inspect auth codes safely', () {
      expect(writeAuthCode(null), isNull);
      expect(writeAuthCode({'ok': -100}), -100);
      expect(writeAuthCode({'ok': '-100'}), -100);
      expect(writeAuthCode({'ok': 10006}), isNull);
      for (final code in writeAuthErrorCodes) {
        expect(writeAuthCode({'errno': code}), code);
        expect(writeAuthCode({'error_code': '$code'}), code);
        expect(writeAuthCode({'code': code}), code);
      }
      expect(writeAuthCode({'errno': 100005}), isNull);
      expect(writeAuthCodeFromBody(''), isNull);
      expect(writeAuthCodeFromBody('<html>403</html>'), isNull);
      expect(writeAuthCodeFromBody('[{"errno":-100}]'), isNull);
      expect(writeAuthCodeFromBody('{bad'), isNull);
      expect(writeAuthCodeFromBody('  {"error_code":"21336"}'), 21336);
    });

    test('status classification, redirect range, and diagnosticTargetFor', () {
      expect(isRedirectStatus(299), isFalse);
      expect(isRedirectStatus(300), isTrue);
      expect(isRedirectStatus(308), isTrue);
      expect(isRedirectStatus(399), isTrue);
      expect(isRedirectStatus(400), isFalse);
      expect(hardRateStatuses, {418, 429, 432});
      expect(rateLimitStatuses, {403, 418, 429, 432});

      expect(diagnosticTargetFor('/api/config'), DiagnosticTarget.identity);
      expect(diagnosticTargetFor('/ajax/statuses/config'),
          DiagnosticTarget.identity);
      expect(
          diagnosticTargetFor('/api/config/list'), DiagnosticTarget.channels);
      expect(diagnosticTargetFor('/ajax/config/get_config'),
          DiagnosticTarget.channels);
      expect(diagnosticTargetFor('/api/feed/trendtop'), DiagnosticTarget.hot);
      expect(diagnosticTargetFor('/api/container/getIndex'),
          DiagnosticTarget.container);
      expect(
          diagnosticTargetFor('/feed/friends'), DiagnosticTarget.following);
      expect(diagnosticTargetFor('/ajax/feed/unreadfriendstimeline'),
          DiagnosticTarget.following);
      expect(diagnosticTargetFor('/ajax/feed/friendstimeline'),
          DiagnosticTarget.latest);
      expect(diagnosticTargetFor('/message/cmt'),
          DiagnosticTarget.receivedComments);
      expect(diagnosticTargetFor('/ajax/message/myCmt'),
          DiagnosticTarget.sentComments);
      expect(diagnosticTargetFor('/message/mentionsAt'),
          DiagnosticTarget.mentionedPosts);
      expect(diagnosticTargetFor('/ajax/comments/mentions'),
          DiagnosticTarget.mentionedComments);
      expect(diagnosticTargetFor('/ajax/message/attitudes'),
          DiagnosticTarget.likes);
      expect(diagnosticTargetFor('/unknown/endpoint'), isNull);
    });

    test('allowlist enforces scheme, host, port, userInfo, and site scoping',
        () async {
      expect(isWeiboApiUri(Uri.https('m.weibo.cn', '/api/container/getIndex')),
          isTrue);
      expect(isWeiboApiUri(Uri.parse('http://m.weibo.cn/api/config')), isFalse);
      expect(isWeiboApiUri(Uri.parse('https://m.weibo.cn:8443/api/config')),
          isFalse);
      expect(isWeiboApiUri(Uri.parse('https://u@m.weibo.cn/api/config')),
          isFalse);
      expect(
          isWeiboApiUri(Uri.https('weibo.com', '/ajax/statuses/show'),
              site: WeiboSite.desktop),
          isTrue);
      expect(
          isWeiboApiUri(Uri.https('weibo.com', '/ajax/feed/throwbatch'),
              site: WeiboSite.desktop),
          isFalse);

      final client = _FakeHttpClient((_) => _FakeResponse.text(200, '{"ok":1}'));
      await _withConnection(WeiboSite.mobile, client, (_, session) async {
        final transport = WeiboTransport(session);
        await expectLater(
          Future<Object?>.sync(
              () => transport.getSearchHtml(Uri.https('s.weibo.com', '/weibo'))),
          throwsA(isA<FeedException>()),
        );
        await expectLater(
          Future<Object?>.sync(() => transport.postJson(
              Uri.https('weibo.com', '/ajax/feed/throwbatch'), {})),
          throwsA(isA<FeedException>()),
        );
        await expectLater(
          Future<Object?>.sync(() => transport.postForm(
              Uri.https('m.weibo.cn', '/profile/delMyblog', {'q': '1'}), {})),
          throwsA(isA<FeedException>()),
        );
      });
      await _withConnection(WeiboSite.desktop, client, (_, session) async {
        final transport = WeiboTransport(session);
        await expectLater(
          Future<Object?>.sync(() =>
              transport.getSearchHtml(Uri.https('s.weibo.com', '/invalid'))),
          throwsA(isA<FeedException>()),
        );
        await expectLater(
          Future<Object?>.sync(() => transport.postJson(
              Uri.https('weibo.com', '/ajax/statuses/show'), {})),
          throwsA(isA<FeedException>()),
        );
        await expectLater(
          Future<Object?>.sync(() => transport.postForm(
              Uri.https('weibo.com', '/ajax/feed/throwbatch#frag'), {})),
          throwsA(isA<FeedException>()),
        );
      });
      expect(client.requests, isEmpty);
    });

    test('Retry-After parsing and serverDelay clamp bounds cleanly', () {
      expect(retryDelay(null), isNull);
      expect(retryDelay(''), isNull);
      expect(retryDelay('0'), isNull);
      expect(retryDelay('-10'), isNull);
      expect(retryDelay(' 45 '), const Duration(seconds: 45));
      expect(retryDelay('99999'), const Duration(hours: 2));
      expect(retryDelay('not-a-date'), isNull);

      final pastDate =
          io.HttpDate.format(DateTime.now().toUtc().subtract(const Duration(seconds: 10)));
      expect(retryDelay(pastDate), isNull);
      final farFutureDate =
          io.HttpDate.format(DateTime.now().toUtc().add(const Duration(hours: 5)));
      expect(retryDelay(farFutureDate), const Duration(hours: 2));

      final validResp = _FakeResponse.text(429, '',
          rawHeaders: [('Retry-After', '120')]);
      expect(serverDelay(validResp), const Duration(seconds: 120));

      final multiResp = _FakeResponse.text(429, '', rawHeaders: [
        ('Retry-After', '30'),
        ('retry-after', '60'),
      ]);
      expect(serverDelay(multiResp), isNull);

      final scheduler = RequestScheduler()
        ..noteRateLimit(serverDelay(_FakeResponse.text(429, '',
            rawHeaders: [('Retry-After', '1800')])));
      expect(scheduler.isRateLimited, isTrue);
      expect(scheduler.rateLimitedUntil!.difference(DateTime.now()).inMinutes,
          greaterThanOrEqualTo(25));
    });
  });

  group('native_http_headers and native_http_client', () {
    setUp(NativeWeiboHttpClient.debugReset);
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(NativeWeiboHttpClient.defaultChannel, null);
      NativeWeiboHttpClient.debugReset();
    });

    test('NativeHttpHeaders normalizes case, dates, host/port, and immutability',
        () {
      final headers = createNativeHttpHeaders();
      headers.add('X-Custom', ['one', 2]);
      headers.add('x-custom', 'three');
      expect(headers['X-CUSTOM'], ['one', '2', 'three']);
      expect(nativeHeaderOriginalName(headers, 'x-custom'), 'X-Custom');
      expect(() => headers.value('x-custom'), throwsA(isA<io.HttpException>()));

      final iterated = <String, List<String>>{};
      headers.forEach((name, values) => iterated[name] = values);
      expect(() => iterated['x-custom']!.add('mutated'), throwsUnsupportedError);

      headers.set('x-custom', 'only');
      expect(nativeHeaderOriginalName(headers, 'x-custom'), 'x-custom');
      expect(headers.value('X-Custom'), 'only');
      headers.set('x-custom', const <String>[]);
      expect(headers['x-custom'], isNull);

      headers.remove('X-Missing', 'x');
      headers.add('X-Rem', 'a');
      headers.add('X-Rem', 'b');
      headers.remove('x-rem', 'a');
      expect(headers.value('x-rem'), 'b');
      headers.remove('x-rem', 'b');
      expect(headers['x-rem'], isNull);

      headers.host = 'weibo.com:8443';
      expect(headers.host, 'weibo.com');
      expect(headers.port, 8443);
      headers.host = '[::1]';
      expect(headers.host, '[::1]');
      expect(headers.port, isNull);
      headers.host = '[::1]:9443';
      expect(headers.host, '[::1]');
      expect(headers.port, 9443);

      headers.chunkedTransferEncoding = true;
      expect(headers.chunkedTransferEncoding, isTrue);
      headers.chunkedTransferEncoding = false;
      expect(headers.chunkedTransferEncoding, isFalse);
      headers.persistentConnection = false;
      expect(headers.persistentConnection, isFalse);
      headers.persistentConnection = true;
      expect(headers.persistentConnection, isTrue);
      headers.contentLength = 128;
      expect(headers.contentLength, 128);
      headers.contentLength = -1;
      expect(headers.contentLength, -1);

      final when = DateTime.utc(2026, 5, 6, 7, 8, 9);
      headers.date = when;
      headers.expires = when;
      headers.ifModifiedSince = when;
      expect(headers.date, when);
      expect(headers.expires, when);
      expect(headers.ifModifiedSince, when);
      headers.set('Date', 'invalid-date');
      expect(headers.date, isNull);

      freezeNativeHttpHeaders(headers);
      expect(() => headers.set('X-New', '1'), throwsA(isA<io.HttpException>()));
      expect(() => headers.clear(), throwsA(isA<io.HttpException>()));
    });

    test('NativeHttpClientRequest merges Cookie headers/cookies and skips engine headers',
        () async {
      late Map<Object?, Object?> sent;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(NativeWeiboHttpClient.defaultChannel,
              (call) async {
        sent = call.arguments as Map<Object?, Object?>;
        return {
          'statusCode': 303,
          'reasonPhrase': 'See Other',
          'protocol': 'h3',
          'headers': {'Location': '/next', 'Set-Cookie': ['A=1; Path=/', '=bad']},
          'body': [123, 125],
        };
      });
      final client = NativeWeiboHttpClient()..userAgent = 'ClientUA';
      final req = await client.postUrl(Uri.https('weibo.com', '/ajax/test'));
      req.headers.set('Host', 'ignored.example');
      req.headers.set('Transfer-Encoding', 'chunked');
      req.headers.add('Cookie', 'SUB=s1');
      req.cookies.add(io.Cookie('XSRF-TOKEN', 't1'));
      final res = await req.close();

      final wire = [
        for (final entry in sent['headers'] as List)
          ((entry as List)[0] as String, entry[1] as String)
      ];
      expect(wire, contains(('Cookie', 'SUB=s1; XSRF-TOKEN=t1')));
      expect(wire, contains(('User-Agent', 'ClientUA')));
      expect(wire.any((e) => e.$1.toLowerCase() == 'host'), isFalse);
      expect(wire.any((e) => e.$1.toLowerCase() == 'transfer-encoding'), isFalse);
      expect(sent['body'], isNull);

      expect(res.statusCode, 303);
      expect(res.isRedirect, isTrue);
      expect(res.cookies.single.name, 'A');
      expect(utf8.decode(await res.expand((c) => c).toList()), '{}');
      expect(() => res.redirect(), throwsA(isA<io.RedirectException>()));
      expect(() => res.detachSocket(), throwsUnsupportedError);
      client.close(force: true);
      expect(
        () => client.getUrl(Uri.https('weibo.com', '/')),
        throwsStateError,
      );
    });

    test('nativeResponseFromReply validates statusCode and handles empty/bad replies',
        () {
      expect(
        () => nativeResponseFromReply(
            {'statusCode': '200'}, 'GET', Uri.https('weibo.com', '/')),
        throwsA(isA<io.HttpException>()),
      );
      final resp = nativeResponseFromReply(
        {'statusCode': 204},
        'POST',
        Uri.https('weibo.com', '/ajax/feed/throwbatch'),
      );
      expect(resp.cookies, isEmpty);
      expect(resp.contentLength, 0);
      expect(resp.isRedirect, isFalse);
    });
  });

  group('photo_upload_support', () {
    test('detects magic bytes and validates size/MIME in uploadPhotoType', () {
      final jpg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0]);
      final png = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
      final gif = Uint8List.fromList(ascii.encode('GIF89a'));
      final webp = Uint8List.fromList([
        ...ascii.encode('RIFF'),
        0, 0, 0, 0,
        ...ascii.encode('WEBP'),
      ]);
      final bmp = Uint8List.fromList(ascii.encode('BM\x00\x00'));

      expect(uploadPhotoType(jpg, null, maxBytes: 1024), 'jpg');
      expect(uploadPhotoType(png, null, maxBytes: 1024), 'png');
      expect(uploadPhotoType(gif, null, maxBytes: 1024), 'gif');
      expect(uploadPhotoType(webp, null, maxBytes: 1024), 'webp');
      expect(uploadPhotoType(bmp, null, maxBytes: 1024), 'bmp');
      expect(photoUploadMime['jpeg'], 'image/jpeg');
      expect(chatPhotoFormats.contains('webp'), isFalse);

      expect(
        () => uploadPhotoType(Uint8List(0), 'jpg', maxBytes: 1024),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.composerPhotoTooLarge)),
      );
      expect(
        () => uploadPhotoType(jpg, 'jpg', maxBytes: jpg.length),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.composerPhotoTooLarge)),
      );
      expect(
        () => uploadPhotoType(
            Uint8List.fromList(ascii.encode('BAD!')), null,
            maxBytes: 1024),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.composerUnsupportedPhoto)),
      );
      expect(
        () => uploadPhotoType(jpg, 'tiff', maxBytes: 1024),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.composerUnsupportedPhoto)),
      );
    });

    test('parses picupload JSON/JSONP/PID and computes CRC32/MD5 digests', () {
      expect(desktopPhotoUploadJson(''), isNull);
      expect(desktopPhotoUploadJson('<html>no json</html>'), isNull);
      expect(desktopPhotoUploadJson('{malformed}'), isNull);
      expect(desktopPhotoUploadJson('[{"pid":"abc"}]'), isNull);
      expect(desktopPhotoUploadJson('{"ok":1} trailing'), {'ok': 1});
      expect(
        desktopPhotoUploadJson('<script>cb({"data":{"pid":"p_1"}});</script>'),
        {
          'data': {'pid': 'p_1'}
        },
      );

      expect(desktopPhotoUploadPid(null), isNull);
      expect(desktopPhotoUploadPid({'ret': false, 'pid': 'abc'}), isNull);
      expect(desktopPhotoUploadPid({'ok': '0', 'pid': 'abc'}), isNull);
      expect(desktopPhotoUploadPid({'ok': false, 'pid': 'abc'}), isNull);
      expect(
        desktopPhotoUploadPid({
          'data': {
            'pics': {
              'pic_2': {'pid': 'second'},
              'pic_1': {'pid': 'first_1'},
            }
          }
        }),
        'first_1',
      );
      expect(
        desktopPhotoLoginResponse.hasMatch('https://passport.weibo.com/login'),
        isTrue,
      );
      expect(
        desktopPhotoLoginResponse.hasMatch('//login.sina.com.cn/sso/login.php'),
        isTrue,
      );
      expect(desktopPhotoLoginResponse.hasMatch('{"code":"A00006"}'), isTrue);
      expect(desktopPhotoLoginResponse.hasMatch('{"code":"A000060"}'), isFalse);

      final (crc, md5Hex) = desktopPhotoDigests(Uint8List.fromList(ascii.encode('123456789')));
      expect(crc, 0xcbf43926);
      expect(md5Hex, '25f9e794323b453885f5181f1b624d0b');
      expect(nextMultipartBoundary(), startsWith('weibo-'));
    });
  });

  group('json_reader, search_html_reader, and article_reader boundaries', () {
    test('readBody handles 0-chunk, multi-chunk UTF-8, and size limits', () async {
      final client = _FakeHttpClient((_) => _FakeResponse.text(200, '{}'));
      await _withConnection(WeiboSite.mobile, client, (conn, _) async {
        expect(await conn.readBody(_FakeResponse(200, const [])), '');
        expect(
          await conn.readBody(_FakeResponse(200, [
            [0xe4, 0xb8],
            [0xad, 0xe6, 0x96, 0x87],
          ])),
          '中文',
        );
        expect(
          await conn.readBody(_FakeResponse(200, [
            [1, 2, 3],
            [4, 5, 6],
          ]), limit: 5),
          isNull,
        );
        expect(
          await conn.readBody(_FakeResponse(200, [
            [0xff, 0x41],
          ]), limit: 10),
          isNotNull,
        );
        await expectLater(
          conn.readBody(_FakeResponse(200, [
            [0xff],
          ])),
          throwsA(isA<FormatException>()),
        );
      });
    });

    test('NativeHttpClientRequest write helpers and nativeRequestCompletion settle properly',
        () async {
      late Map<Object?, Object?> sent;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(NativeWeiboHttpClient.defaultChannel,
              (call) async {
        sent = call.arguments as Map<Object?, Object?>;
        return {'statusCode': 200, 'body': Uint8List(0)};
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
                NativeWeiboHttpClient.defaultChannel, null);
        NativeWeiboHttpClient.debugReset();
      });

      final core = NativeClientCore(
        channel: NativeWeiboHttpClient.defaultChannel,
        fallbackFactory: io.HttpClient.new,
        requestTimeout: const Duration(seconds: 10),
      );
      final req = createNativeHttpRequest(
          core, 'POST', Uri.https('weibo.com', '/ajax/test'), 'req-1');
      final doneFuture = nativeRequestCompletion(req);
      req.writeAll(['a', 'b'], ',');
      req.writeCharCode(0x21);
      req.writeln('end');
      await req.flush();
      final res = await req.close();
      expect(await doneFuture, same(res));
      expect(utf8.decode(sent['body'] as Uint8List), 'a,b!end\n');
      expect(() => req.add([1]), throwsStateError);
    });

    test('SessionTransportCoordinator isolates cloneJsonMap and validates identity cache',
        () {
      final original = <String, dynamic>{
        'nested': <Object, dynamic>{1: <dynamic>[1, 2]},
      };
      final cloned = cloneJsonMap(original);
      ((cloned['nested'] as Map)['1'] as List).add(3);
      expect((original['nested'] as Map)[1], [1, 2]);

      final coord = SessionTransportCoordinator(RequestScheduler());
      final dirUri = Uri.https('m.weibo.cn', '/api/config/list');
      final dirKey = coord.identityCacheKey(WeiboSite.mobile, dirUri)!;
      coord.writeIdentity(dirKey, WeiboSite.mobile, 1, {
        'ok': 1,
        'data': {'channel': []},
      });
      expect(coord.readIdentity(dirKey, 1), isNotNull);
      expect(coord.readIdentity(dirKey, 2), isNull);

      coord.writeIdentity(dirKey, WeiboSite.mobile, 3, {
        'ok': 1,
        'data': {'channel': []},
      });
      coord.invalidateDirectory();
      expect(coord.readIdentity(dirKey, 3), isNull);

      coord.writeIdentity('mobile:config', WeiboSite.mobile, 1, {
        'ok': 1,
        'data': {'login': false, 'uid': '123'},
      });
      expect(coord.readIdentity('mobile:config', 1), isNull);
    });

    test('json_reader isolates coalesced reads, caches identity, and respects generation',
        () async {
      var calls = 0;
      final gate = Completer<void>();
      final largePad = List.filled(20000, 'a').join();
      final client = _FakeHttpClient((req) async {
        calls++;
        if (req.uri.path == '/ajax/statuses/config') {
          await gate.future;
          return _FakeResponse.text(200, '{"ok":1,"data":"7788","nested":{"a":[1]}}');
        }
        if (req.uri.queryParameters['err'] == 'large500') {
          return _FakeResponse.text(500, largePad);
        }
        if (req.uri.queryParameters['large'] == '1') {
          return _FakeResponse.text(200, '{"ok":1,"data":{"pad":"$largePad"}}');
        }
        return _FakeResponse.text(200, '{"ok":1,"data":{"items":[1,2]}}');
      });
      await _withConnection(WeiboSite.desktop, client, (conn, _) async {
        final cfg = Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'});
        final f1 = conn.fetchJson(cfg);
        final f2 = conn.fetchJson(cfg);
        await Future<void>.delayed(Duration.zero);
        gate.complete();
        final r1 = await f1;
        final r2 = await f2;
        expect(calls, 1);
        ((r1['nested'] as Map)['a'] as List).add(99);
        expect((r2['nested'] as Map)['a'], [1]);

        final feed = Uri.https('weibo.com', '/ajax/feed/friendstimeline');
        final single = await conn.fetchJson(feed);
        expect(single['data']['items'], [1, 2]);
        expect(calls, 2);

        final largeRes = await conn.fetchJson(
          Uri.https('weibo.com', '/ajax/feed/friendstimeline', {'large': '1'}),
          backgroundDecode: true,
        );
        expect(largeRes['ok'], 1);

        await expectLater(
          conn.fetchJson(
            Uri.https('weibo.com', '/ajax/feed/friendstimeline', {'err': 'large500'}),
            backgroundDecode: true,
          ),
          throwsA(isA<FeedException>()
              .having((e) => e.kind, 'kind', FeedErrorKind.serverError)
              .having((e) => e.httpStatus, 'httpStatus', 500)),
        );
      });
    });

    test('search_html_reader handles empty 200, 503, non-login 302, and transient retry',
        () async {
      var attempt = 0;
      final client = _FakeHttpClient((req) {
        attempt++;
        return switch (req.uri.queryParameters['case']) {
          'empty' => _FakeResponse.text(200, ''),
          '503' => _FakeResponse.text(503, 'busy'),
          'other302' => _FakeResponse.text(302, '',
              rawHeaders: [('Location', 'https://s.weibo.com/other')]),
          'retry' when attempt == 1 => throw const io.SocketException('reset'),
          _ => _FakeResponse.text(200, '<div>ok</div>'),
        };
      });
      await _withConnection(WeiboSite.desktop, client, (conn, _) async {
        await expectLater(
          conn.fetchSearchHtml(Uri.https('s.weibo.com', '/weibo', {'case': 'empty'})),
          throwsA(isA<FeedException>()
              .having((e) => e.kind, 'kind', FeedErrorKind.invalidResponse)),
        );
        await expectLater(
          conn.fetchSearchHtml(Uri.https('s.weibo.com', '/weibo', {'case': '503'})),
          throwsA(isA<FeedException>()
              .having((e) => e.kind, 'kind', FeedErrorKind.serverError)
              .having((e) => e.httpStatus, 'httpStatus', 503)),
        );
        await expectLater(
          conn.fetchSearchHtml(
              Uri.https('s.weibo.com', '/weibo', {'case': 'other302'})),
          throwsA(isA<FeedException>()
              .having((e) => e.kind, 'kind', FeedErrorKind.serverError)
              .having((e) => e.needsSession, 'needsSession', isFalse)),
        );
        attempt = 0;
        expect(
          await conn.fetchSearchHtml(
              Uri.https('s.weibo.com', '/weibo', {'case': 'retry'})),
          '<div>ok</div>',
        );
        expect(attempt, 2);
      });
    });

    test('article_reader checks paywall/invisible text, redirects, cookie isolation, and card fallback',
        () async {
      final seen = <(Uri, bool)>[];
      final client = _FakeHttpClient((req) {
        final hasCookie = (req.headers.value(io.HttpHeaders.cookieHeader) ?? '').isNotEmpty;
        seen.add((req.uri, hasCookie));
        if (req.uri.host == 'weibo.com' && req.uri.path == '/ttarticle/p/show') {
          if (req.uri.queryParameters['id'] == '1000000001' &&
              req.uri.queryParameters['v'] != '2') {
            return _FakeResponse.text(302, '', rawHeaders: [
              ('Location', '/ttarticle/p/show?id=1000000001&v=2')
            ]);
          }
          if (req.uri.queryParameters['id'] == '1000000002') {
            return _FakeResponse.text(
              200,
              '<div class="WB_editor_iframe"><script>x=1</script><p>\u200B\uFEFF \n</p></div>',
              rawHeaders: [('Content-Type', 'text/html; charset=utf-8')],
            );
          }
          if (req.uri.queryParameters['id'] == '1000000003') {
            return _FakeResponse.text(
              200,
              '<div class="WB_editor_iframe"><img src="https://wx1.sinaimg.cn/1.jpg"></div>',
              rawHeaders: [('Content-Type', 'text/html')],
            );
          }
          return _FakeResponse.text(
            200,
            '<div class="WB_editor_iframe"><div><span>Readable</span></div></div>',
            rawHeaders: [('Content-Type', 'text/html')],
          );
        }
        if (req.uri.host == 'weibo.com' && req.uri.path == '/ttarticle/x/m/aj/detail') {
          return _FakeResponse.text(200, '<html>gate</html>');
        }
        if (req.uri.host == 'card.weibo.com') {
          return _FakeResponse.text(
              200, '{"code":100000,"data":{"content":"<p>FromCard</p>"}}');
        }
        return _FakeResponse.text(404, '');
      });

      await _withConnection(WeiboSite.desktop, client, (conn, _) async {
        expect(
          await conn.fetchArticleHtml(Uri.https('example.com', '/not-article')),
          isNull,
        );

        final redirected = await conn.fetchArticleHtml(
            Uri.https('weibo.com', '/ttarticle/p/show', {'id': '1000000001'}));
        expect(redirected, contains('Readable'));

        final imgOnly = await conn.fetchArticleHtml(
            Uri.https('weibo.com', '/ttarticle/p/show', {'id': '1000000003'}));
        expect(imgOnly, contains('<img'));

        seen.clear();
        final fromCard = await conn.fetchArticleHtml(
            Uri.https('weibo.com', '/ttarticle/p/show', {'id': '1000000002'}));
        expect(fromCard, contains('FromCard'));
        expect(seen.where((e) => e.$1.host == 'card.weibo.com').single.$2,
            isFalse);
      });

      final mobileClient = _FakeHttpClient((_) => _FakeResponse.text(200, ''));
      await _withConnection(WeiboSite.mobile, mobileClient, (conn, _) async {
        expect(
          await conn.fetchArticleHtml(
              Uri.https('weibo.com', '/ttarticle/p/show', {'id': '1000000001'})),
          isNull,
        );
      });
      expect(mobileClient.requests, isEmpty);

        var detailHits = 0;
        var cardHits = 0;
        final vplusAndRedirectClient = _FakeHttpClient((req) {
          if (req.uri.queryParameters['id'] == '1000000004') {
            return _FakeResponse.text(302, '', rawHeaders: [
              ('Location', '/ttarticle/p/show?id=1000000004&hop=1')
            ]);
          }
          if (req.uri.path == '/ttarticle/p/show') {
            return _FakeResponse.text(
              200,
              '<div id="vplus_payread" action-data=\'{"pay_status":0}\'></div>'
              '<div class="WB_editor_iframe"><p>Preview</p></div>',
              rawHeaders: [('Content-Type', 'text/html')],
            );
          }
          if (req.uri.path == '/ttarticle/x/m/aj/detail') {
            detailHits++;
            return _FakeResponse.text(429, '');
          }
          if (req.uri.host == 'card.weibo.com') {
            cardHits++;
          }
          return _FakeResponse.text(404, '');
        });
        await _withConnection(WeiboSite.desktop, vplusAndRedirectClient,
            (conn, _) async {
          expect(
            await conn.fetchArticleHtml(
                Uri.https('weibo.com', '/ttarticle/p/show', {'id': '1000000004'})),
            isNull,
          );
          expect(
            await conn.fetchArticleHtml(
                Uri.https('weibo.com', '/ttarticle/p/show', {'id': '1000000005'})),
            contains('Preview'),
          );
          expect(detailHits, 1);
          expect(cardHits, 0);
          expect(conn.isRateLimited, isTrue);
        });
    });
  });
}
