import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/weibo_api.dart';

void main() {
  test('following uses friends endpoint and only the returned max_id cursor',
      () async {
    final requests = <Uri>[];
    final api = WeiboApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {
          'statuses': [
            {'idstr': '100', 'text': '关注正文'}
          ],
          'max_id': '90',
          'page': 99
        }
      };
    });
    final first = await api.fetchFeed(FeedKind.following);
    expect(first.posts.single.text, '关注正文');
    expect(first.next!.parameters, {'max_id': '90'});
    await api.fetchFeed(FeedKind.following, first.next);
    expect(requests.map((uri) => uri.path), ['/feed/friends', '/feed/friends']);
    expect(requests.last.queryParameters, {'max_id': '90'});
  });
  test('selects server channel IDs and their matching mobile endpoints',
      () async {
    final requests = <Uri>[];
    final api = WeiboApi(getJson: (uri) async {
      requests.add(uri);
      if (uri.path == '/api/config/list') {
        return {
          'ok': 1,
          'data': {
            'channel': [
              {'gid': '102803', 'name': '热门'},
              {'gid': 'ranking-from-server', 'name': '榜单', 'type': 'trend'},
            ]
          },
        };
      }
      return {
        'ok': 1,
        'data': {
          'cards': [
            {
              'card_type': 9,
              'mblog': {'id': 1, 'text': '正文'}
            }
          ],
          'page': 2
        },
      };
    });
    await api.fetchFeed(FeedKind.recommended);
    await api.fetchFeed(FeedKind.hot, const FeedCursor({'page': '4'}));
    expect(requests[1].host, 'm.weibo.cn');
    expect(requests[1].path, '/api/container/getIndex');
    expect(
        requests[1].queryParameters, {'containerid': '102803', 'openApp': '0'});
    expect(requests[2].path, '/api/feed/trendtop');
    expect(requests[2].queryParameters,
        {'containerid': 'ranking-from-server', 'page': '4'});
  });

  test(
      'missing hotspots channel is reported instead of substituting recommendations',
      () async {
    final api = WeiboApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'channel': [
                  {'gid': '102803', 'name': '热门'}
                ]
              },
            });
    await expectLater(
        api.fetchFeed(FeedKind.hot), throwsA(isA<FeedException>()));
  });
}
