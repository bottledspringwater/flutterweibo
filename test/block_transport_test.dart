import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

class _Store extends SessionCookieStore {
  @override
  Future<List<Cookie>> read(InAppWebViewController? controller) async => [
        Cookie(name: 'SUB', value: 'synthetic-session', domain: '.weibo.com'),
        Cookie(
            name: 'XSRF-TOKEN', value: 'synthetic-xsrf', domain: '.weibo.com'),
      ];
  @override
  Future<String> userAgent() async => 'test';
  @override
  Future<void> write(io.Cookie cookie) async {}
  @override
  Future<bool> clear() async => true;
}

class _Headers implements io.HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements io.HttpClientRequest {
  final body = StringBuffer();
  bool aborted = false, closed = false;
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    aborted = true;
  }

  @override
  final headers = _Headers();
  @override
  bool followRedirects = false;
  @override
  void write(Object? object) => body.write(object);
  @override
  Future<io.HttpClientResponse> close() async {
    closed = true;
    return _Response();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements io.HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  List<io.Cookie> get cookies => [];
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(utf8.encode('{"ok":1}')).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements io.HttpClient {
  final requests = <(Uri, _Request)>[];
  Completer<void>? connecting, resume;
  @override
  Duration? connectionTimeout;
  @override
  Future<io.HttpClientRequest> postUrl(Uri uri) async {
    final request = _Request();
    requests.add((uri, request));
    connecting?.complete();
    await resume?.future;
    return request;
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('favorite tag routes use authenticated form encoding only', () async {
    final client = _Client();
    final fields = {'id': '3000000000000123', 'tags': '中文,Reading'};
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(site: WeiboSite.desktop, store: _Store());
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);
      for (final operation in ['update', 'update_batch', 'destroy_batch']) {
        final path = '/ajax/favorites/tags/$operation';
        await transport.postForm(Uri.https('weibo.com', path), fields);
        expect(() => transport.postJson(Uri.https('weibo.com', path), fields),
            throwsA(anything));
        for (final uri in [
          Uri.https('weibo.com', path, {'extra': '1'}),
          Uri.https('example.com', path),
          Uri.https('weibo.com', '$path/extra'),
        ]) {
          await expectLater(transport.postForm(uri, fields), throwsA(anything));
        }
      }
    }, createHttpClient: (_) => client);
    expect(client.requests, hasLength(3));
    for (final (_, request) in client.requests) {
      expect(Uri.splitQueryString(request.body.toString()), fields);
      expect(
          (request.headers as _Headers)
              .values[io.HttpHeaders.contentTypeHeader],
          'application/x-www-form-urlencoded; charset=UTF-8');
      expect((request.headers as _Headers).values['X-XSRF-TOKEN'],
          'synthetic-xsrf');
      expect((request.headers as _Headers).values['Referer'],
          WeiboSite.desktop.origin);
      expect(
          (request.headers as _Headers).values['Origin'], 'https://weibo.com');
    }
  });

  for (final path in [
    '/ajax/statuses/setTopStatus',
    '/ajax/statuses/cancelTopStatus'
  ]) {
    test('pin route $path uses guarded authenticated JSON transport', () async {
      final client = _Client();
      var checked = 0;
      await io.HttpOverrides.runZoned(() async {
        final session = WebSession(site: WeiboSite.desktop, store: _Store());
        final transport = WeiboTransport(session);
        addTearDown(session.dispose);
        addTearDown(transport.close);
        await session.restore();
        await transport.postForm(Uri.https('weibo.com', path), {'mid': '123'},
            beforeSend: () => checked++);
        for (final uri in [
          Uri.https('weibo.com', path, {'extra': '1'}),
          Uri.https('example.com', path)
        ]) {
          await expectLater(
              transport.postForm(uri, {'mid': '123'}), throwsA(anything));
        }
      }, createHttpClient: (_) => client);
      expect(checked, 1);
      expect(client.requests, hasLength(1));
      final request = client.requests.single.$2;
      expect(jsonDecode(request.body.toString()), {'mid': '123'});
      expect(
          (request.headers as _Headers)
              .values[io.HttpHeaders.contentTypeHeader],
          'application/json');
      expect((request.headers as _Headers).values[io.HttpHeaders.cookieHeader],
          contains('SUB=synthetic-session'));
    });
  }
  test(
      'cross-session guard aborts a pending desktop request before sending a body',
      () async {
    final client = _Client()
      ..connecting = Completer<void>()
      ..resume = Completer<void>();
    var current = true;
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(site: WeiboSite.desktop, store: _Store());
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);
      await session.restore();
      final pending = transport.postForm(
          Uri.https('weibo.com', '/ajax/statuses/modifyVisible'),
          {'ids': '123', 'visible': '2'}, beforeSend: () {
        if (!current) throw StateError('Account changed');
      });
      final checked = expectLater(pending, throwsA(anything));
      await client.connecting!.future;
      current = false;
      client.resume!.complete();
      await checked;
    }, createHttpClient: (_) => client);
    expect(client.requests.single.$2.aborted, true);
    expect(client.requests.single.$2.closed, false);
    expect(client.requests.single.$2.body.isEmpty, true);
  });
  test(
      'visibility changes use form encoding without granting other write paths',
      () async {
    final client = _Client();
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(site: WeiboSite.desktop, store: _Store());
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);
      await session.restore();
      await transport.postForm(
          Uri.https('weibo.com', '/ajax/statuses/modifyVisible'),
          {'ids': '123', 'visible': '2'});
      await expectLater(
          transport.postForm(
              Uri.https('weibo.com', '/ajax/statuses/other'), {'ids': '123'}),
          throwsA(anything));
    }, createHttpClient: (_) => client);
    expect(client.requests, hasLength(1));
    expect(client.requests.single.$2.body.toString(), 'ids=123&visible=2');
    expect(
        (client.requests.single.$2.headers as _Headers)
            .values[io.HttpHeaders.contentTypeHeader],
        'application/x-www-form-urlencoded; charset=UTF-8');
  });
  test(
      'real transport preserves unblock identifiers and existing block/follow JSON payloads',
      () async {
    final client = _Client();
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(site: WeiboSite.desktop, store: _Store());
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);
      await session.restore();
      await transport.postForm(
          Uri.https('weibo.com', '/ajax/statuses/deleteFilters'),
          {'uid': '12'});
      await transport.postForm(
          Uri.https('weibo.com', '/ajax/setting/deleteFilteredUser'),
          {'screen_name': 'Alice'});
      await transport.postForm(
          Uri.https('weibo.com', '/ajax/statuses/filterUser'),
          {'uid': '12', 'status': '1', 'interact': '1', 'follow': '1'});
      await transport.postForm(
          Uri.https('weibo.com', '/ajax/friendships/specialAdd'),
          {'touid': '12'});
    }, createHttpClient: (_) => client);
    expect(client.requests.length, 4);
    expect(jsonDecode(client.requests[0].$2.body.toString()), {'uid': '12'});
    expect(jsonDecode(client.requests[1].$2.body.toString()),
        {'screen_name': 'Alice'});
    expect(jsonDecode(client.requests[2].$2.body.toString()),
        {'uid': '12', 'status': 1, 'interact': 1, 'follow': 1});
    expect(jsonDecode(client.requests[3].$2.body.toString()), {'touid': '12'});
    expect(
        (client.requests.first.$2.headers as _Headers)
            .values[io.HttpHeaders.contentTypeHeader],
        'application/json');
  });
}
