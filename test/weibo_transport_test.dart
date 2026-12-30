import 'package:flutterweibo/session/request_scheduler.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/search/hot_search_api.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/session/weibo_site.dart';

class _TestCookieStore extends SessionCookieStore {
  _TestCookieStore(this.site);

  final WeiboSite site;

  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async {
    final domain = site == WeiboSite.mobile ? '.weibo.cn' : '.weibo.com';
    return [
      Cookie(name: 'SUB', value: 'synthetic-session', domain: domain),
      Cookie(name: 'XSRF-TOKEN', value: 'xsrf-1', domain: domain),
    ];
  }

  @override
  Future<String> userAgent() async => 'test-ua';

  @override
  Future<void> write(io.Cookie cookie) async {}

  @override
  Future<bool> clear() async => true;
}

class _TestHeaders implements io.HttpHeaders {
  final values = <String, Object>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestRequest implements io.HttpClientRequest {
  _TestRequest(this._onClose);

  final Future<io.HttpClientResponse> Function(_TestRequest) _onClose;
  final body = StringBuffer();
  @override
  int contentLength = -1;
  @override
  void add(List<int> data) => body.write(String.fromCharCodes(data));
  final rawHeaders = _TestHeaders();
  @override
  io.HttpHeaders get headers => rawHeaders;
  @override
  bool followRedirects = false;

  @override
  void write(Object? object) => body.write(object);

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}

