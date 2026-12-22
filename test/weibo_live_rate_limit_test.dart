import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/weibo_live_api.dart';

class _LocalClient implements HttpClient {
  _LocalClient(this.port);
  final int port;
  final client = HttpClient();
  @override
  Future<HttpClientRequest> getUrl(Uri uri) =>
      client.getUrl(Uri.http('127.0.0.1:$port', uri.path));
  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('desktop live HTTP 429 is rethrown without fallback', () async {
    var desktopCalls = 0;
    var fallbackClientCalls = 0;
    const error = FeedException('HTTP 429',
        rateLimited: true, kind: FeedErrorKind.rateLimited);
    final api = WeiboLiveApi(
      getDesktopJson: (uri) async {
        desktopCalls++;
        expect(uri.path, endsWith('/show_pc_live.json'));
        throw error;
      },
      clientFactory: () {
        fallbackClientCalls++;
        throw StateError('Unexpected public fallback');
      },
    );
    await expectLater(api.fetchRoom('123'), throwsA(same(error)));
    expect(desktopCalls, 1);
    expect(fallbackClientCalls, 0);
  });

  for (final status in [429, 418, 432, 200, 204]) {
    test('public live request status $status respects fallback policy',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var calls = 0;
      server.listen((request) {
        calls++;
        request.response.statusCode = status;
        if (status == 200) request.response.write('{"error_code":10023}');
        request.response.close();
      });
      final room = WeiboLiveApi(clientFactory: () => _LocalClient(server.port))
          .fetchRoom('123');
      if (status == 204) {
        await room;
        expect(calls, 2);
      } else {
        await expectLater(
            room,
            throwsA(isA<FeedException>()
                .having((e) => e.rateLimited, 'rateLimited', true)));
        expect(calls, 1);
      }
    });
  }
}
