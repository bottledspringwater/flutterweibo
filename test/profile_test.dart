import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  test('profile cover resolves the uncropped image used by the mobile website',
      () async {
    Future<String?> cover(String url) async {
      final api = ProfileApi(
          getJson: (_) async => {
                'ok': 1,
                'data': {
                  'userInfo': {
                    'id': '12',
                    'screen_name': '作者',
                    'cover_image_phone': url,
                  }
                },
              });
      return (await api.fetch('12')).cover;
    }

    expect(
        await cover('https://wx1.sinaimg.cn/crop.0.0.640.640.640/example.jpg'),
        'https://wx1.sinaimg.cn/mw690/example.jpg');
    expect(await cover('https://wx1.sinaimg.cn/large/example.jpg'),
        'https://wx1.sinaimg.cn/large/example.jpg');
    expect(await cover('https://example.com/crop.0.0.640.640.640/example.jpg'),
        'https://example.com/crop.0.0.640.640.640/example.jpg');
  });

  test(
      'profile cover splits the website multi-image field before URL normalization',
      () async {
    final api = ProfileApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'userInfo': {
                  'idstr': '12',
                  'screen_name': 'author',
                  'cover_image_phone':
                      'https://wx1.sinaimg.cn/crop.0.0.640.640.640/a.jpg;https://wx2.sinaimg.cn/large/b.jpg'
                }
              }
            });
    final profile = await api.fetch('12');
    expect(profile.cover, 'https://wx1.sinaimg.cn/mw690/a.jpg');
    expect(profile.covers, [
      'https://wx1.sinaimg.cn/mw690/a.jpg',
      'https://wx2.sinaimg.cn/large/b.jpg'
    ]);
  });

  test('desktop covers use the same verified field and reject invalid entries',
      () async {
    final api = ProfileApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'user': {
                  'idstr': '12',
                  'cover_image_phone':
                      ' ;https://wx1.sinaimg.cn/crop.0.0.640.640.640/a.jpg;https://wx1.sinaimg.cn/mw690/a.jpg;javascript:bad;https://wx2.sinaimg.cn/large/b.jpg;'
                }
              }
            });
    final profile = await api.fetchDesktop('12');
    expect(profile.covers, [
      'https://wx1.sinaimg.cn/mw690/a.jpg',
      'https://wx2.sinaimg.cn/large/b.jpg'
    ]);
  });

  test('engagement uses verified desktop total and validates identity',
      () async {
    var user = <String, dynamic>{
      'idstr': '12',
      'status_total_counter': {'total_cnt': '42', 'total_cnt_format': 42}
    };
    final api = ProfileApi(getJson: (uri) async {
      expect(uri.host, 'weibo.com');
      expect(uri.path, '/ajax/profile/info');
      expect(uri.queryParameters, {'uid': '12'});
      return {
        'ok': 1,
        'data': {'user': user}
      };
    });
    expect(await api.fetchEngagement('12'), 42);
    user = {
      'id': 12,
      'status_total_counter': {'total_cnt': 0}
    };
    expect(await api.fetchEngagement('12'), 0);
    user = {'id': 12};
    expect(await api.fetchEngagement('12'), isNull);
    user = {
      'id': 12,
      'status_total_counter': {'total_cnt_format': '1.2万'}
    };
    expect(await api.fetchEngagement('12'), isNull);
    user = {
      'id': 99,
      'status_total_counter': {'total_cnt': '42'}
    };
    await expectLater(api.fetchEngagement('12'), throwsA(isA<FeedException>()));
  });

  test('profile uses UID and discovers the server timeline container',
      () async {
    final requests = <Uri>[];
    final api = ProfileApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {
          'userInfo': {
            'id': '12',
            'screen_name': '作者',
            'description': '简介',
            'followers_count': 20,
            'follow_count': 3
          },
          'tabsInfo': {
            'tabs': [
              {'tab_type': 'weibo', 'containerid': 'server-container'}
            ]
          }
        }
      };
    });
    final profile = await api.fetch('12');
    expect(requests.single.queryParameters, {'type': 'uid', 'value': '12'});
    expect(profile.containerId, 'server-container');
    expect(profile.followers, 20);
  });
  test('post parser preserves author UID, including retweets', () {
    final post = WeiboPost.fromJson({
      'id': '1',
      'user': {'id': 12},
      'retweeted_status': {
        'id': '2',
        'user': {'idstr': '34'}
      }
    });
    expect(post.authorUid, '12');
    expect(post.retweet!.authorUid, '34');
  });
  test('profile refuses missing identity instead of inventing a profile',
      () async {
    final api = ProfileApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'userInfo': {}}
            });
    await expectLater(api.fetch('12'), throwsA(isA<FeedException>()));
  });
}
