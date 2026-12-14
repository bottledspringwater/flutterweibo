import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';

const topicId = '1008080123456789abcdef0123456789abcdef';

Map<String, dynamic> detailResponse({Object? since = 'next/opaque'}) => {
      'ok': 1,
      'data': {
        'pageInfo': {
          'containerid': topicId,
          'page_title': '<b>测试超话</b>',
          'portrait': '//wx1.sinaimg.cn/a.jpg',
          'desc': '<p>社区简介</p>',
          'desc_more': ['阅读 10万', '帖子 200'],
          'since_id': since,
          'cardlist_head_cards': [
            {
              'channel_list': [
                {
                  'name': '帖子',
                  'containerid': '${topicId}_-_feed',
                  'default_add': 1
                },
                {'name': '视频', 'containerid': '${topicId}_-_video'},
                {'name': 'bad', 'containerid': 'https://evil.test/'},
              ]
            }
          ],
        },
        'cards': [
          {
            'card_group': [
              {
                'filter_group': [
                  {
                    'name': '最新发帖',
                    'containerid': '${topicId}_-_sort_time',
                    'isDefault': 1
                  },
                ]
              },
              {
                'mblog': {'idstr': '1', 'text': 'hello'}
              },
              {
                'mblog': {'idstr': '1', 'text': 'duplicate'}
              },
            ]
          }
        ],
      }
    };

Map<String, dynamic> desktopResponse(
        {String postId = '70',
        Object? more = const {'since_id': 'opaque+next', 'page': 2}}) =>
    {
      'header': {
        'type': 'sgPage',
        'data': {
          'oid': '1022:$topicId',
          'nick': '桌面超话',
          'portrait': '//wx1.sinaimg.cn/desktop.jpg',
          'desc_more': [
            {'desc_num': '10万', 'desc': '阅读'}
          ]
        }
      },
      'channelInfo': {
        'channels': [
          {'title': '热门', 'flowId': '${topicId}_hot'},
          {'title': '最新', 'flowId': '${topicId}_new'},
        ],
        'channelConfig': {
          'selectInfo': {'flowId': '${topicId}_hot'}
        }
      },
      'items': [
        {
          'category': 'group',
          'items': [
            {
              'category': 'feed',
              'data': {'idstr': postId, 'text_raw': '桌面帖子'}
            },
            {
              'data': {
                'card_type': '41',
                'item_name': '公告',
                'item_content': '欢迎'
              }
            },
          ]
        },
        {
          'category': 'card',
          'data': {
            'card_type': 121,
            'filter_group': [
              {'name': '最新评论', 'containerid': '${topicId}_comments'},
              {'name': '最新发帖', 'containerid': '${topicId}_posts'},
            ]
          }
        },
      ],
      if (more != null) 'moreInfo': {'params': more},
    };

