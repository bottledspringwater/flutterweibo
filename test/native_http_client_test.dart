import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/session/native_http_client.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

const _channel = NativeWeiboHttpClient.defaultChannel;

void _mock(Future<Object?>? Function(MethodCall call)? handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, handler);
}

Map<String, Object?> _reply(int status,
        {List<List<String>> headers = const [], List<int> body = const []}) =>
    {
      'statusCode': status,
      'reasonPhrase': 'X',
      'protocol': 'h2',
      'headers': headers,
      'body': Uint8List.fromList(body),
    };

Future<String> _text(HttpClientResponse response) =>
    response.transform(utf8.decoder).join();

class _Headers implements HttpHeaders {
  final values = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = '$value';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Overrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(NativeWeiboHttpClient.debugReset);
  tearDown(() {
    _mock(null);
    NativeWeiboHttpClient.debugReset();
  });

  group('NativeWeiboHttpClient over weibo/native_http', () {
    test('GET forwards method, url, headers, cookies and redirect policy',
        () async {
      late Map<Object?, Object?> sent;
      _mock((call) async {
        expect(call.method, 'request');
        sent = call.arguments as Map<Object?, Object?>;
        return _reply(200,
            headers: [
              ['Content-Type', 'application/json'],
            ],
            body: utf8.encode('{"ok":1}'));
      });
      final client = NativeWeiboHttpClient();
      final request =
          await client.getUrl(Uri.parse('https://weibo.com/ajax/x?a=1'));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.cookieHeader, 'SUB=abc; XSRF-TOKEN=t');
      request.headers.set(HttpHeaders.userAgentHeader, 'UA');
      request.headers.set('X-Requested-With', 'XMLHttpRequest');
      request.headers.set(HttpHeaders.hostHeader, 'evil.example');
      final response = await request.close();
      expect(sent['method'], 'GET');
      expect(sent['url'], 'https://weibo.com/ajax/x?a=1');
      expect(sent['followRedirects'], isFalse);
      expect(sent['body'], isNull);
      expect(sent['timeoutMs'], 120000);
      final headers = [
        for (final pair in sent['headers'] as List) (pair as List).join(': ')
      ];
      expect(headers, contains('Cookie: SUB=abc; XSRF-TOKEN=t'));
      expect(headers, contains('user-agent: UA'));
      expect(headers, contains('X-Requested-With: XMLHttpRequest'));
      expect(headers.any((h) => h.toLowerCase().startsWith('host')), isFalse);
      expect(response.statusCode, 200);
      expect(response.headers.contentType?.mimeType, 'application/json');
      expect((response as NativeHttpClientResponse).protocol, 'h2');
      expect(await _text(response), '{"ok":1}');
      expect(await request.done, same(response));
    });

    test('POST buffers add, write and addStream into one body', () async {
      late Map<Object?, Object?> sent;
      _mock((call) async {
        sent = call.arguments as Map<Object?, Object?>;
        return _reply(200);
      });
      final request = await NativeWeiboHttpClient()
          .postUrl(Uri.parse('https://m.weibo.cn/api/comments/create'));
      request.headers.set(HttpHeaders.contentTypeHeader,
          'application/x-www-form-urlencoded; charset=UTF-8');
      request.contentLength = 11;
      request.add(utf8.encode('a=1'));
      request.write('&b=中');
      await request.addStream(Stream.value(utf8.encode('&c')));
      await request.close();
      expect(sent['method'], 'POST');
      expect(utf8.decode(sent['body'] as Uint8List), 'a=1&b=中&c');
      final names = [
        for (final pair in sent['headers'] as List)
          ((pair as List).first as String).toLowerCase()
      ];
      expect(names, contains('content-type'));
      expect(names, isNot(contains('content-length')));
    });

    test('every Set-Cookie is parsed and malformed ones are skipped', () async {
      _mock((call) async => _reply(200, headers: [
            ['Set-Cookie', 'SUB=new; Domain=.weibo.com; Path=/; HttpOnly'],
            ['set-cookie', 'XSRF-TOKEN=x1; Path=/; Secure'],
            ['Set-Cookie', '=broken'],
            [
              'Set-Cookie',
              'SUBP=p; Expires=Wed, 21 Oct 2037 07:28:00 GMT; Domain=.weibo.com'
            ],
          ]));
      final request = await NativeWeiboHttpClient()
          .getUrl(Uri.parse('https://weibo.com/ajax/x'));
      final response = await request.close();
      final cookies = response.cookies;
      expect(cookies.map((c) => c.name), ['SUB', 'XSRF-TOKEN', 'SUBP']);
      expect(cookies.first.domain, '.weibo.com');
      expect(cookies.first.httpOnly, isTrue);
      expect(cookies.last.expires?.year, 2037);
      expect(response.headers[HttpHeaders.setCookieHeader], hasLength(4));
    });

    test('a 302 is returned unfollowed with Location and cookies', () async {
      _mock((call) async {
        expect((call.arguments as Map)['followRedirects'], isFalse);
        return _reply(302, headers: [
          ['Location', 'https://passport.weibo.com/visitor'],
          ['Set-Cookie', 'SUB=; Path=/; Domain=.weibo.com'],
          ['Set-Cookie', 'SRT=gone; Path=/; Domain=.weibo.com'],
        ]);
      });
      final request = await NativeWeiboHttpClient()
          .getUrl(Uri.parse('https://weibo.com/ajax/feed'));
      request.followRedirects = false;
      final response = await request.close();
      expect(response.statusCode, 302);
      expect(response.isRedirect, isTrue);
      expect(response.redirects, isEmpty);
      expect(response.headers.value(HttpHeaders.locationHeader),
          'https://passport.weibo.com/visitor');
      expect(response.cookies.map((c) => c.name), ['SUB', 'SRT']);
      expect(await response.toList(), isEmpty);
    });

    test('native errors map to dart:io exception types', () async {
      Future<Object> failure(String code) async {
        _mock((call) async => throw PlatformException(code: code, message: code));
        final request = await NativeWeiboHttpClient()
            .getUrl(Uri.parse('https://weibo.com/ajax/x'));
        try {
          await request.close();
        } catch (error) {
          return error;
        }
        fail('expected $code to throw');
      }

      expect(await failure('timeout'), isA<TimeoutException>());
      expect(await failure('network'), isA<SocketException>());
      expect(await failure('tls'), isA<HandshakeException>());
      expect(await failure('cancelled'), isA<HttpException>());
      expect(await failure('protocol'), isA<HttpException>());
    });

    test('pre-close abort remains observable without leaking async errors',
        () async {
      final client = NativeWeiboHttpClient();
      addTearDown(client.close);
      final request = await client.getUrl(Uri.https('weibo.com', '/'));
      request.abort();
      await Future<void>.delayed(Duration.zero);
      await expectLater(request.done, throwsA(isA<HttpException>()));
      await expectLater(request.close(), throwsA(isA<HttpException>()));
    });

    test('abort while in flight fails the request and notifies native',
        () async {
      final gate = Completer<Object?>();
      final calls = <MethodCall>[];
      _mock((call) {
        calls.add(call);
        return call.method == 'request' ? gate.future : Future.value();
      });
      final request = await NativeWeiboHttpClient()
          .getUrl(Uri.parse('https://weibo.com/ajax/x'));
      final closing = request.close();
      await Future<void>.delayed(Duration.zero);
      request.abort();
      await expectLater(closing, throwsA(isA<HttpException>()));
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((c) => c.method), ['request', 'abort']);
      expect((calls.last.arguments as Map)['requestId'],
          (calls.first.arguments as Map)['requestId']);
      gate.complete(_reply(200));
    });

