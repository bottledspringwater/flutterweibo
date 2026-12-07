import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/profile/profile_sections.dart';

Map<String, dynamic> post(String id, [String text = '内容']) => {
      'idstr': id,
      'text_raw': text,
      'user': {'idstr': '12', 'screen_name': '作者'},
    };

void main() {
  test('article uses feature 10 and ends on an empty server page', () async {
    final requests = <Uri>[];
    var rows = [post('1')];
    final api = ProfileSectionsApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {'list': rows}
      };
    });
    const section =
        ProfileSection(id: 'article', label: '文章', desktopName: 'article');
    final first = await api.fetch('12', section);
    expect(requests.single.path, '/ajax/statuses/mymblog');
    expect(requests.single.queryParameters,
        {'uid': '12', 'page': '1', 'feature': '10'});
    expect(first.posts.single.id, '1');
    expect(first.next!.parameters, {'page': '2'});
    rows = [];
    expect((await api.fetch('12', section, cursor: first.next)).next, isNull);
  });

  test('audio preserves opaque cursors and recognizes minus one as final',
      () async {
    final requests = <Uri>[];
    Object next = 'opaque:next';
    final api = ProfileSectionsApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {
          'list': [post('2')],
          'next_cursor': next
        }
      };
    });
    const section =
        ProfileSection(id: 'audio', label: '音频', desktopName: 'audio');
    final first = await api.fetch('12', section);
    expect(requests.single.path, '/ajax/profile/getAudioList');
    expect(
        requests.single.queryParameters, {'profile_uid': '12', 'cursor': '0'});
    expect(first.next!.parameters, {'cursor': 'opaque:next'});
    next = -1;
    expect((await api.fetch('12', section, cursor: first.next)).next, isNull);
    expect(requests.last.queryParameters['cursor'], 'opaque:next');
  });

  test('album returns native images and discovered album destinations',
      () async {
    final requests = <Uri>[];
    var since = 'image-next';
    final api = ProfileSectionsApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {
          'album_list': [
            {
              'pic_title': '旅行',
              'containerid': 'album-server-id',
              'pic': 'https://wx1.sinaimg.cn/large/cover.jpg'
            }
          ],
          'list': [
            {
              'pid': '001AbcDEFw01234567890123456789012',
              'object_id': 'photo1',
              'timeline_year': '2026',
              'timeline_month': '11'
            }
          ],
          'since_id': since,
        }
      };
    });
    const section =
        ProfileSection(id: 'album', label: '相册', desktopName: 'album');
    final first = await api.fetch('12', section);
    expect(requests.single.queryParameters,
        {'uid': '12', 'sinceid': '0', 'has_album': 'true'});
    expect(first.images.single.fullUrl, contains('/mw2000/001AbcDEFw'));
    expect(first.links.single.title, '旅行');
    expect(Uri.parse(first.links.single.url).queryParameters['containerid'],
        'album-server-id');
    expect(first.next!.parameters, {'sinceid': 'image-next'});
    since = '0';
    expect((await api.fetch('12', section, cursor: first.next)).next, isNull);
    expect(requests.last.queryParameters['has_album'], 'false');
  });

  test('super topic exposes soul and hot posts and server more destination',
      () async {
    final api = ProfileSectionsApi(getJson: (uri) async {
      expect(uri.path, '/ajax/profile/getSuperTopicInfo');
      expect(uri.queryParameters, {'owner_uid': '12'});
      return {
        'ok': 1,
        'data': {
          'soul': {
            'statuses': [post('1')]
          },
          'hot': {
            'statuses': [post('1'), post('2')],
            'url': 'https://weibo.com/p/100808server'
          },
        }
      };
    });
    final page = await api.fetch(
        '12',
        const ProfileSection(
            id: 'superTopic', label: '超话', desktopName: 'superTopic'));
    expect(page.posts.map((p) => p.id), ['1', '2']);
    expect(page.links.single.url, 'https://weibo.com/p/100808server');
    expect(page.next, isNull);
  });

  test('current and legacy video contracts return playable post objects',
      () async {
    final requests = <Uri>[];
    final api = ProfileSectionsApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {
          'list': uri.path.endsWith('getprofilevideolist')
              ? [
                  {'video_detail_vo': post('3')}
                ]
              : [post('3')],
          'next_cursor': -1
        }
      };
    });
    for (final name in ['newVideo', 'video', 'miniVideo']) {
      final page = await api.fetch(
          '12', ProfileSection(id: name, label: '视频', desktopName: name));
      expect(page.posts.single.id, '3');
      expect(page.next, isNull);
    }
    expect(requests.map((r) => r.path), [
      '/ajax/profile/getWaterFallContent',
      '/ajax/profile/getprofilevideolist',
      '/ajax/profile/gettinyvideo'
    ]);
    expect(requests.last.queryParameters['count'], '20');
  });

  test('featured combines curated blocks with paginated hot posts once',
      () async {
    final requests = <Uri>[];
    final api = ProfileSectionsApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': uri.path.endsWith('featuredetail')
            ? {
                'mblog': {
                  'title': '精选微博',
                  'list': [post('1')]
                },
                'video': {
                  'title': '精选视频',
                  'list': [post('2')]
                },
                'topic': {
                  'title': '精选话题',
                  'list': [post('3')]
                },
              }
            : {
                'list': [post('4')]
              }
      };
    });
    const section =
        ProfileSection(id: 'home', label: '精选', desktopName: 'home');
    final first = await api.fetch('12', section);
    expect(first.posts.map((p) => p.id), ['1', '2', '3', '4']);
    expect(first.next!.parameters, {'page': '2'});
    await api.fetch('12', section, cursor: first.next);
    expect(requests.where((r) => r.path.endsWith('featuredetail')).length, 1);
    expect(requests.last.queryParameters,
        {'uid': '12', 'page': '2', 'feature': '2'});
  });

  test('mobile containers retain generic cards as navigable content', () async {
    final api = ProfileSectionsApi(getJson: (uri) async {
      expect(uri.host, 'm.weibo.cn');
      expect(uri.queryParameters['containerid'], 'server-custom');
      return {
        'ok': 1,
        'data': {
          'cards': [
            {
              'card_type': 11,
              'card_group': [
                {'card_type': 9, 'mblog': post('1')},
                {
                  'card_type': 8,
                  'title': '作品',
                  'scheme': 'https://weibo.com/ttarticle/p/show?id=2309401',
                  'pic': 'https://wx1.sinaimg.cn/large/a.jpg'
                },
              ]
            },
          ],
          'cardlistInfo': {'since_id': 'next-mobile', 'page': 2},
        }
      };
    });
    final page = await api.fetch(
        '12',
        const ProfileSection(
            id: 'unknown', label: '作品', container: 'server-custom'));
    expect(page.posts.single.id, '1');
    expect(page.links.single.title, '作品');
    expect(page.next!.parameters, {'since_id': 'next-mobile'});
  });

  test('mobile cards without posts still follow pageInfo pagination', () async {
    final api = ProfileSectionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'cards': [
                  {
                    'card_type': 8,
                    'title': '作品',
                    'scheme': 'https://weibo.com/1'
                  }
                ],
                'pageInfo': {'page': 3},
              }
            });
    final page = await api.fetch(
        '12',
        const ProfileSection(
            id: 'other', label: '作品', container: 'server-other'));
    expect(page.posts, isEmpty);
    expect(page.next!.parameters, {'page': '3'});
  });

  test(
      'mobile album photo cards use full image and retain cardlist continuation',
      () async {
    final api = ProfileSectionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'cards': [
                  {
                    'card_type': 47,
                    'pics': [
                      {
                        'pic_id': 'photo-id',
                        'pic_middle': 'https://wx1.sinaimg.cn/bmiddle/a.jpg',
                        'mblog': {
                          'pic_infos': {
                            'photo-id': {
                              'large': {
                                'url': 'https://wx1.sinaimg.cn/large/a.jpg'
                              }
                            }
                          }
                        },
                      }
                    ]
                  }
                ],
                'cardlistInfo': {
                  'page': null,
                  'total': 0,
                  'scheme':
                      'sinaweibo://cardlist?containerid=server-albummore&page=1&count=10'
                },
              }
            });
    final page = await api.fetch(
        '12',
        const ProfileSection(
            id: 'album-filter', label: '图片', container: 'server-album'));
    expect(page.images.single.fullUrl, 'https://wx1.sinaimg.cn/large/a.jpg');
    expect(page.posts, isEmpty);
    expect(page.links.single.url,
        'https://m.weibo.cn/p/index?containerid=server-albummore&page=1&count=10');
  });

  test('repeated server cursor stops automatic requests for the same page',
      () async {
    final api = ProfileSectionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'list': [post('2')],
                'next_cursor': 'same',
              }
            });
    final page = await api.fetch('12',
        const ProfileSection(id: 'audio', label: '音频', desktopName: 'audio'),
        cursor: const FeedCursor({'cursor': 'same'}));
    expect(page.next, isNull);
  });

  test('invalid, failed and unsupported sections never invent a timeline',
      () async {
    var calls = 0;
    final api = ProfileSectionsApi(getJson: (_) async {
      calls++;
      return {'ok': 0};
    });
    await expectLater(
        api.fetch(
            'bad',
            const ProfileSection(
                id: 'article', label: '文章', desktopName: 'article')),
        throwsA(isA<FeedException>()));
    await expectLater(
        api.fetch(
            '12',
            const ProfileSection(
                id: 'unknown', label: '未知', desktopName: 'unknown')),
        throwsA(isA<FeedException>()));
    expect(calls, 0);
    await expectLater(
        api.fetch(
            '12',
            const ProfileSection(
                id: 'audio', label: '音频', desktopName: 'audio')),
        throwsA(isA<FeedException>()));
    expect(calls, 1);
  });
  test('desktop album detail keeps its source and since_id cursor', () async {
    final api = ProfileSectionsApi(getJson: (uri) async {
      expect(uri.host, 'weibo.com');
      expect(uri.path, '/ajax/profile/getAlbumDetail');
      expect(uri.queryParameters,
          {'containerid': 'album-server-id', 'since_id': '0'});
      return {
        'ok': 1,
        'data': {
          'list': [
            {'pid': '001AbcDEFw01234567890123456789012'}
          ],
          'since_id': 'next'
        }
      };
    });
    final page = await api.fetch(
        '12',
        const ProfileSection(
            id: 'detail',
            label: 'Album',
            container: 'album-server-id',
            desktopName: 'albumDetail'));
    expect(page.images, isNotEmpty);
    expect(page.next?.parameters, {'since_id': 'next'});
  });
  test('malformed response cannot masquerade as an empty section', () async {
    final api =
        ProfileSectionsApi(getJson: (_) async => {'ok': 1, 'data': false});
    await expectLater(
        api.fetch(
            '12',
            const ProfileSection(
                id: 'audio', label: 'Audio', desktopName: 'audio')),
        throwsA(isA<FeedException>()));
  });
  test('article keeps since_id across empty pages with advancing cursors',
      () async {
    final api = ProfileSectionsApi(getJson: (uri) async {
      if (uri.queryParameters['page'] == '2') {
        expect(uri.queryParameters['since_id'], 'first');
        return {
          'ok': 1,
          'data': {'list': [], 'since_id': 'second'}
        };
      }
      return {
        'ok': 1,
        'data': {
          'list': [post('1')],
          'since_id': 'first'
        }
      };
    });
    const section =
        ProfileSection(id: 'article', label: '文章', desktopName: 'article');
    final first = await api.fetch('12', section);
    expect(first.next?.parameters, {'page': '2', 'since_id': 'first'});
    final second = await api.fetch('12', section, cursor: first.next);
    expect(second.next?.parameters, {'page': '3', 'since_id': 'second'});
  });
  test(
      'album normalizes the official background suffix before native navigation',
      () async {
    final api = ProfileSectionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'list': [],
                'since_id': 0,
                'album_list': [
                  {
                    'containerid': 'album-id&background=ffffff',
                    'pic_title': '旅行'
                  }
                ]
              }
            });
    final page = await api.fetch('12',
        const ProfileSection(id: 'album', label: '相册', desktopName: 'album'));
    final uri = Uri.parse(page.links.single.url);
    expect(uri.path, '/ajax/profile/getAlbumDetail');
    expect(uri.queryParameters['containerid'], 'album-id');
  });
  test('synthetic sections fall back to verified parent website tabs', () {
    expect(
        profileSectionWebUri(
                '12',
                const ProfileSection(
                    id: 'c',
                    label: '',
                    container: '1',
                    desktopName: 'videoCollection'))
            .queryParameters['tabtype'],
        'newVideo');
    expect(
        profileSectionWebUri(
                '12',
                const ProfileSection(
                    id: 'a',
                    label: '',
                    container: '1',
                    desktopName: 'albumDetail'))
            .queryParameters['tabtype'],
        'album');
  });
  test('video likes and collection children use their desktop contracts',
      () async {
    final api = ProfileSectionsApi(getJson: (uri) async {
      expect(uri.host, 'weibo.com');
      if (uri.path == '/ajax/profile/getCollectionList') {
        expect(uri.queryParameters,
            {'cid': '42', 'cursor': '', 'tab_code': '0', 'has_header': 'true'});
      } else {
        expect(uri.path, '/ajax/profile/getLikeList');
        expect(uri.queryParameters, {'uid': '12', 'cursor': '0'});
      }
      return {
        'ok': 1,
        'data': {
          'list': [post('1')],
          'next_cursor': 'after'
        }
      };
    });
    final liked = await api.fetch(
        '12',
        const ProfileSection(
            id: 'likes', label: '', desktopName: 'videoLikes'));
    expect(liked.next?.parameters, {'cursor': 'after'});
    final collection = await api.fetch(
        '12',
        const ProfileSection(
            id: 'collection',
            label: '合集',
            desktopName: 'videoCollection',
            container: '42'));
    expect(collection.posts.single.id, '1');
    expect(collection.next, isNull);
  });
}