  @override
  Future<io.HttpClientResponse> close() => _onClose(this);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestResponse extends Stream<List<int>> implements io.HttpClientResponse {
  _TestResponse(this.statusCode, this._body);

  @override
  final int statusCode;
  final String _body;

  @override
  List<io.Cookie> get cookies => const [];

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(utf8.encode(_body)).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestHttpClient implements io.HttpClient {
  _TestHttpClient(this._handler);

  final Future<io.HttpClientResponse> Function(String, Uri, _TestRequest)
      _handler;
  final calls = <(String, Uri, _TestRequest)>[];

  @override
  Duration? connectionTimeout;

  @override
  Future<io.HttpClientRequest> getUrl(Uri uri) async {
    late final _TestRequest req;
    req = _TestRequest((r) => _handler('GET', uri, r));
    calls.add(('GET', uri, req));
    return req;
  }

  @override
  Future<io.HttpClientRequest> postUrl(Uri uri) async {
    late final _TestRequest req;
    req = _TestRequest((r) => _handler('POST', uri, r));
    calls.add(('POST', uri, req));
    return req;
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final (photo, body, auth, code) in [
    (false, '{"ok":-100}', true, -100),
    (false, '{"ok":0,"error_code":"21332"}', true, 21332),
    (false, '', false, null),
    (false, '<html>challenge</html>', false, null),
    (true, '{"errno":-100}', true, -100),
    (true, '<html>https://passport.weibo.com/login</html>', true, null),
    (true, '<html>challenge</html>', false, null),
  ]) {
    final channel = photo ? 'photo' : 'form';
    test('desktop $channel 403 classifies "$body"', () async {
      final client =
          _TestHttpClient((_, __, ___) async => _TestResponse(403, body));
      await io.HttpOverrides.runZoned(() async {
        final session = WebSession(
            site: WeiboSite.desktop,
            store: _TestCookieStore(WeiboSite.desktop));
        final transport = WeiboTransport(session);
        addTearDown(session.dispose);
        addTearDown(transport.close);
        var rejected = 0;
        session.onAuthenticationRejected = () => rejected++;
        final result = photo
            ? transport.uploadDesktopPostPhoto(io.File('unused.jpg'),
                uid: '1',
                preparedBytes: Uint8List.fromList([0xff, 0xd8, 0xff]),
                preparedFormat: 'jpg')
            : transport.postForm(Uri.https('weibo.com', '/ajax/message/remind'),
                {'type': 'cmt', 'value': '0'});
        final message = photo
            ? Copy.composerPhotoUploadFailed
            : Copy.unableToConfirmTheResultRefreshBefore;
        final kind =
            auth ? FeedErrorKind.sessionExpired : FeedErrorKind.rateLimited;
        await expectLater(
            result,
            throwsA(isA<FeedException>()
                .having((e) => e.displayMessage, 'message', message)
                .having((e) => e.httpStatus, 'status', 403)
                .having((e) => e.weiboCode, 'code', code)
                .having((e) => e.needsSession, 'needsSession', auth || !photo)
                .having((e) => e.rateLimited, 'limited', !auth)
                .having((e) => e.kind, 'kind', kind)));
        expect(rejected, auth ? 1 : 0);
        await session.requests.clearAuthRateLimit();
        expect(transport.isRateLimited, !auth);
        expect(client.calls, hasLength(1));
      }, createHttpClient: (_) => client);
    });
  }

  test('desktop UID config 403 rejects auth without a pause', () async {
    final client =
        _TestHttpClient((_, __, ___) async => _TestResponse(403, ''));
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.desktop, store: _TestCookieStore(WeiboSite.desktop));
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);
      var rejected = false;
      session.onAuthenticationRejected = () => rejected = true;
      await expectLater(
          transport.getJson(
              Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'})),
          throwsA(isA<FeedException>()
              .having((e) => e.needsSession, 'needsSession', true)
              .having((e) => e.rateLimited, 'limited', false)
              .having((e) => e.effectiveKind, 'kind',
                  FeedErrorKind.sessionExpired)));
      expect(rejected, isTrue);
      expect(transport.isRateLimited, isFalse);
    }, createHttpClient: (_) => client);
  });

  test(
      'mobile limit blocks desktop writes and WebIM admission in the same account',
      () async {
    final client =
        _TestHttpClient((_, __, ___) async => _TestResponse(429, '{}'));
    await io.HttpOverrides.runZoned(() async {
      final scope = RequestScope(() => 'scope')..verified('1');
      final m = WebSession(
          requestScope: scope, store: _TestCookieStore(WeiboSite.mobile));
      final d = WebSession(
          requestScope: scope,
          site: WeiboSite.desktop,
          store: _TestCookieStore(WeiboSite.desktop));
      final mobile = WeiboTransport(m), desktop = WeiboTransport(d);
      addTearDown(() {
        mobile.close();
        desktop.close();
        m.dispose();
        d.dispose();
      });
      final stopped = throwsA(
          isA<FeedException>().having((e) => e.rateLimited, 'limited', true));
      await expectLater(
          mobile.getJson(Uri.https('m.weibo.cn', '/api/config')), stopped);
      await expectLater(
          desktop.postForm(Uri.https('weibo.com', '/ajax/message/remind'),
              {'type': 'cmt', 'value': '0'}),
          stopped);
      await expectLater(
          d.requests.acquire(checkCurrent: () {}, source: 'webim'), stopped);
      expect(client.calls.length, 1);
    }, createHttpClient: (_) => client);
  });

  test('queued obsolete read cancels unless a current reader has joined',
      () async {
    final client =
        _TestHttpClient((_, __, ___) async => _TestResponse(200, '{"ok":1}'));
    await io.HttpOverrides.runZoned(() async {
      final m = WebSession(store: _TestCookieStore(WeiboSite.mobile));
      final mobile = WeiboTransport(m);
      addTearDown(() {
        mobile.close();
        m.dispose();
      });
      await m.restore();
      final gate = m.requests;
      await gate.acquire(checkCurrent: () {});
      await gate.acquire(checkCurrent: () {});
      var current = true;
      final uri =
          Uri.https('m.weibo.cn', '/api/search/suggest', {'keyword': 'one'});
      final stale =
          ReadDemand.whileCurrent(() => current, () => mobile.getJson(uri));
      final expected = expectLater(stale, throwsA(isA<FeedException>()));
      final newer = uri.replace(queryParameters: {'keyword': 'two'});
      final first =
          ReadDemand.whileCurrent(() => current, () => mobile.getJson(newer));
      final joined = mobile.getJson(newer);
      current = false;
      gate.release();
      gate.release();
      await expected;
      await Future.wait([first, joined]);
      expect(client.calls.map((c) => c.$2), [newer]);
    }, createHttpClient: (_) => client);
  });

  test('official settings reads remain limited to desktop credentials', () {
    for (final path in [
      '/ajax/setting/getPrivacy',
      '/ajax/setting/getWatermark',
      '/ajax/setting/getFilteredWords',
      '/ajax/setting/getFilteredStatus',
      '/ajax/setting/getBasicInfo',
      '/ajax/setting/checkNickNameVaild',
    ]) {
      expect(
          isWeiboApiUri(Uri.https('weibo.com', path), site: WeiboSite.desktop),
          isTrue);
      expect(isWeiboApiUri(Uri.https('weibo.com', path)), isFalse);
      expect(
          isWeiboApiUri(Uri.https('m.weibo.cn', path), site: WeiboSite.desktop),
          isFalse);
    }
  });
  test('uncertain write responses tell user to verify before resending', () {
    for (final response in [(500, '{}'), (200, '<html>'), (200, '[]')]) {
      expect(
          () => decodeWeiboWriteJson(response.$1, response.$2),
          throwsA(isA<FeedException>()
              .having((e) => e.message, 'message', contains('避免重复发送'))));
    }
    expect(decodeWeiboWriteJson(200, '{"ok":0,"msg":"denied"}')['ok'], 0);
  });
  test('desktop postJson allows comment destroy fallback', () async {
    final client = _TestHttpClient((method, uri, _) async {
      return _TestResponse(200, '{"ok":1}');
    });
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          store: _TestCookieStore(WeiboSite.desktop), site: WeiboSite.desktop);
      addTearDown(session.dispose);
      await session.restore();
      final transport = WeiboTransport(session);
      final res = await transport.postJson(
        Uri.https('weibo.com', '/ajax/comments/destroy'),
        {'cid': '501'},
      );
      expect(res['ok'], 1);
      expect(client.calls.single.$1, 'POST');
      expect(client.calls.single.$2.path, '/ajax/comments/destroy');
    }, createHttpClient: (_) => client);
  });
  test('hot search boards are scoped to the desktop transport', () {
    for (final board in HotSearchBoard.values) {
      expect(
          isWeiboApiUri(Uri.https('weibo.com', board.path),
              site: WeiboSite.desktop),
          isTrue);
      expect(isWeiboApiUri(Uri.https('m.weibo.cn', board.path)), isFalse);
    }
  });

  test('desktop inbox paths cannot receive mobile cookies', () {
    for (final path in [
      '/ajax/statuses/config',
      '/ajax/message/cmt',
      '/ajax/message/attitudes',
      '/ajax/profile/info',
      '/ajax/statuses/searchProfile',
      '/ajax/statuses/mentions',
      '/ajax/statuses/editHistory',
    ]) {
      final uri = Uri.https('weibo.com', path);
      expect(isWeiboApiUri(uri), false);
      expect(isWeiboApiUri(uri, site: WeiboSite.desktop), true);
      expect(isWeiboApiUri(Uri.https('m.weibo.cn', path)), false);
    }
    expect(
        isWeiboApiUri(Uri.https('weibo.com', '/ajax/comments/create'),
            site: WeiboSite.desktop),
        false);
  });
  test('allows mobile friends feed without widening credential destinations',
      () {
    expect(
        isWeiboApiUri(Uri.parse('https://m.weibo.cn/feed/friends?max_id=90')),
        isTrue);
    expect(isWeiboApiUri(Uri.parse('https://m.weibo.cn/api/config')), isTrue);
    for (final url in [
      'https://weibo.com/feed/friends',
      'http://m.weibo.cn/feed/friends',
      'https://m.weibo.cn/feed/other',
      'https://m.weibo.cn:8443/api/config',
      'https://user@m.weibo.cn/api/config'
    ]) {
      expect(isWeiboApiUri(Uri.parse(url)), isFalse, reason: url);
    }
  });
  test('redirects and non-JSON login pages require session recovery', () {
    expect(
        () => decodeWeiboJson(302, ''),
        throwsA(isA<FeedException>()
            .having((error) => error.needsSession, 'needsSession', true)));
    expect(
        () => decodeWeiboJson(200, '<html>login</html>'),
        throwsA(isA<FeedException>()
            .having((error) => error.needsSession, 'needsSession', true)));
    expect(() => decodeWeiboJson(403, '{}'), throwsA(isA<FeedException>()));
  });

  test('decodes objects but rejects unexpected JSON shapes', () {
    expect(decodeWeiboJson(200, '{"ok":1,"data":{"cards":[]}}')['ok'], 1);
    expect(() => decodeWeiboJson(200, '[]'), throwsA(isA<FeedException>()));
  });
  test('profile section endpoints retain desktop credential isolation', () {
    for (final path in [
      '/ajax/profile/getVideoTab',
      '/ajax/profile/getLikeList',
      '/ajax/profile/getCollectionList',
      '/ajax/profile/getImageWall',
      '/ajax/profile/getAlbumDetail',
      '/ajax/profile/featuredetail',
      '/ajax/profile/getAudioList',
      '/ajax/statuses/mymblog'
    ]) {
      expect(
          isWeiboApiUri(Uri.https('weibo.com', path), site: WeiboSite.desktop),
          isTrue);
      expect(isWeiboApiUri(Uri.https('weibo.com', path)), isFalse);
      expect(isWeiboApiUri(Uri.https('m.weibo.cn', path)), isFalse);
      expect(
          isWeiboApiUri(Uri.parse('https://weibo.com:8443$path'),
              site: WeiboSite.desktop),
          isFalse);
    }
  });

  test(
      'coordinator coalesces concurrent GETs, caches identity within generation, and honors bypassCache',
      () async {
    var uidCalls = 0, directoryCalls = 0;
    var mobileConfigCalls = 0;
    final gate = Completer<void>();
    final client = _TestHttpClient((method, uri, req) async {
      if (uri.host == 'weibo.com' && uri.path == '/ajax/statuses/config') {
        uidCalls++;
        await gate.future;
        return _TestResponse(200, '{"ok":1,"data":"12345"}');
      }
      if (uri.path == '/api/config/list') {
        directoryCalls++;
        return _TestResponse(200, '{"ok":1,"data":{"channel":[]}}');
      }
      if (uri.host == 'm.weibo.cn' && uri.path == '/api/config') {
        mobileConfigCalls++;
        return _TestResponse(
            200, '{"ok":1,"data":{"login":true,"uid":"12345","st":"abc"}}');
      }
      throw StateError('Unexpected $method $uri');
    });

    await io.HttpOverrides.runZoned(() async {
      final desktopSession = WebSession(
          site: WeiboSite.desktop, store: _TestCookieStore(WeiboSite.desktop));
      final desktopA = WeiboTransport(desktopSession);
      final desktopB = WeiboTransport(desktopSession);
      final mobileSession = WebSession(
          site: WeiboSite.mobile, store: _TestCookieStore(WeiboSite.mobile));
      final mobile = WeiboTransport(mobileSession);
      addTearDown(desktopSession.dispose);
      addTearDown(desktopA.close);
      addTearDown(desktopB.close);
      addTearDown(mobileSession.dispose);
      addTearDown(mobile.close);

      final f1 = desktopA.getJson(
          Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
      final f2 = desktopB.getJson(Uri.https('weibo.com',
          '/ajax/statuses/config', {'type': 'uid', 'loginUid': '12345'}));
      await Future<void>.delayed(Duration.zero);
      gate.complete();
      final r1 = await f1;
      final r2 = await f2;
      expect(uidCalls, 1);
      expect(r1['data'], '12345');
      expect(r2['data'], '12345');
      r1['mutated'] = true;

      // Subsequent identity check within 30s uses cloned cache entry.
      final r3 = await desktopA.getJson(
          Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
      expect(uidCalls, 1);
      expect(r3.containsKey('mutated'), isFalse);

      // Mobile /api/config sets MWeibo-Pwa header, caches, and respects bypassCache.
      final m1 = await mobile.getJson(Uri.https('m.weibo.cn', '/api/config'));
      final m2 = await mobile.getJson(Uri.https('m.weibo.cn', '/api/config'));
      expect(m1['data']['uid'], '12345');
      expect(m2['data']['uid'], '12345');
      expect(mobileConfigCalls, 1);
      expect(
          client.calls
              .firstWhere((c) => c.$2.path == '/api/config')
              .$3
              .rawHeaders
              .values['MWeibo-Pwa'],
          '1');

      await mobile.getJson(Uri.https('m.weibo.cn', '/api/config'),
          bypassCache: true);
      expect(mobileConfigCalls, 2);

      final directory = Uri.https('m.weibo.cn', '/api/config/list');
      await mobile.getJson(directory, background: true);
      await mobile.getJson(directory);
      await mobile.getJson(directory);
      expect(directoryCalls, 1);
      mobile.invalidateDirectory();
      await mobile.getJson(directory);
      expect(directoryCalls, 2);

      // Session generation change invalidates identity cache.
      await mobileSession.beginWebFlow();
      mobileSession.endWebFlow();
      await mobile.getJson(Uri.https('m.weibo.cn', '/api/config'));
      expect(mobileConfigCalls, 3);
    }, createHttpClient: (_) => client);
  });

  test(
      'coordinator invalidates identity cache on ok:-100 and limits concurrency to 2',
      () async {
    var configCalls = 0;
    var active = 0;
    var maxActive = 0;
    final gates = <Completer<void>>[];
    final client = _TestHttpClient((method, uri, req) async {
      if (uri.path == '/api/config') {
        configCalls++;
        return _TestResponse(
            200,
            configCalls == 1
                ? '{"ok":1,"data":{"login":true,"uid":"123"}}'
                : '{"ok":-100,"url":"https://passport.weibo.cn/signin"}');
      }
      if (uri.path == '/statuses/show') {
        active++;
        if (active > maxActive) maxActive = active;
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        active--;
        return _TestResponse(
            200, '{"ok":1,"data":{"id":"${uri.queryParameters['id']}"}}');
      }
      throw StateError('Unexpected $uri');
    });

    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.mobile, store: _TestCookieStore(WeiboSite.mobile));
      final t1 = WeiboTransport(session);
      final t2 = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(t1.close);
      addTearDown(t2.close);

      // 5 distinct concurrent requests share the same WebSession gate (max 2).
      final pending = <Future<Map<String, dynamic>>>[
        for (var i = 1; i <= 3; i++)
          t1.getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': '$i'})),
        for (var i = 4; i <= 5; i++)
          t2.getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': '$i'})),
      ];
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        if (gates.length == 2) break;
      }
      expect(gates, hasLength(2));
      expect(maxActive, 2);

      for (var i = 0; i < 2; i++) {
        gates[i].complete();
      }
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        if (gates.length >= 4) break;
      }
      expect(gates.length, greaterThanOrEqualTo(4));
      for (var i = 2; i < gates.length; i++) {
        gates[i].complete();
      }
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        if (gates.length == 5) break;
      }
      if (gates.length == 5) {
        gates[4].complete();
      }
      await Future.wait(pending);
      expect(maxActive, 2);

      // Cache ok:1, then bypassCache sees ok:-100 which invalidates the cache.
      await t1.getJson(Uri.https('m.weibo.cn', '/api/config'));
      expect(configCalls, 1);
      await t1.getJson(Uri.https('m.weibo.cn', '/api/config'),
          bypassCache: true);
      expect(configCalls, 2);
      await t1.getJson(Uri.https('m.weibo.cn', '/api/config'));
      expect(configCalls, 3);
    }, createHttpClient: (_) => client);
  });

  test('/ajax/message/remind uses form encoding on both postForm and postJson',
      () async {
    final client = _TestHttpClient((_, __, ___) async =>
        _TestResponse(200, '{"ok":1,"data":{"result":true}}'));
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.desktop, store: _TestCookieStore(WeiboSite.desktop));
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);

      final uri = Uri.https('weibo.com', '/ajax/message/remind');
      await transport.postForm(uri, {'type': 'cmt', 'value': '0'});
      await transport.postJson(uri, {'type': 'attitude', 'value': 0});
    }, createHttpClient: (_) => client);

    expect(client.calls, hasLength(2));
    expect(
      client.calls[0].$3.rawHeaders.values[io.HttpHeaders.contentTypeHeader],
      'application/x-www-form-urlencoded; charset=UTF-8',
    );
    expect(Uri.splitQueryString(client.calls[0].$3.body.toString()),
        {'type': 'cmt', 'value': '0'});
    expect(
      client.calls[1].$3.rawHeaders.values[io.HttpHeaders.contentTypeHeader],
      'application/x-www-form-urlencoded; charset=UTF-8',
    );
    expect(Uri.splitQueryString(client.calls[1].$3.body.toString()),
        {'type': 'attitude', 'value': '0'});
  });

  test(
      'rate-limit responses mark rateLimited, avoid 418 needsSession, and guard getSearchHtml',
      () async {
    for (final status in [418, 429, 432]) {
      expect(
        () => decodeWeiboJson(status, ''),
        throwsA(isA<FeedException>()
            .having((e) => e.rateLimited, 'rateLimited', isTrue)
            .having((e) => e.needsSession, 'needsSession', isFalse)),
      );
    }
    expect(
      () => decodeWeiboJson(403, ''),
      throwsA(isA<FeedException>()
          .having((e) => e.rateLimited, 'rateLimited', isTrue)
          .having((e) => e.needsSession, 'needsSession', isTrue)),
    );

    final client = _TestHttpClient((method, uri, req) async {
      if (uri.host == 's.weibo.com') {
        return _TestResponse(429, 'rate limited');
      }
      return _TestResponse(200, '{"ok":1,"data":{}}');
    });
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.desktop, store: _TestCookieStore(WeiboSite.desktop));
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);

      await expectLater(
        transport.getSearchHtml(Uri.https('s.weibo.com', '/weibo', {'q': 'x'})),
        throwsA(isA<FeedException>()
            .having((e) => e.rateLimited, 'rateLimited', isTrue)),
      );
      expect(transport.isRateLimited, isTrue);
      expect(
        client.calls.single.$3.rawHeaders
            .values[io.HttpHeaders.acceptLanguageHeader],
        WeiboSite.acceptLanguage,
      );
    }, createHttpClient: (_) => client);
  });

  test(
      'single 418 rate-limit does not double-count and background fails fast while foreground takes priority',
      () async {
    final started = <String>[];
    final firstGate = Completer<void>();
    final secondGate = Completer<void>();
    var statusCalls = 0;
    var rateLimitHits = 0;
    final client = _TestHttpClient((method, uri, req) async {
      if (uri.path == '/statuses/show') {
        statusCalls++;
        final id = uri.queryParameters['id'] ?? '';
        started.add('status:$id');
        if (id == '1') await firstGate.future;
        if (id == '2') await secondGate.future;
        return _TestResponse(200, '{"ok":1,"data":{"id":"$id"}}');
      }
      if (uri.path == '/api/remind/unread') {
        started.add('bg:${uri.queryParameters['n']}');
        return _TestResponse(200, '{"ok":1,"data":{"uid":"1","cmt":0}}');
      }
      if (uri.path == '/feed/friends') {
        rateLimitHits++;
        return _TestResponse(418, '');
      }
      throw StateError('Unexpected $uri');
    });

    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.mobile, store: _TestCookieStore(WeiboSite.mobile));
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);

      // Fill both concurrent slots, then enqueue a background request and a foreground request.
      final f1 = transport
          .getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': '1'}));
      final f2 = transport
          .getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': '2'}));
      for (var i = 0; i < 6 && statusCalls < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(statusCalls, 2);

      final bgQueued = transport.getJson(
        Uri.https('m.weibo.cn', '/api/remind/unread', {'n': '1'}),
        background: true,
      );
      final fgQueued = transport
          .getJson(Uri.https('m.weibo.cn', '/statuses/show', {'id': '3'}));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      firstGate.complete();
      await f1;
      await fgQueued;
      secondGate.complete();
      await f2;
      await bgQueued;

      expect(
        started.indexOf('status:3'),
        lessThan(started.indexOf('bg:1')),
      );

      // Trigger one HTTP 418 rate limit and measure cooldown without blocking.
      await expectLater(
        transport.getJson(Uri.https('m.weibo.cn', '/feed/friends')),
        throwsA(isA<FeedException>()
            .having((e) => e.rateLimited, 'rateLimited', isTrue)),
      );
      expect(rateLimitHits, 1);
      expect(transport.isRateLimited, isTrue);

      // Background request fails fast while rate-limited without hitting HTTP.
      final callsBeforeBg = client.calls.length;
      await expectLater(
        transport.getJson(
          Uri.https('m.weibo.cn', '/api/remind/unread', {'n': '2'}),
          background: true,
        ),
        throwsA(isA<FeedException>()
            .having((e) => e.rateLimited, 'rateLimited', isTrue)),
      );
      expect(client.calls.length, callsBeforeBg);
    }, createHttpClient: (_) => client);
  });

  test(
      'decodeWeiboJson classifies status codes and logs sanitized non-core HTTP paths',
      () async {
    expect(
      () => decodeWeiboJson(418, '', endpoint: '/api/config', source: 'mobile'),
      throwsA(isA<FeedException>()
          .having((e) => e.effectiveKind, 'kind', FeedErrorKind.rateLimited)
          .having((e) => e.httpStatus, 'httpStatus', 418)
          .having((e) => e.displayMessage, 'displayMessage',
              Copy.weiboRateLimitedTryAgainLater)
          .having((e) => e.endpoint, 'endpoint', '/api/config')),
    );
    expect(
      () => decodeWeiboJson(502, '',
          endpoint: '/ajax/statuses/show', source: 'desktop'),
      throwsA(isA<FeedException>()
          .having((e) => e.effectiveKind, 'kind', FeedErrorKind.serverError)
          .having((e) => e.httpStatus, 'httpStatus', 502)
          .having((e) => e.displayMessage, 'displayMessage',
              Copy.weiboServerErrorTryAgainLater)),
    );
    expect(
      () => decodeWeiboJson(200, '<html>challenge</html>',
          endpoint: '/ajax/profile/info', source: 'desktop'),
      throwsA(isA<FeedException>()
          .having((e) => e.effectiveKind, 'kind', FeedErrorKind.wafChallenge)
          .having((e) => e.needsSession, 'needsSession', isTrue)
          .having((e) => e.rateLimited, 'rateLimited', isTrue)),
    );

    final log = DiagnosticLog();
    final client = _TestHttpClient((method, uri, request) async {
      return _TestResponse(432, '{}');
    });
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.desktop, store: _TestCookieStore(WeiboSite.desktop));
      final transport = WeiboTransport(session, diagnostics: log);
      addTearDown(session.dispose);
      addTearDown(transport.close);

      await expectLater(
        transport.getJson(
            Uri.https('weibo.com', '/ajax/profile/info', {'uid': '999888777'})),
        throwsA(isA<FeedException>()
            .having((e) => e.effectiveKind, 'kind', FeedErrorKind.rateLimited)
            .having((e) => e.httpStatus, 'httpStatus', 432)
            .having((e) => e.endpoint, 'endpoint', '/ajax/profile/info')
            .having((e) => e.source, 'source', 'desktop')),
      );
      final events = log.snapshot();
      final failEvent = events.last;
      expect(failEvent['event'], 'http');
      expect(failEvent['path'], '/ajax/profile/info');
      expect(failEvent['http'], 432);
      expect(failEvent['reason'], 'rateLimited');
      expect(jsonEncode(events), isNot(contains('999888777')));
    }, createHttpClient: (_) => client);
  });

  test(
      'getJson retries once on transient HttpException/SocketException, classifies network failure, and _post never retries',
      () async {
    var getCalls = 0;
    final retrySuccessClient = _TestHttpClient((method, uri, req) async {
      getCalls++;
      if (getCalls == 1) {
        throw const io.HttpException(
            'Connection closed before full header was received');
      }
      return _TestResponse(200, '{"ok":1,"data":{"items":[]}}');
    });

    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.mobile, store: _TestCookieStore(WeiboSite.mobile));
      final transport = WeiboTransport(session, diagnostics: DiagnosticLog());
      addTearDown(session.dispose);
      addTearDown(transport.close);

      final result =
          await transport.getJson(Uri.https('m.weibo.cn', '/feed/friends'));
      expect(result['ok'], 1);
      expect(getCalls, 2);
    }, createHttpClient: (_) => retrySuccessClient);

    var failCalls = 0;
    final failLog = DiagnosticLog();
    final persistentFailClient = _TestHttpClient((method, uri, req) async {
      failCalls++;
      throw const io.HttpException('Connection reset by peer');
    });

    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.mobile, store: _TestCookieStore(WeiboSite.mobile));
      final transport = WeiboTransport(session, diagnostics: failLog);
      addTearDown(session.dispose);
      addTearDown(transport.close);

      await expectLater(
        transport.getJson(Uri.https('m.weibo.cn', '/feed/friends')),
        throwsA(isA<FeedException>()
            .having((e) => e.effectiveKind, 'kind', FeedErrorKind.network)
            .having((e) => e.displayMessage, 'displayMessage',
                Copy.unableToConnectToWeiboCheckYour)),
      );
      expect(failCalls, 2);
      final events = failLog.snapshot();
      expect(events.last['reason'], 'network');
      expect(events.last['errorType'], 'HttpException');
    }, createHttpClient: (_) => persistentFailClient);

    var postCalls = 0;
    final postClient = _TestHttpClient((method, uri, req) async {
      postCalls++;
      throw const io.HttpException('Write interrupted');
    });

    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.mobile, store: _TestCookieStore(WeiboSite.mobile));
      final transport = WeiboTransport(session, diagnostics: DiagnosticLog());
      addTearDown(session.dispose);
      addTearDown(transport.close);

      await expectLater(
        transport.postForm(Uri.https('m.weibo.cn', '/api/likes/update'),
            {'id': '123', 'st': 'token'}),
        throwsA(isA<FeedException>()
            .having((e) => e.effectiveKind, 'kind', FeedErrorKind.network)),
      );
      expect(postCalls, 1);
    }, createHttpClient: (_) => postClient);
  });

  test('JSON-level rate-limit errno puts transport into cooldown', () async {
    final client = _TestHttpClient((method, uri, req) async {
      return _TestResponse(200, '{"ok":0,"errno":100005}');
    });

    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.mobile, store: _TestCookieStore(WeiboSite.mobile));
      final transport = WeiboTransport(session, diagnostics: DiagnosticLog());
      addTearDown(session.dispose);
      addTearDown(transport.close);

      final result =
          await transport.getJson(Uri.https('m.weibo.cn', '/feed/friends'));
      expect(result['errno'], 100005);
      expect(transport.isRateLimited, isTrue);
    }, createHttpClient: (_) => client);
  });

  test('desktop follow-group GET/POST endpoints are allowed and encoded',
      () async {
    expect(
      isWeiboApiUri(
        Uri.https('weibo.com', '/ajax/profile/getGroupList', {'uid': '12'}),
        site: WeiboSite.desktop,
      ),
      isTrue,
    );
    final requests = <(String, String, String?, String)>[];
    final client = _TestHttpClient((method, uri, req) async {
      final contentType =
          req.rawHeaders.values[io.HttpHeaders.contentTypeHeader]?.toString();
      requests.add((method, uri.path, contentType, req.body.toString()));
      return _TestResponse(200, '{"ok":1,"data":{"result":true}}');
    });

    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.desktop, store: _TestCookieStore(WeiboSite.desktop));
      final transport = WeiboTransport(session, diagnostics: DiagnosticLog());
      addTearDown(session.dispose);
      addTearDown(transport.close);

      for (final path in [
        '/ajax/profile/createGroup',
        '/ajax/profile/updateGroup',
        '/ajax/profile/destroyGroup',
        '/ajax/profile/updateGroupOrder',
        '/ajax/profile/setGroup',
      ]) {
        await transport.postJson(
          Uri.https('weibo.com', path),
          {'list_id': '301', 'name': '分组'},
        );
      }
      expect(requests.map((r) => r.$2).toList(), [
        '/ajax/profile/createGroup',
        '/ajax/profile/updateGroup',
        '/ajax/profile/destroyGroup',
        '/ajax/profile/updateGroupOrder',
        '/ajax/profile/setGroup',
      ]);
      for (final r in requests) {
        expect(r.$1, 'POST');
        expect(r.$3, contains('application/json'));
        expect(r.$4, contains('"list_id":"301"'));
      }
    }, createHttpClient: (_) => client);
  });

  test('/ajax/feed/throwbatch treats 200/204 empty, 1, ok, true as success without cooldown',
      () async {
    const okResponses = <(int, String)>[
      (200, ''),
      (204, ''),
      (200, '1'),
      (200, ' ok '),
      (200, 'true'),
      (200, '[]'),
    ];
    var index = 0;
    final client = _TestHttpClient((method, uri, req) async {
      final (code, body) = okResponses[index++];
      return _TestResponse(code, body);
    });

    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(
          site: WeiboSite.desktop, store: _TestCookieStore(WeiboSite.desktop));
      final transport = WeiboTransport(session, diagnostics: DiagnosticLog());
      addTearDown(session.dispose);
      addTearDown(transport.close);

      for (var i = 0; i < okResponses.length; i++) {
        final result = await transport.postJson(
          Uri.https('weibo.com', '/ajax/feed/throwbatch'),
          {'actionlog': 'act_code:4778|mid:99101'},
        );
        expect(result['ok'], 1);
        expect(transport.isRateLimited, isFalse);
      }
    }, createHttpClient: (_) => client);
  });
}