    test('a missing bridge falls back to dart:io for this isolate', () async {
      _mock(null);
      var fallbackOpened = 0;
      final client = NativeWeiboHttpClient(fallback: () {
        fallbackOpened++;
        return HttpClient();
      });
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response
          ..headers.add('set-cookie', 'A=1; Path=/')
          ..write('${request.method} ${request.headers.value('x-test')}');
        await request.response.close();
      });
      // The test binding blocks real sockets; allow loopback for this case.
      await HttpOverrides.runWithHttpOverrides(() async {
        final request = await client
            .getUrl(Uri.parse('http://127.0.0.1:${server.port}/path'));
        request.headers.set('X-Test', 'yes');
        final response = await request.close();
        expect(await _text(response), 'GET yes');
        expect(response.cookies.single.name, 'A');
      }, _Overrides());
      expect(fallbackOpened, 1);
      NativeWeiboHttpClient.debugUseNative = null;
      // Later defaults skip the channel entirely.
      expect(NativeWeiboHttpClient.createDefault(),
          isNot(isA<NativeWeiboHttpClient>()));
    });
  });

  group('createDefault', () {
    test('keeps the stock client under HttpOverrides and on desktop hosts', () {
      HttpOverrides.runWithHttpOverrides(() {
        expect(NativeWeiboHttpClient.createDefault(),
            isNot(isA<NativeWeiboHttpClient>()));
      }, _Overrides());
      // flutter test runs on a desktop host.
      expect(NativeWeiboHttpClient.createDefault(),
          isNot(isA<NativeWeiboHttpClient>()));
      NativeWeiboHttpClient.debugUseNative = true;
      expect(NativeWeiboHttpClient.createDefault(),
          isA<NativeWeiboHttpClient>());
    });
  });

  group('browser-coherent UA and fetch headers', () {
    test('desktop UA follows the platform engine', () {
      const webView =
          'Mozilla/5.0 (Linux; Android 14; Pixel 8 Build/AP1A; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/131.0.6778.39 Mobile Safari/537.36';
      expect(
          WeiboSite.desktopUserAgentFor(
              platform: TargetPlatform.android,
              systemWebViewUserAgent: webView),
          'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36');
      expect(
          WeiboSite.desktopUserAgentFor(platform: TargetPlatform.android),
          contains('Chrome/134.0.0.0'));
      for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
        expect(WeiboSite.desktopUserAgentFor(platform: platform),
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15');
      }
    });

    test('Chromium UAs get matching client hints', () {
      final headers = _Headers();
      WeiboSite.applyBrowserFetchHeaders(headers,
          userAgent: WeiboSite.desktopUserAgentFor(
              platform: TargetPlatform.android,
              systemWebViewUserAgent: 'Chrome/131.0.1.2'),
          target: Uri.parse('https://weibo.com/ajax/feed'),
          referer: Uri.parse('https://weibo.com/'),
          isNavigation: false);
      expect(headers.values, {
        'Sec-Fetch-Site': 'same-origin',
        'Sec-Fetch-Mode': 'cors',
        'Sec-Fetch-Dest': 'empty',
        'sec-ch-ua':
            '"Chromium";v="131", "Not:A-Brand";v="24", "Google Chrome";v="131"',
        'sec-ch-ua-mobile': '?0',
        'sec-ch-ua-platform': '"Linux"',
      });

      final mobile = _Headers();
      WeiboSite.applyBrowserFetchHeaders(mobile,
          userAgent:
              'Mozilla/5.0 (Linux; Android 14; wv) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
          target: Uri.parse('https://m.weibo.cn/api/config'),
          referer: Uri.parse('https://weibo.cn/'),
          isNavigation: true);
      expect(mobile.values['Sec-Fetch-Site'], 'same-site');
      expect(mobile.values['Sec-Fetch-Mode'], 'navigate');
      expect(mobile.values['Sec-Fetch-Dest'], 'document');
      expect(mobile.values['Sec-Fetch-User'], '?1');
      expect(mobile.values['sec-ch-ua-mobile'], '?1');
      expect(mobile.values['sec-ch-ua-platform'], '"Android"');

      final mac = _Headers();
      WeiboSite.applyBrowserFetchHeaders(mac,
          userAgent: WeiboSite.desktopUserAgent,
          target: Uri.parse('https://api.weibo.com/webim/x'),
          referer: Uri.parse('https://chat.weibo.com/'),
          isNavigation: false);
      expect(mac.values['Sec-Fetch-Site'], 'same-site');
      expect(mac.values['sec-ch-ua-platform'], '"macOS"');
    });

    test('Safari and iPhone WebKit UAs never send client hints', () {
      for (final ua in [
        WeiboSite.mobileUserAgent,
        WeiboSite.safariDesktopUserAgent,
      ]) {
        final headers = _Headers();
        WeiboSite.applyBrowserFetchHeaders(headers,
            userAgent: ua,
            target: Uri.parse('https://weibo.com/ajax/x'),
            referer: Uri.parse('https://example.com/'),
            isNavigation: false);
        expect(headers.values['Sec-Fetch-Site'], 'cross-site');
        expect(headers.values.keys.where((k) => k.startsWith('sec-ch-ua')),
            isEmpty);
      }
    });

    test('desktop ajax routes get a page-appropriate referer', () {
      Uri ref(String url, [WeiboSite site = WeiboSite.desktop]) =>
          WeiboTransport.defaultRefererFor(Uri.parse(url), site);
      expect(ref('https://weibo.com/ajax/profile/info?uid=1234567890'),
          Uri.parse('https://weibo.com/u/1234567890'));
      expect(ref('https://weibo.com/ajax/profile/info?uid=../x'),
          Uri.parse('https://weibo.com/'));
      expect(ref('https://weibo.com/ajax/message/cmt'),
          Uri.parse('https://weibo.com/at/weibo'));
      expect(ref('https://weibo.com/ajax/feed/hottimeline'),
          Uri.parse('https://weibo.com/'));
      expect(ref('https://m.weibo.cn/api/config', WeiboSite.mobile),
          Uri.parse('https://m.weibo.cn/'));
    });

    test('abort cancels active addStream subscription without buffering further chunks',
        () async {
      final client = NativeWeiboHttpClient();
      addTearDown(() => client.close(force: true));
      var cancelled = false;
      final controller = StreamController<List<int>>(onCancel: () {
        cancelled = true;
      });
      final req = await client.postUrl(Uri.parse('https://m.weibo.cn/upload'));
      final streamFuture = req.addStream(controller.stream);
      controller.add([1, 2, 3]);
      await Future<void>.delayed(Duration.zero);
      req.abort(StateError('stop upload'));
      await streamFuture;
      expect(cancelled, isTrue);
      await expectLater(req.done, throwsA(isA<StateError>()));
      await controller.close();
    });
  });
}
