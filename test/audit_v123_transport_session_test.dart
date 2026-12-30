import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show Cookie, InAppWebViewController;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

import 'cookie_persistence_test.dart' show RestorableStore;

final _read = Uri.https('weibo.com', '/ajax/statuses/show');
final _write = Uri.https('weibo.com', '/ajax/message/remind');
final _identity =
    Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'});
final _search = Uri.https('s.weibo.com', '/weibo', {'q': 'test'});
final _article =
    Uri.https('weibo.com', '/ttarticle/p/show', {'id': '1000000001'});

class _Headers extends Fake implements io.HttpHeaders {
  final values = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name.toLowerCase()] = value.toString();
  }

  @override
  String? value(String name) => values[name.toLowerCase()];

  @override
  io.ContentType? get contentType => io.ContentType.html;
}

class _Response extends Stream<List<int>> implements io.HttpClientResponse {
  _Response([String body = '{"ok":1}', this.statusCode = 200, String? location])
      : stream = Stream.value(utf8.encode(body)) {
    if (location != null) headers.set('location', location);
  }
  _Response.stream(this.stream) : statusCode = 200;

  final Stream<List<int>> stream;
  @override
  final int statusCode;
  @override
  final headers = _Headers();
  @override
  List<io.Cookie> get cookies => const [];

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      stream.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Respond = FutureOr<_Response> Function(Uri, _Headers);

class _Request extends Fake implements io.HttpClientRequest {
  _Request(this.uri, this.respond);
  @override
  final Uri uri;
  final _Respond respond;
  final _headers = _Headers();
  @override
  io.HttpHeaders get headers => _headers;
  @override
  bool followRedirects = true;
  @override
  void write(Object? object) {}
  @override
  Future<io.HttpClientResponse> close() async => respond(uri, _headers);
}

class _Client extends Fake implements io.HttpClient {
  _Client(this.respond);
  final _Respond respond;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = Duration.zero;
  @override
  Future<io.HttpClientRequest> getUrl(Uri uri) async => _Request(uri, respond);
  @override
  Future<io.HttpClientRequest> postUrl(Uri uri) async => _Request(uri, respond);
  @override
  void close({bool force = false}) {}
}

Future<void> _withTransport(_Respond respond,
    Future<void> Function(WeiboTransport, WebSession) exercise,
    {RestorableStore? store, void Function()? onCreate}) async {
  final session =
      WebSession(site: WeiboSite.desktop, store: store ?? RestorableStore());
  try {
    await io.HttpOverrides.runZoned(() async {
      final transport = WeiboTransport(session);
      try {
        await exercise(transport, session);
      } finally {
        transport.close();
      }
    }, createHttpClient: (_) {
      onCreate?.call();
      return _Client(respond);
    });
  } finally {
    session.dispose();
  }
}

class _BrokenStore extends RestorableStore {
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async =>
      throw StateError('unavailable');
}

void main() {
  // These transport tests exercise production pacing under a controlled clock.
  WidgetsFlutterBinding.ensureInitialized();

  for (final (route, status, delay) in [
    ('read', 503, true),
    ('read', 302, true),
    ('search', 429, false),
    ('search', 503, true),
    ('write', 429, false),
    ('write', 503, true),
    ('write', 200, false),
    ('article', 429, false),
    ('article', 503, true),
  ]) {
    test('$route $status preserves a server pause across login', () async {
      var calls = 0, auth = 0;
      await _withTransport((_, __) {
        calls++;
        final response = _Response('{"ok":0,"msg":"请求频繁"}', status);
        if (delay) response.headers.set('retry-after', '600');
        return response;
      }, (transport, session) async {
        await session.restore();
        session.onAuthenticationRejected = () => auth++;
        final limited = throwsA(
            isA<FeedException>().having((e) => e.rateLimited, 'limit', true));
        if (route == 'article') {
          expect(await transport.getArticleHtml(_article), isNull);
        } else if (status == 200) {
          expect((await transport.postForm(_write, {}))['ok'], 0);
        } else {
          await expectLater(
              switch (route) {
                'search' => transport.getSearchHtml(_search),
                'write' => transport.postForm(_write, {}),
                _ => transport.getJson(_read),
              },
              limited);
        }
        await session.requests.clearAuthRateLimit();
        expect(transport.isRateLimited, isTrue);
        await expectLater(transport.getJson(_read), limited);
        expect(auth, 0);
        expect(calls, 1);
      });
    });
  }

  for (final location in [
    null,
    'https://passport.weibo.com/',
    'https://login.sina.com.cn/',
    'https://visitor.passport.weibo.cn/',
    'https://weibo.com/login',
    'https://weibo.com/newlogin'
  ]) {
    test('search auth rejection does not pause requests ($location)', () async {
      await _withTransport(
          (_, __) => _Response('', location == null ? 403 : 302, location),
          (transport, session) async {
        await session.restore();
        var rejected = 0;
        session.onAuthenticationRejected = () => rejected++;
        await expectLater(
            transport.getSearchHtml(_search),
            throwsA(isA<FeedException>()
                .having((e) => e.kind, 'kind', FeedErrorKind.sessionExpired)
                .having((e) => e.rateLimited, 'pause', false)));
        expect(rejected, 1);
        expect(transport.isRateLimited, isFalse);
      });
    });
  }

  test('article retries anonymously after authenticated 403', () async {
    final cookies = <bool>[];
    await _withTransport((uri, headers) {
      cookies.add(headers.value('cookie') != null);
      return cookies.last
          ? _Response('', 403)
          : _Response('{"code":100000,"data":{"content":"public"}}');
    }, (transport, session) async {
      await session.restore();
      var rejected = 0;
      session.onAuthenticationRejected = () => rejected++;
      expect(await transport.getArticleHtml(_article), contains('public'));
      expect(cookies, [true, true, false]);
      expect(rejected, 2);
      expect(transport.isRateLimited, isFalse);
    });
  });

  test(
      'article detail JSON rate limit stops fallbacks and preserves paywall preview',
      () async {
    for (final html in [null, '<div class="paywall">Preview</div>']) {
      final paths = <String>[];
      await _withTransport((uri, headers) {
        paths.add(uri.path);
        if (uri.path == '/ttarticle/x/m/aj/detail') {
          return _Response('{"ok":0,"msg":"请求过于频繁"}');
        }
        return html == null ? _Response('', 404) : _Response(html);
      }, (transport, session) async {
        await session.restore();
        expect(await transport.getArticleHtml(_article), html);
        expect(paths.where((p) => p == '/ttarticle/x/m/aj/detail'),
            hasLength(1));
        expect(paths.where((p) => p == '/article/m/aj/detail'), isEmpty);
        expect(transport.isRateLimited, isTrue);
      });
    }
  });

  test('two concurrent callers reserve distinct start times after a request',
      () {
    fakeAsync((time) {
      final starts = <Duration>[];
      var finished = false;
      unawaited(_withTransport((_, __) {
        starts.add(time.elapsed);
        return _Response();
      }, (transport, _) async {
        await transport.getJson(_read);
        await Future.wait(
            [transport.getJson(_identity), transport.getSearchHtml(_search)]);
      }).then((_) => finished = true));
      time.elapse(const Duration(milliseconds: 150));
      expect(finished, isTrue);
      expect(starts, [
        Duration.zero,
        const Duration(milliseconds: 50),
        const Duration(milliseconds: 100)
      ]);
    });
  });

  test('queued writes are cancelled when another request is limited', () {
    fakeAsync((time) {
      final release = Completer<void>();
      final starts = <Uri, Duration>{};
      var finished = false;
      unawaited(_withTransport((uri, _) async {
        starts[uri] = time.elapsed;
        if (uri == _read || uri == _search) await release.future;
        return uri == _read ? _Response('', 429) : _Response();
      }, (transport, session) async {
        await session.restore();
        final pending = [
          expectLater(transport.getJson(_read), throwsA(isA<FeedException>())),
          transport.getSearchHtml(_search),
          expectLater(
              transport.postForm(_write, {}),
              throwsA(isA<FeedException>()
                  .having((e) => e.rateLimited, "limited", true))),
        ];
        await Future.wait(pending);
      }).then((_) => finished = true));
      time.elapse(const Duration(milliseconds: 100));
      expect(starts.keys, [_read, _search]);
      release.complete();
      time.elapse(const Duration(milliseconds: 1999));
      expect(starts.containsKey(_write), isFalse);
      time.elapse(const Duration(milliseconds: 1));
      expect(starts.containsKey(_write), isFalse);
      expect(finished, isTrue);
    });
  });

  test('SUB expiring after restore expires both the fingerprint and export',
      () async {
    final cookie =
        Cookie(name: 'SUB', value: 'session', domain: '.weibo.com', path: '/');
    final store = RestorableStore()..cookies = [cookie];
    final session = WebSession(site: WeiboSite.desktop, store: store);
    addTearDown(session.dispose);
    await session.restore();
    expect(session.loginFingerprint, isNotNull);
    cookie.expiresDate = 1;
    expect(session.exportCookies(), isEmpty);
    expect(session.loginFingerprint, isNull);
  });

  for (final search in [false, true]) {
    final name = search ? 'search HTML' : 'JSON GET';
    test('$name retries a body failure after receiving response headers',
        () async {
      var requests = 0;
      await _withTransport((_, __) {
        if (++requests == 1) {
          return _Response.stream(
              Stream.error(const io.HttpException('incomplete body')));
        }
        return _Response(search ? 'search results' : '{"ok":1}');
      }, (transport, _) async {
        if (search) {
          expect(await transport.getSearchHtml(_search), 'search results');
        } else {
          expect((await transport.getJson(_read))['ok'], 1);
        }
        expect(requests, 2);
      });
    });

    test(
        'closing $name during a body read prevents client recreation and retry',
        () async {
      final stream = StreamController<List<int>>();
      final listening = Completer<void>();
      stream.onListen = listening.complete;
      var clients = 0;
      var requests = 0;
      await _withTransport((_, __) {
        requests++;
        return _Response.stream(stream.stream);
      }, (transport, _) async {
        final pending = search
            ? transport.getSearchHtml(_search)
            : transport.getJson(_read);
        final failed = expectLater(pending, throwsA(isA<FeedException>()));
        await listening.future;
        transport.close();
        stream.addError(const io.HttpException('closed'));
        await stream.close();
        await failed;
        expect((clients, requests), (1, 1));
      }, onCreate: () => clients++);
    });
  }

  for (final action in ['get', 'post', 'search redirect', 'search 401']) {
    test('$action authentication rejection evicts the cached desktop UID',
        () async {
      var probes = 0;
      var rejected = 0;
      await _withTransport((uri, _) {
        if (uri == _identity) return _Response('{"ok":1,"data":"${++probes}"}');
        return action == 'search 401'
            ? _Response('', 401)
            : _Response('', 302, 'https://passport.weibo.com/login');
      }, (transport, session) async {
        session.onAuthenticationRejected = () => rejected++;
        await transport.getJson(_identity);
        expect((await transport.getJson(_identity))['data'], '1');
        final request = switch (action) {
          'get' => transport.getJson(_read),
          'post' => transport.postForm(_write, {}),
          _ => transport.getSearchHtml(_search),
        };
        await expectLater(
            request,
            throwsA(isA<FeedException>()
                .having((e) => e.needsSession, 'needsSession', true)));
        expect(rejected, 1);
        expect((await transport.getJson(_identity))['data'], '2');
      });
    });
  }

  for (final payload in [
    '<html>challenge</html>',
    '{"ok":0,"error_code":"100006"}'
  ]) {
    test(
        'write response starts cooldown and preserves the write result for $payload',
        () async {
      var requests = 0;
      await _withTransport((_, __) {
        requests++;
        return _Response(payload);
      }, (transport, _) async {
        final write = transport.postForm(_write, {});
        if (payload.startsWith('<')) {
          await expectLater(
              write,
              throwsA(isA<FeedException>().having(
                  (e) => e.effectiveKind, 'kind', FeedErrorKind.wafChallenge)));
        } else {
          expect((await write)['error_code'], '100006');
        }
        expect(transport.isRateLimited, isTrue);
        await expectLater(
            transport.getJson(_read, background: true),
            throwsA(isA<FeedException>()
                .having((e) => e.rateLimited, 'rateLimited', true)));
        expect(requests, 1);
      });
    });
  }

  test(
      'a background waiter observes a cooldown imposed by the request ahead of it',
      () async {
    final release = Completer<void>();
    final bothStarted = Completer<void>();
    var requests = 0;
    await _withTransport((uri, _) async {
      if (++requests == 2) bothStarted.complete();
      await release.future;
      return _Response('', 429);
    }, (transport, session) async {
      await session.restore();
      final limited = throwsA(isA<FeedException>()
          .having((e) => e.rateLimited, 'rateLimited', true));
      final first = expectLater(transport.getJson(_read), limited);
      final second = expectLater(transport.getSearchHtml(_search), limited);
      await bothStarted.future;
      final queued =
          expectLater(transport.getJson(_identity, background: true), limited);
      await Future<void>.delayed(Duration.zero);
      release.complete();
      await Future.wait([first, second, queued]);
      expect(requests, 2);
    });
  });

  test(
      'queued writes and articles use cookies rotated while both slots are busy',
      () async {
    final release = Completer<void>();
    final bothStarted = Completer<void>();
    final headers = <Uri, _Headers>{};
    await _withTransport((uri, requestHeaders) async {
      headers[uri] = requestHeaders;
      if (uri == _article)
        return _Response('<div id="article_content"><p>Body</p></div>');
      if (uri == _write) return _Response();
      if (headers.length == 2) bothStarted.complete();
      await release.future;
      return _Response();
    }, (transport, session) async {
      await session.restore();
      final reads =
          Future.wait([transport.getJson(_read), transport.getJson(_identity)]);
      await bothStarted.future;
      final write = transport.postForm(_write, {});
      final article = transport.getArticleHtml(_article);
      await Future<void>.delayed(Duration.zero);
      await session.acceptResponseCookies(
          [io.Cookie('XSRF-TOKEN', 'rotated')], session.generation);
      release.complete();
      await reads;
      await write;
      expect(await article, contains('Body'));
      expect(headers[_write]!.value('X-XSRF-TOKEN'), 'rotated');
      for (final uri in [_write, _article]) {
        expect(headers[uri]!.value('cookie'), contains('XSRF-TOKEN=rotated'));
      }
    });
  });

  test(
      'failed cookie restore reports the storage error before a write can open',
      () async {
    var requests = 0;
    await _withTransport((_, __) {
      requests++;
      return _Response();
    }, (transport, _) async {
      await expectLater(
          transport.postForm(_write, {}),
          throwsA(isA<FeedException>().having((e) => e.displayMessage,
              'displayMessage', Copy.unableToReadYourSavedLoginTry)));
      expect(await transport.getArticleHtml(_article), isNull);
      expect(requests, 0);
    }, store: _BrokenStore());
  });
}
