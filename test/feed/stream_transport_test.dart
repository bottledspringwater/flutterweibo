import 'dart:async';
import 'dart:io';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/stream_manifest.dart';
import 'package:flutterweibo/feed/stream_transfer.dart';
import 'package:flutterweibo/session/weibo_site.dart';

class _Headers implements HttpHeaders {
  _Headers([this.values = const {}]);
  final Map<String, String> values;
  final sent = <String, Object>{};
  @override
  ContentType? get contentType => values['content-type'] == null
      ? null
      : ContentType.parse(values['content-type']!);
  @override
  String? value(String name) => values[name];
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    sent[name] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.statusCode, Map<String, String> headers,
      [this.bytes = const [1, 2, 3],
      this.compressionState = HttpClientResponseCompressionState.notCompressed,
      this.rawLength])
      : headers = _Headers(headers);
  @override
  final int statusCode;
  @override
  final _Headers headers;
  final List<int> bytes;
  @override
  final HttpClientResponseCompressionState compressionState;
  final int? rawLength;
  @override
  int get contentLength => rawLength ?? bytes.length;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(bytes).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.response);
  final _Response response;
  @override
  bool followRedirects = true;
  @override
  final _Headers headers = _Headers();
  @override
  Future<HttpClientResponse> close() async =>
      pendingClose ?? Future.value(response);
  Future<HttpClientResponse>? pendingClose;
  bool aborted = false;
  @override
  void abort([Object? exception, StackTrace? stackTrace]) => aborted = true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements HttpClient {
  _Client(this.respond);
  final _Response Function(Uri) respond;
  Completer<void>? opening;
  final requested = <Uri>[];
  final requests = <_Request>[];
  bool closed = false;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> getUrl(Uri uri) async {
    requested.add(uri);
    final request = _Request(respond(uri));
    requests.add(request);
    if (opening != null) await opening!.future;
    return request;
  }

  @override
  void close({bool force = false}) {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final lateOpen in [true, false]) {
    test('timeout aborts request (late open=$lateOpen)', () {
      fakeAsync((time) {
        final client = _Client((_) => _Response(200, {}))
          ..opening = Completer<void>();
        final result = StreamTransfer(client: () => client)
            .fetch(Uri.parse('https://video.weibo.com/start'));
        Object? failure;
        result.then<void>((_) => fail('unexpected response'),
            onError: (Object e) {
          failure = e;
        });
        time.flushMicrotasks();
        final request = client.requests.single;
        request.pendingClose = Completer<HttpClientResponse>().future;
        if (!lateOpen) client.opening!.complete();
        time.elapse(const Duration(seconds: 31));
        expect(failure, isA<TimeoutException>());
        if (lateOpen) client.opening!.complete();
        time.flushMicrotasks();
        expect(request.aborted, isTrue);
      });
    });
  }

  test('trusted redirects stay controlled and send no authentication headers',
      () async {
    final client = _Client((uri) => uri.path == '/start'
        ? _Response(302, {'location': 'https://f.video.weibocdn.com/movie.mp4'})
        : _Response(200, {'content-type': 'video/mp4'}));
    final response = await StreamTransfer(client: () => client)
        .fetch(Uri.parse('https://video.weibo.com/start'));
    expect(response.uri.toString(), 'https://f.video.weibocdn.com/movie.mp4');
    expect(await response.bytes.toList(), [
      [1, 2, 3]
    ]);
    for (final request in client.requests) {
      expect(request.followRedirects, false);
      expect(request.headers.sent[HttpHeaders.refererHeader],
          'https://m.weibo.cn/');
      expect(request.headers.sent[HttpHeaders.userAgentHeader],
          WeiboSite.mobileUserAgent);
      expect(request.headers.sent[HttpHeaders.acceptLanguageHeader],
          WeiboSite.acceptLanguage);
      expect(request.headers.sent.containsKey(HttpHeaders.cookieHeader),
          isFalse);
    }
    response.close!();
    expect(client.closed, true);
  });
  for (final target in [
    'https://evil.test/movie.ts',
    'http://f.video.weibocdn.com/movie.ts',
    'https://attachment.api.weibo.com/2/mss/msget?fid=x'
  ]) {
    test('redirect target $target is rejected before a second request',
        () async {
      final client = _Client((_) => _Response(302, {'location': target}));
      await expectLater(
          StreamTransfer(client: () => client)
              .fetch(Uri.parse('https://f.video.weibocdn.com/start')),
          throwsFormatException);
      expect(client.requested, hasLength(1));
      expect(client.closed, true);
    });
  }
  test(
      'decompressed responses do not compare decoded bytes with compressed length',
      () async {
    final client = _Client((_) => _Response(
        200,
        {'content-encoding': 'gzip'},
        List.filled(20, 1),
        HttpClientResponseCompressionState.decompressed,
        5));
    final response = await StreamTransfer(client: () => client)
        .fetch(Uri.parse('https://f.video.weibocdn.com/playlist.m3u8'));
    expect(response.length, -1);
    expect((await response.bytes.single).length, 20);
    response.close!();
  });
  test('byte ranges request identity and reject compressed representations',
      () async {
    final client = _Client((_) => _Response(
        206,
        {'content-range': 'bytes 4-6/20', 'content-encoding': 'gzip'},
        [1, 2, 3],
        HttpClientResponseCompressionState.decompressed));
    await expectLater(
        StreamTransfer(client: () => client).fetch(
            Uri.parse('https://f.video.weibocdn.com/part.mp4'),
            const StreamByteRange(4, 3)),
        throwsA(isA<HttpException>()));
    expect(
        client.requests.single.headers.sent[HttpHeaders.acceptEncodingHeader],
        'identity');
    expect(client.closed, true);
  });
  test('a range requires matching 206 and Content-Range', () async {
    for (final response in [
      _Response(200, {}),
      _Response(206, {'content-range': 'bytes 1-3/20'}),
      _Response(206, {'content-range': 'bytes 4-6/6'})
    ]) {
      final client = _Client((_) => response);
      await expectLater(
          StreamTransfer(client: () => client).fetch(
              Uri.parse('https://f.video.weibocdn.com/part.mp4'),
              const StreamByteRange(4, 3)),
          throwsA(isA<HttpException>()));
      expect(client.closed, true);
    }
    final client =
        _Client((_) => _Response(206, {'content-range': 'bytes 4-6/20'}));
    final response = await StreamTransfer(client: () => client).fetch(
        Uri.parse('https://f.video.weibocdn.com/part.mp4'),
        const StreamByteRange(4, 3));
    expect(client.requests.single.headers.sent[HttpHeaders.rangeHeader],
        'bytes=4-6');
    expect(response.statusCode, 206);
    response.close!();
  });
}
