import 'dart:async';
import 'dart:io';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' show Cookie;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/chat_attachment_loader.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'web_session_test.dart' show MemoryCookieStore;

class _Headers implements HttpHeaders {
  final values = <String, Object>{};
  @override
  ContentType? get contentType => ContentType('image', 'jpeg');
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = value;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.statusCode, this.body);
  final Stream<List<int>> body;
  @override
  final int statusCode;
  @override
  int get contentLength => -1;
  @override
  final _Headers headers = _Headers();
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      body.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Request implements HttpClientRequest {
  _Request(this.response);
  final _Response response;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Client implements HttpClient {
  final requests = <(Uri, _Request)>[];
  int status = 200;
  Stream<List<int>> Function() body = () => Stream.value([255, 216, 255, 10]);
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> getUrl(Uri uri) async {
    final request = _Request(_Response(status, body()));
    requests.add((uri, request));
    return request;
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late Directory directory;
  late ReadingStore store;
  late WebSession session;
  late ChatAttachmentLoader loader;
  late _Client client;
  final identities = <Uri>[];
  var identity = '1';
  var cookieReads = 0;
  var cookies = <Cookie>[];
  Future<Map<String, dynamic>> Function(Uri)? identityRead;
  const url =
      'https://attachment.api.weibo.com/2/mss/msget_thumbnail?fid=fixture&source=fixture';
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('chat-attachment-');
    session = WebSession(site: WeiboSite.desktop, store: MemoryCookieStore());
    await session.restore();
    identities.clear();
    identity = '1';
    cookieReads = 0;
    identityRead = null;
    cookies = [Cookie(name: 'SUB', value: 'private-test-cookie')];
    client = _Client();
    loader = ChatAttachmentLoader(
        session: session,
        owner: () => store.owner.value,
        getJson: (uri) async {
          identities.add(uri);
          return identityRead == null
              ? {'ok': 1, 'data': identity}
              : identityRead!(uri);
        },
        cookiesFor: (_) async {
          cookieReads++;
          return cookies;
        });
    store = ReadingStore(
        directory: () async => directory, attachmentFetch: loader.fetch)
      ..owner.value = '1';
    await store.initializeStorage();
  });
  tearDown(() async {
    session.dispose();
    store.dispose();
    await directory.delete(recursive: true);
  });
  test(
      'private thumbnail and original use scoped cookies and shared offline files',
      () async {
    await HttpOverrides.runZoned(() async {
      for (final resource in [
        url,
        url.replaceFirst('msget_thumbnail', 'msget')
      ]) {
        final file = await store.media.obtain('1', resource);
        expect(await file!.readAsBytes(), [255, 216, 255, 10]);
        expect((await store.media.obtain('1', resource))!.path, file.path);
      }
    }, createHttpClient: (_) => client);
    expect(client.requests, hasLength(2));
    expect(identities.map((uri) => uri.toString()),
        ['https://weibo.com/ajax/statuses/config?type=uid']);
    for (final (uri, request) in client.requests) {
      expect(uri.host, 'attachment.api.weibo.com');
      expect(uri.queryParameters, {'fid': 'fixture', 'source': 'fixture'});
      expect(request.headers.values[HttpHeaders.cookieHeader],
          'SUB=private-test-cookie');
      expect(request.followRedirects, isFalse);
    }
  });
  test('a different desktop account never downloads or caches a private image',
      () async {
    identity = '2';
    await HttpOverrides.runZoned(() async {
      await expectLater(store.media.obtain('1', url), throwsA(anything));
    }, createHttpClient: (_) => client);
    expect(cookieReads, 0);
    expect(client.requests, isEmpty);
    expect(await store.media.cached('1', url), isNull);
  });
  test('account changes while verifying reject old private image work',
      () async {
    final gate = Completer<Map<String, dynamic>>(), started = Completer<void>();
    identityRead = (_) {
      started.complete();
      return gate.future;
    };
    await HttpOverrides.runZoned(() async {
      final job = store.media.obtain('1', url);
      final checked = expectLater(job, throwsA(anything));
      await started.future;
      store.owner.value = '2';
      gate.complete({'ok': 1, 'data': '1'});
      await checked;
    }, createHttpClient: (_) => client);
    expect(cookieReads, 0);
    expect(client.requests, isEmpty);
  });
  test('private response cannot commit after the owner changes during download',
      () async {
    client.body = () async* {
      yield [255, 216];
      store.owner.value = '2';
      yield [255];
    };
    await HttpOverrides.runZoned(() async {
      await expectLater(store.media.obtain('1', url), throwsA(anything));
    }, createHttpClient: (_) => client);
    expect(await store.media.cached('1', url), isNull);
    expect(await store.media.cached('2', url), isNull);
  });
  test('WebIM verification retries after failure then shares success',
      () async {
    var calls = 0;
    final verified = ChatAttachmentLoader(
        session: session,
        owner: () => '1',
        getJson: (_) async => {'ok': 1, 'data': '1'},
        cookiesFor: (_) async => cookies,
        verifyWebIm: (_) async {
          if (++calls == 1) throw const HttpException('expired');
        });
    final uri = Uri.https('api.weibo.com', '/amrdata/fixture');
    await HttpOverrides.runZoned(() async {
      await expectLater(
          verified.fetch(uri, '1'), throwsA(isA<HttpException>()));
      await Future.wait(List.generate(3, (_) async {
        final response = await verified.fetch(uri, '1');
        await response.bytes.drain<void>();
        response.close?.call();
      }));
    }, createHttpClient: (_) => client);
    expect(calls, 2);
  });
  test('attachment rejection does not invalidate the existing login', () async {
    var rejected = 0;
    session.onAuthenticationRejected = () => rejected++;
    client.status = 403;
    await HttpOverrides.runZoned(() async {
      await expectLater(store.media.obtain('1', url), throwsA(anything));
    }, createHttpClient: (_) => client);
    expect(rejected, 0);
    expect(session.hasCookies, isTrue);
    expect(await store.media.cached('1', url), isNull);
  });
  test(
      'empty attachment cookie store stops without an unauthenticated download',
      () async {
    cookies = [];
    await HttpOverrides.runZoned(() async {
      await expectLater(store.media.obtain('1', url), throwsA(anything));
    }, createHttpClient: (_) => client);
    expect(client.requests, isEmpty);
  });
  test(
      'credentials cannot be requested for other hosts, paths or insecure URLs',
      () async {
    for (final bad in [
      'https://attachment.api.weibo.com.evil.test/2/mss/msget',
      'http://attachment.api.weibo.com/2/mss/msget',
      'https://attachment.api.weibo.com:444/2/mss/msget',
      'https://user@attachment.api.weibo.com/2/mss/msget',
      'https://attachment.api.weibo.com/other',
    ]) {
      await expectLater(loader.fetch(Uri.parse(bad), '1'), throwsA(anything));
    }
    expect(cookieReads, 0);
    expect(identities, isEmpty);
    expect(client.requests, isEmpty);
  });
}
