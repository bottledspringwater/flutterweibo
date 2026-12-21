import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  test('desktop throttling keeps healthy common follow cards', () async {
    final api = ProfileApi(getJson: (uri) async {
      if (uri.host == 'weibo.com')
        throw const FeedException('limited', rateLimited: true);
      return {
        'ok': 1,
        'data': {
          'cards': [
            {
              'card_type': 11,
              'title': '共同关注(1)',
              'card_group': [
                {
                  'card_type': 10,
                  'user': {'idstr': '201', 'screen_name': 'Alice'}
                }
              ]
            }
          ]
        }
      };
    });
    expect(
        (await api.fetchCommonFollowsOverview('12'))
            .mutualFollowing
            .users
            .single
            .name,
        'Alice');
  });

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

  test('profile parses follow_me, desktop detail followers, and common follows overview',
      () async {
    final api = ProfileApi(getJson: (uri) async {
      if (uri.path == '/api/container/getIndex' &&
          uri.queryParameters['containerid'] == null) {
        return {
          'ok': 1,
          'data': {
            'userInfo': {
              'id': '12',
              'screen_name': '对方',
              'following': 1,
              'follow_me': 1,
            },
          },
        };
      }
      if (uri.path == '/ajax/profile/info') {
        return {
          'ok': 1,
          'data': {
            'user': {'idstr': '12', 'following': false, 'follow_me': true},
            'tabList': <Object>[],
          },
        };
      }
      if (uri.path == '/ajax/profile/detail') {
        return {
          'ok': 1,
          'data': {
            'friend_info': '我关注的人也关注了TA',
            'followers': {
              'total_number': 5,
              'users': [
                {'idstr': '101', 'screen_name': '小明'},
                {'idstr': '102', 'screen_name': '小红'},
              ],
            },
          },
        };
      }
      if (uri.queryParameters['containerid'] == '231051_-_followers_-_12') {
        return {
          'ok': 1,
          'data': {
            'cards': [
              {
                'card_type': 11,
                'title': '我和他的共同关注(3)',
                'scheme':
                    '/p/index?containerid=231051_-_samefollow_-_12',
                'card_group': [
                  {
                    'card_type': 10,
                    'user': {
                      'idstr': '201',
                      'screen_name': '共同大V',
                      'verified': true,
                      'verified_reason': '数码博主',
                    },
                  },
                ],
              },
            ],
          },
        };
      }
      if (uri.queryParameters['containerid'] == '231051_-_samefollow_-_12') {
        return {
          'ok': 1,
          'data': {
            'cardlistInfo': {'page': 2},
            'cards': [
              {
                'card_type': 10,
                'user': {'idstr': '201', 'screen_name': '共同大V'},
              },
              {
                'card_type': 10,
                'user': {'idstr': '202', 'screen_name': '共同好友B'},
              },
            ],
          },
        };
      }
      return {'ok': 1, 'data': {'cards': <Object>[]}};
    });

    final profile = await api.fetch('12');
    expect(profile.isMutualFollow, isTrue);
    expect(profile.followsMeOnly, isFalse);

    final desktop = await api.fetchDesktop('12');
    expect(desktop.isFollowing, isFalse);
    expect(desktop.followMe, isTrue);

    final detail = await api.fetchDesktopDetail('12');
    expect(detail.friendInfo, '我关注的人也关注了TA');
    expect(detail.followedByFollowing.total, 5);
    expect(detail.followedByFollowing.users.map((u) => u.name), ['小明', '小红']);

    final overview =
        await api.fetchCommonFollowsOverview('12', initialDetail: detail);
    expect(overview.mutualFollowing.total, 3);
    expect(overview.mutualFollowing.moreContainerId, '231051_-_samefollow_-_12');
    expect(overview.mutualFollowing.hasMore, isTrue);
    expect(overview.mutualFollowing.users.map((u) => u.name),
        ['共同大V', '共同好友B']);
    expect(overview.followedByFollowing.total, 5);
    expect(overview.followedByFollowing.users.map((u) => u.name),
        ['小明', '小红']);
  });

  test('ProfileRelationCache isolates by owner and expires entries after TTL',
      () {
    ProfileRelationCache.clear();
    addTearDown(ProfileRelationCache.clear);

    var now = DateTime(2026, 12, 9, 14, 0, 0);
    withClock(Clock(() => now), () {
      const detail = ProfileDetailRelation(
        friendInfo: '共关注测试',
        followedByFollowing: ProfileRelationGroup(
          users: [ProfileRelationUser(uid: '101', name: '小明')],
          total: 1,
        ),
      );
      const common = ProfileCommonFollowsOverview(
        mutualFollowing: ProfileRelationGroup(
          users: [ProfileRelationUser(uid: '201', name: '共同关注A')],
          total: 1,
        ),
        followedByFollowing: ProfileRelationGroup(
          users: [ProfileRelationUser(uid: '101', name: '小明')],
          total: 1,
        ),
      );

      ProfileRelationCache.writeDetail('1', '12', detail);
      ProfileRelationCache.writeCommon('1', '12', common);

      expect(ProfileRelationCache.readDetail('1', '12')?.friendInfo, '共关注测试');
      expect(
        ProfileRelationCache.readCommon('1', '12')?.mutualFollowing.users.single.name,
        '共同关注A',
      );
      // Isolated across accounts and empty owners.
      expect(ProfileRelationCache.readDetail('2', '12'), isNull);
      expect(ProfileRelationCache.readCommon('', '12'), isNull);

      now = now.add(const Duration(minutes: 4));
      expect(ProfileRelationCache.readDetail('1', '12'), isNull);
      expect(ProfileRelationCache.readCommon('1', '12'), isNull);
    });
  });
}