void main() {
  test(
      'root first-page failure falls back to desktop header channels and feeds',
      () async {
    final requests = <Uri>[];
    final api = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      return uri.host == 'm.weibo.cn'
          ? {'ok': 0, 'msg': '432'}
          : desktopResponse();
    });
    final page = await api.fetch(topicId);
    expect(requests.last.host, 'weibo.com');
    expect(requests.last.path, '/ajax_proxy/chaohua/page');
    expect(requests.last.queryParameters, {'lcardid': '', 'flowId': topicId});
    expect(page.topic.id, topicId);
    expect(page.topic.name, '桌面超话');
    expect(page.topic.avatar, 'https://wx1.sinaimg.cn/desktop.jpg');
    expect(page.topic.stats, ['10万 阅读']);
    expect(page.feed.posts.single.id, '70');
    expect(page.notice, '欢迎');
    expect(page.channels.map((c) => c.name), ['热门', '最新']);
    expect(page.channels.first.isDefault, true);
    expect(page.filters.map((c) => c.name), ['最新评论', '最新发帖']);
    expect(page.feed.next!.parameters['since_id'], 'opaque+next');
  });

  test('desktop opaque channel and pagination preserve exact server parameters',
      () async {
    final requests = <Uri>[];
    final api = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      return uri.host == 'm.weibo.cn' ? {'ok': 0} : desktopResponse();
    });
    final first = await api.fetch(topicId);
    final target = first.channels.last.containerId;
    final channel = await api.fetch(target);
    expect(requests.last.queryParameters,
        {'lcardid': '', 'flowId': '${topicId}_new'});
    expect(channel.topic.id, target);
    final continued = await api.fetch(target, cursor: channel.feed.next);
    expect(requests.last.queryParameters, {
      'lcardid': '',
      'flowId': '${topicId}_new',
      'since_id': 'opaque+next',
      'page': '2'
    });
    expect(continued.feed.next, isNull);
    final count = requests.length;
    await expectLater(
        api.fetch(first.channels.first.containerId, cursor: channel.feed.next),
        throwsA(isA<FeedException>()));
    expect(requests.length, count);
  });

  test(
      'mobile continuation preserves the composite cursor and never restarts elsewhere',
      () async {
    final requests = <Uri>[];
    var failing = false;
    final api = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      if (failing) return {'ok': 0};
      final json = detailResponse();
      final info = (json['data'] as Map)['pageInfo'] as Map;
      info['page_type'] = 'feed';
      info['page'] = 3;
      return json;
    });
    final first = await api.fetch(topicId);
    expect(first.feed.next!.parameters,
        {'page_type': 'feed', 'page': '3', 'since_id': 'next/opaque'});
    final repeated = await api.fetch(topicId, cursor: first.feed.next);
    expect(requests.last.queryParameters, {
      'containerid': topicId,
      'page_type': 'feed',
      'page': '3',
      'since_id': 'next/opaque'
    });
    expect(repeated.feed.next, isNull);
    failing = true;
    await expectLater(api.fetch(topicId, cursor: first.feed.next),
        throwsA(isA<FeedException>()));
    expect(requests.every((uri) => uri.host == 'm.weibo.cn'), true);
  });

  test('mobile page type persists when a continuation omits its repeated label',
      () async {
    final api =
        SuperTopicApi(getJson: (_) async => detailResponse(since: 'new'));
    final page = await api.fetch(topicId,
        cursor: const FeedCursor(
            {'page_type': 'feed', 'page': '3', 'since_id': 'old'}));
    expect(
        page.feed.next!.parameters, {'page_type': 'feed', 'since_id': 'new'});
  });

  test(
      'empty unusable mobile root falls back but child failure never changes streams',
      () async {
    final requests = <Uri>[];
    final api = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      return uri.host == 'm.weibo.cn'
          ? {
              'ok': 1,
              'data': {'cards': []}
            }
          : desktopResponse(more: null);
    });
    expect((await api.fetch(topicId)).topic.name, '桌面超话');
    expect(requests, hasLength(2));
    requests.clear();
    final child = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      return {'ok': 0};
    });
    await expectLater(
        child.fetch('${topicId}_-_feed'), throwsA(isA<FeedException>()));
    expect(requests.single.host, 'm.weibo.cn');
  });

  test('desktop mismatched header ownership is rejected', () async {
    final api = SuperTopicApi(getJson: (uri) async {
      if (uri.host == 'm.weibo.cn') return {'ok': 0};
      final json = desktopResponse();
      (json['header'] as Map)['data'] = {
        'oid': '1022:100808other',
        'nick': '无关超话'
      };
      return json;
    });
    await expectLater(api.fetch(topicId), throwsA(isA<FeedException>()));
  });

  test('current desktop search rows carry page_id without a scheme', () async {
    final api = SuperTopicApi(
        getJson: (_) async => {
              'ok': 1,
              'data': [
                {
                  'title': 'LBS48',
                  'page_id': topicId,
                  'st_url': 'https://weibo.com/p/$topicId',
                  'description': 'topic',
                  'image': 'https://images.example.test/topic.jpg'
                }
              ],
              'count': 1
            });
    final result = await api.search('LBS48');
    expect(result.topics.single.id, topicId);
  });

  test('structured statistics retain the displayed quantity and label',
      () async {
    final json = detailResponse();
    final info = (json['data'] as Map)['pageInfo'] as Map;
    info['desc_more'] = [
      {'desc_num': '1.2万', 'desc': '<b>阅读</b>'},
      {'desc_num': 200, 'desc': '帖子'},
      '成员 30',
      {'left_icon': 'https://example.test/icon.png'},
    ];
    final page = await SuperTopicApi(getJson: (_) async => json).fetch(topicId);
    expect(page.topic.stats, ['1.2万 阅读', '200 帖子', '成员 30']);
  });

  test('labeled information cards expose notices and rules in known groups',
      () async {
    final json = detailResponse();
    final data = json['data'] as Map;
    data['cards'] = [
      {
        'card_group': [
          {'card_type': 41, 'item_name': '社区公告', 'item_content': '<p>欢迎加入</p>'},
          {
            'mblog': {'idstr': '10', 'text': '规则不能从微博正文猜测'}
          },
        ]
      }
    ];
    data['groups'] = [
      {
        'category': 'group',
        'items': [
          {
            'data': {
              'card_type': '41',
              'title': '超话发帖规则',
              'item_content': '请保持友善<br>禁止刷屏'
            }
          },
          {
            'data': {
              'card_type': '41',
              'item_name': '描述',
              'item_content': '普通简介'
            }
          },
        ]
      }
    ];
    final page = await SuperTopicApi(getJson: (_) async => json).fetch(topicId);
    expect(page.notice, '欢迎加入');
    expect(page.rules, '请保持友善\n禁止刷屏');
    expect(page.feed.posts.single.id, '10');
  });

  test(
      'missing labeled information is unknown despite unsupported named fields',
      () async {
    final json = detailResponse();
    final info = (json['data'] as Map)['pageInfo'] as Map;
    info['notice'] = 'unverified field';
    info['rules'] = 'unverified field';
    (json['data'] as Map)['cards'] = <Object?>[
      ...((json['data'] as Map)['cards'] as List),
      {'card_type': 41, 'item_name': '公告', 'item_content': '<p></p>'}
    ];
    final page = await SuperTopicApi(getJson: (_) async => json).fetch(topicId);
    expect(page.notice, isNull);
    expect(page.rules, isNull);
  });

  test('detail uses server metadata, dynamic containers and pageInfo cursor',
      () async {
    Uri? request;
    final api = SuperTopicApi(getJson: (uri) async {
      request = uri;
      return detailResponse();
    });
    final result = await api.fetch(topicId);
    expect(request!.host, 'm.weibo.cn');
    expect(request!.path, '/api/container/getIndex');
    expect(request!.queryParameters['containerid'], topicId);
    expect(result.topic.name, '测试超话');
    expect(result.topic.avatar, 'https://wx1.sinaimg.cn/a.jpg');
    expect(result.topic.description, '社区简介');
    expect(result.topic.stats, ['阅读 10万', '帖子 200']);
    expect(result.topic.followed, isNull);
    expect(result.channels.map((e) => e.name), ['帖子', '视频']);
    expect(result.filters.single.containerId, '${topicId}_-_sort_time');
    expect(result.feed.posts.single.id, '1');
    expect(result.feed.next!.parameters, {'since_id': 'next/opaque'});
    expect(result.notice, isNull);
    expect(result.rules, isNull);
  });

  test('continuation is opaque, repeated and empty cursors stop', () async {
    Uri? request;
    final api = SuperTopicApi(getJson: (uri) async {
      request = uri;
      return detailResponse();
    });
    final result = await api.fetch('${topicId}_-_video',
        cursor: const FeedCursor({'since_id': 'next/opaque'}));
    expect(request!.queryParameters['since_id'], 'next/opaque');
    expect(result.feed.next, isNull);
    for (final since in ['', '0', null]) {
      final end = await SuperTopicApi(
          getJson: (_) async => detailResponse(since: since)).fetch(topicId);
      expect(end.feed.next, isNull);
    }
  });

  test('malformed and session responses do not become empty communities',
      () async {
    for (final response in [
      {'ok': 1, 'data': {}},
      {
        'ok': 1,
        'data': {
          'pageInfo': {'page_title': 'title'}
        }
      },
      {'ok': -100, 'url': '/login'},
    ]) {
      await expectLater(
          SuperTopicApi(getJson: (_) async => response).fetch(topicId),
          throwsA(isA<FeedException>()));
    }
    var called = false;
    await expectLater(
        SuperTopicApi(getJson: (_) async {
          called = true;
          return detailResponse();
        }).fetch('https://evil.test/'),
        throwsA(isA<FeedException>()));
    expect(called, false);
    final empty = detailResponse();
    (empty['data'] as Map)['cards'] = [];
    expect(
        (await SuperTopicApi(getJson: (_) async => empty).fetch(topicId))
            .feed
            .posts,
        isEmpty);
  });

  test('search uses official desktop query and deduplicates safe topic rows',
      () async {
    final requests = <Uri>[];
    final api = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'count': 3,
        'data': [
          {
            'title': '<b>测试</b>',
            'image': '//wx1.sinaimg.cn/b.jpg',
            'description': '阅读 10万',
            'scheme': 'https://m.weibo.cn/p/index?containerid=$topicId'
          },
          {'title': 'duplicate', 'scheme': '/p/index?containerid=$topicId'},
          {'title': 'ordinary topic', 'scheme': 'https://m.weibo.cn/k/test'},
          {
            'title': 'bad host',
            'scheme': 'https://evil.test/p/index?containerid=$topicId'
          },
        ]
      };
    });
    final result = await api.search('猫 & 狗');
    expect(requests.single.host, 'weibo.com');
    expect(requests.single.path, '/ajax/stopic/list');
    expect(requests.single.queryParameters,
        {'sort_id': '0', 'keyword': '猫 & 狗', 'page': '1'});
    expect(result.topics.single.id, topicId);
    expect(result.topics.single.name, '测试');
    expect(result.topics.single.description, '阅读 10万');
    expect(result.next!.parameters['page'], '2');
  });

  test('discovery selects the first server category without guessing an ID',
      () async {
    final requests = <Uri>[];
    final api = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      if (uri.path.endsWith('/cates'))
        return {
          'ok': 1,
          'data': [
            {'id': 8, 'name': '推荐'}
          ]
        };
      return {'ok': 1, 'count': 1, 'data': []};
    });
    expect((await api.discovery()).topics, isEmpty);
    expect(requests.last.queryParameters['sort_id'], '8');
  });

  test('followed uses the official chaohua tab and merges fixed rows once',
      () async {
    final requests = <Uri>[];
    final api = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {
          'pageType': 'chaohua',
          'name': '超话',
          'max_page': 2,
          'total_number': 2,
          'fixedData': [
            {
              'name': '置顶',
              'list': [
                {
                  'oid': topicId,
                  'link': '/page/$topicId',
                  'title': '置顶超话',
                  'pic': '//wx1.sinaimg.cn/x.jpg',
                  'content1': '社区简介',
                  'content2': '粉丝 10',
                  'following': true
                },
              ]
            }
          ],
          'list': [
            {
              'oid': topicId,
              'link': '/page/$topicId',
              'title': '重复',
              'following': true
            }
          ],
        }
      };
    });
    final page = await api.followed();
    expect(requests.single.path, '/ajax/profile/topicContent');
    expect(requests.single.queryParameters,
        {'tabid': '231093_-_chaohua', 'page': '1'});
    expect(page.topics.single.id, topicId);
    expect(page.topics.single.name, '置顶超话');
    expect(page.topics.single.followed, true);
    expect(page.topics.single.stats, ['粉丝 10']);
    expect(page.next!.parameters, {'page': '2'});
    final last = await api.followed(cursor: page.next);
    expect(last.topics.single.name, '重复');
    expect(last.next, isNull);
  });

  test('followed verifies account and discards an account change during read',
      () async {
    String? uid = '42';
    final paths = <String>[];
    final api = SuperTopicApi(
        expectedUid: () => uid,
        getJson: (uri) async {
          paths.add(uri.path);
          if (uri.path.endsWith('/config')) return {'ok': 1, 'data': '42'};
          uid = '43';
          return {
            'ok': 1,
            'data': {'list': [], 'max_page': 1}
          };
        });
    await expectLater(
        api.followed(),
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'session', true)));
    expect(paths, ['/ajax/statuses/config', '/ajax/profile/topicContent']);
    final mismatch = SuperTopicApi(
        expectedUid: () => '42', getJson: (_) async => {'ok': 1, 'data': '99'});
    await expectLater(mismatch.followed(), throwsA(isA<FeedException>()));
  });

  test('album cards expose original images without fabricating posts',
      () async {
    final json = detailResponse();
    (json['data'] as Map)['cards'] = [
      {
        'card_type': 47,
        'pics': [
          {
            'pic_middle': '//wx1.sinaimg.cn/thumb.jpg',
            'pic_big': '//wx1.sinaimg.cn/full.jpg'
          },
          {'pic_middle': 'javascript:alert(1)'},
        ]
      }
    ];
    final page = await SuperTopicApi(getJson: (_) async => json).fetch(topicId);
    expect(page.feed.posts, isEmpty);
    expect(page.mediaImages.single.fullUrl, 'https://wx1.sinaimg.cn/full.jpg');
    expect(page.mediaImages.single.thumbnailUrl,
        'https://wx1.sinaimg.cn/thumb.jpg');
    expect(page.feed.next!.parameters, {'since_id': 'next/opaque'});
  });

  test('server channels can use a different container family', () async {
    final json = detailResponse();
    final info = (json['data'] as Map)['pageInfo'] as Map;
    info['cardlist_head_cards'] = [
      {
        'channel_list': [
          {'name': '相册', 'containerid': '230283server_album'}
        ]
      }
    ];
    final requests = <Uri>[];
    final api = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      return json;
    });
    final page = await api.fetch(topicId);
    await api.fetch(page.channels.single.containerId);
    expect(requests.last.queryParameters['containerid'], '230283server_album');
  });

  test(
      'list pagination stops on last page and rejects errors and malformed rows',
      () async {
    final requests = <Uri>[];
    final api = SuperTopicApi(getJson: (uri) async {
      requests.add(uri);
      return {
        'count': 2,
        'data': [
          {'title': '测试', 'scheme': 'https://weibo.com/p/$topicId'}
        ]
      };
    });
    final result = await api.search('测试',
        cursor: const FeedCursor(
            {'page': '2', 'sort_id': '999', 'keyword': 'other'}));
    expect(result.next, isNull);
    expect(requests.single.queryParameters,
        {'sort_id': '0', 'keyword': '测试', 'page': '2'});
    for (final json in [
      {'ok': false, 'data': []},
      {'errno': 123, 'data': []},
      {'ok': 1, 'data': null},
      {
        'data': [
          {'title': 'unreadable'}
        ]
      },
    ]) {
      await expectLater(SuperTopicApi(getJson: (_) async => json).search('测试'),
          throwsA(isA<FeedException>()));
    }
  });

  test(
      'explicit supertopic links are validated independently of ordinary topics',
      () {
    expect(superTopicContainerId('https://weibo.com/page/$topicId'), topicId);
    expect(superTopicContainerId('https://weibo.com/p/$topicId'), topicId);
    expect(superTopicContainerId('sinaweibo://pageinfo?containerid=$topicId'),
        topicId);
    expect(superTopicContainerId('/p/index?containerid=$topicId'), topicId);
    for (final url in [
      'https://evil.test/p/$topicId',
      'https://weibo.com@evil.test/p/$topicId',
      'javascript:alert(1)',
      'https://m.weibo.cn/k/test',
      'https://m.weibo.cn/p/100101other',
    ]) {
      expect(superTopicContainerId(url), isNull);
    }
  });
}
