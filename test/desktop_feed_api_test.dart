import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/desktop_feed_api.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

void main() {
  for (final latest in [false, true]) {
    test(
        'desktop ${latest ? "latest" : "following"} keeps server cursor and order',
        () async {
      final requests = <Uri>[];
      final api = DesktopFeedApi(getJson: (uri) async {
        requests.add(uri);
        if (uri.path == '/ajax/statuses/config') {
          expect(uri.queryParameters, {'type': 'uid'});
          return {'ok': 1, 'data': '12345'};
        }
        final next = uri.queryParameters['max_id'] == '9007199254740993';
        final data = {
          'statuses': [
            {'idstr': '12', 'text': 'first'},
            {'idstr': '10', 'text': 'second'}
          ],
          'max_id': next ? 0 : 9007199254740992,
          'max_id_str': next ? '9007199254740994' : '9007199254740993',
          'since_id': 'server-next',
          'page': 99
        };
        return latest ? {'ok': 1, ...data} : {'ok': 1, 'data': data};
      });
      final page = await api.fetchFeed(latest: latest);
      expect(page.posts.map((p) => p.id), ['12', '10']);
      expect(
          page.next!.parameters,
          latest
              ? {'max_id': '9007199254740993'}
              : {'max_id': '9007199254740993', 'list_id': '1000112345'});
      final end = await api.fetchFeed(latest: latest, cursor: page.next);
      expect(end.next, isNull);
      expect(requests.first.host, 'weibo.com');
      expect(
          requests.last.path,
          latest
              ? '/ajax/feed/friendstimeline'
              : '/ajax/feed/unreadfriendstimeline');
      expect(requests.last.queryParameters['max_id'], '9007199254740993');
      expect(requests.last.queryParameters.containsKey('since_id'), false);
      if (!latest) expect(requests.last.queryParameters['refresh'], '4');
      expect(requests.last.queryParameters.containsKey('page'), false);
      expect(isWeiboApiUri(requests.last, site: WeiboSite.desktop), true);
      expect(isWeiboApiUri(requests.first), false);
    });
  }
  test('invalid desktop response is not accepted as an empty feed', () async {
    final api = DesktopFeedApi(getJson: (_) async => {'ok': 1, 'data': {}});
    await expectLater(
        api.fetchFeed(latest: true), throwsA(isA<FeedException>()));
  });
  test(
      'expired login requests session, while empty successful feed ends paging',
      () async {
    final api = DesktopFeedApi(getJson: (_) async => {'ok': -100});
    await expectLater(
        api.fetchFeed(latest: false),
        throwsA(
            isA<FeedException>().having((e) => e.needsSession, 'login', true)));
    final empty = DesktopFeedApi(
        getJson: (_) async => {'ok': 1, 'statuses': [], 'max_id': '123'});
    expect((await empty.fetchFeed(latest: true)).next, null);
  });
}
