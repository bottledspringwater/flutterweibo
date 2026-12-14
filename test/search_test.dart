import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';

Map<String, dynamic> postResponse(String id) => {
      'ok': 1,
      'data': {
        'cards': [
          {
            'card_group': [
              {
                'mblog': {'idstr': id, 'text': '结果'}
              }
            ]
          }
        ]
      }
    };
void main() {
  test('user search continuation replaces a revoked membership', () async {
    final api = SearchApi(getJson: (uri) async {
      final first = uri.queryParameters['page'] == '1';
      return {
        'ok': 1,
        'data': {
          'cards': [
            {
              'card_group': [
                {
                  'user': {
                    'idstr': '12',
                    'screen_name': first ? 'First name' : 'Duplicate name',
                    'mbtype': first ? 12 : 0,
                    if (first) ...{
                      'mbrank': 4,
                      'svip': 1,
                      'verified': true,
                      'verified_type': 0,
                    },
                  },
                },
                if (first) ...[
                  {
                    'user': {
                      'idstr': '12',
                      'screen_name': 'Duplicate name',
                      'verified': true,
                      'verified_type': 0,
                    },
                  },
                  {
                    'user': {'idstr': '13', 'screen_name': 'Unknown'},
                    'mbrank': 7,
                  },
                ],
              ],
            },
          ],
        },
      };
    });
    final controller = WeiboSearchController(api: api);
    addTearDown(controller.dispose);
    await controller.select(SearchKind.users);
    await controller.submit('account');
    final first = controller.current.users.first;
    expect(first.identity.membership, Membership.svip);
    expect(first.identity.verification, Verification.personal);
    expect(controller.current.users.last.identity.known, isFalse);

    await controller.loadMore();
    final updated = controller.current.users.first;
    expect(updated.name, 'First name');
    expect(updated.identity.known, isTrue);
    expect(updated.identity.membership, isNull);
    expect(updated.identity.verification, Verification.personal);
    expect(controller.current.hasMore, isFalse);
  });

  test('profile search forwards the opaque cursor and stops on repetition',
      () async {
    final requests = <Uri>[];
    final api = SearchApi(
        profileUid: '12',
        getJson: (uri) async {
          requests.add(uri);
          return {
            'ok': 1,
            'data': {
              'since_id': 'opaque/+',
              'list': [
                {'idstr': '${requests.length}', 'text': 'result'}
              ]
            }
          };
        });
    final first = await api.scopedSearch('猫', SearchKind.profile, page: 1);
    final second = await api.scopedSearch('猫', SearchKind.profile,
        page: 2, cursor: first.next);
    expect(requests.last.path, '/ajax/profile/searchblog');
    expect(requests.last.queryParameters, {
      'uid': '12',
      'feature': '0',
      'q': '猫',
      'page': '2',
      'since_id': 'opaque/+'
    });
    expect(second.hasMore, false);
  });

  test('advanced profile search keeps filters and the cursor on page two',
      () async {
    final requests = <Uri>[];
    final api = SearchApi(
        profileUid: '12',
        getJson: (uri) async {
          requests.add(uri);
          return {
            'ok': 1,
            'data': {
              'since_id': requests.length == 1 ? 'next' : '-1',
              'list': [
                {'idstr': '${requests.length}', 'text': 'result'}
              ],
            }
          };
        });
    final controller = WeiboSearchController(api: api);
    await controller.select(SearchKind.profile);
    await controller.submit('', profileFilters: const {
      'hasori': '1',
      'haspic': '1',
      'starttime': '100',
      'endtime': '200',
    });
    await controller.loadMore();
    expect(requests.last.path, '/ajax/statuses/searchProfile');
    expect(requests.last.queryParameters, {
      'uid': '12',
      'page': '2',
      'since_id': 'next',
      'q': '',
      'hasori': '1',
      'haspic': '1',
      'starttime': '100',
      'endtime': '200',
    });
    expect(controller.current.posts, hasLength(2));
    expect(controller.current.hasMore, isFalse);
    controller.dispose();
  });

  test('following scope and local history have independent results', () async {
    final api = SearchApi(
        getJson: (uri) async {
          expect(uri.path, '/ajax/statuses/search');
          expect(uri.queryParameters,
              {'q': 'cat', 'atten': '1', 'count': '10', 'page': '1'});
          return {
            'statuses': [
              {'idstr': '1', 'text': 'cat'}
            ],
            'total_number': 1
          };
        },
        readHistory: () async => [
              const WeiboPost(id: '2', author: 'CAT', text: 'hello'),
              const WeiboPost(id: '3', author: 'Other', text: 'dog'),
            ]);
    final controller = WeiboSearchController(api: api);
    await controller.select(SearchKind.following);
    await controller.submit('cat');
    expect(controller.current.posts.single.id, '1');
    await controller.select(SearchKind.history);
    expect(controller.current.posts.single.id, '2');
    expect(controller.current.hasMore, false);
    controller.dispose();
  });

  test('supertopic search delegates the exact endpoint and page cursor',
      () async {
    Uri? request;
    final api = SearchApi(getJson: (uri) async {
      request = uri;
      return {
        'count': 3,
        'data': [
          {
            'title': '猫超话',
            'description': '社区简介',
            'scheme': 'https://weibo.com/p/100808test'
          },
        ]
      };
    });
    final result = await api.search('猫 & 狗', SearchKind.superTopics, page: 2);
    expect(request!.host, 'weibo.com');
    expect(request!.path, '/ajax/stopic/list');
    expect(request!.queryParameters,
        {'sort_id': '0', 'keyword': '猫 & 狗', 'page': '2'});
    expect(result.topics.single.id, '100808test');
    expect(result.posts, isEmpty);
    expect(result.users, isEmpty);
    expect(result.hasMore, true);
    expect(result.next!.parameters, {'page': '3'});
  });

  test('supertopic state paginates separately and stops a repeated result',
      () async {
    final requests = <Uri>[];
    final controller =
        WeiboSearchController(api: SearchApi(getJson: (uri) async {
      requests.add(uri);
      if (uri.path == '/ajax/stopic/list')
        return {
          'count': 9,
          'data': [
            {'title': '猫超话', 'scheme': 'https://weibo.com/p/100808test'},
          ]
        };
      return postResponse('1');
    }));
    addTearDown(controller.dispose);
    await controller.submit('猫');
    await controller.select(SearchKind.superTopics);
    await controller.loadMore();
    expect(controller.current.topics.single.id, '100808test');
    expect(controller.current.hasMore, false);
    expect(controller.states[SearchKind.posts]!.posts.single.id, '1');
    expect(controller.states[SearchKind.users]!.attempted, false);
    expect(
        requests
            .where((uri) => uri.path == '/ajax/stopic/list')
            .map((uri) => uri.queryParameters['page']),
        ['1', '2']);
  });

  test('late supertopic query and account reset cannot replace current state',
      () async {
    final old = Completer<Map<String, dynamic>>();
    final account = Completer<Map<String, dynamic>>();
    Map<String, dynamic> result(String id) => {
          'count': 1,
          'data': [
            {'title': id, 'scheme': 'https://weibo.com/p/100808$id'}
          ]
        };
    final controller =
        WeiboSearchController(api: SearchApi(getJson: (uri) async {
      return switch (uri.queryParameters['keyword']) {
        '旧' => old.future,
        '切换' => account.future,
        _ => result('new'),
      };
    }));
    addTearDown(controller.dispose);
    await controller.select(SearchKind.superTopics);
    final pending = controller.submit('旧');
    await controller.submit('新');
    old.complete(result('old'));
    await pending;
    expect(controller.current.topics.single.id, '100808new');
    final switching = controller.submit('切换');
    controller.resetResults();
    account.complete(result('stale'));
    await switching;
    expect(controller.current.topics, isEmpty);
  });

  test('search encodes keyword and parses nested posts with page continuation',
      () async {
    Uri? request;
    final api = SearchApi(getJson: (uri) async {
      request = uri;
      return postResponse('1');
    });
    final page = await api.search('猫 & #狗', SearchKind.posts, page: 2);
    expect(request!.queryParameters['containerid'], '100103type=1&q=猫 & #狗');
    expect(request!.queryParameters['page'], '2');
    expect(page.posts.single.id, '1');
    expect(page.hasMore, true);
  });
  test('users are parsed and deduplicated without collecting post authors',
      () async {
    final api = SearchApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'cards': [
                  {
                    'card_group': [
                      {
                        'user': {
                          'id': 12,
                          'screen_name': '<b>测试</b>',
                          'description': '简介'
                        }
                      },
                      {
                        'user': {'id': 12, 'screen_name': '测试'}
                      },
                      {
                        'mblog': {
                          'user': {'id': 99}
                        }
                      }
                    ]
                  }
                ]
              }
            });
    final result = await api.search('测试', SearchKind.users);
    expect(result.users.single.uid, '12');
    expect(result.users.single.name, '测试');
  });
  test(
      'explicit end is empty, authentication and unknown structures are errors',
      () async {
    final empty = SearchApi(
        getJson: (_) async => {
              'ok': 0,
              'msg': '这里还没有内容',
              'data': {'cards': []}
            });
    expect((await empty.search('x', SearchKind.posts)).hasMore, false);
    for (final value in [
      {'ok': -100, 'url': '/login'},
      {'ok': 1, 'data': {}}
    ]) {
      final api = SearchApi(getJson: (_) async => value);
      await expectLater(
          api.search('x', SearchKind.posts), throwsA(isA<FeedException>()));
    }
  });
  test('late previous query cannot replace current results', () async {
    final old = Completer<Map<String, dynamic>>();
    final controller = WeiboSearchController(
        api: SearchApi(
            getJson: (uri) async =>
                uri.queryParameters['containerid']!.endsWith('旧')
                    ? old.future
                    : postResponse('2')));
    addTearDown(controller.dispose);
    final pending = controller.submit('旧');
    await controller.submit('新');
    old.complete(postResponse('1'));
    await pending;
    expect(controller.query, '新');
    expect(controller.states[SearchKind.posts]!.posts.single.id, '2');
  });
  test('duplicate page stops and refresh retry returns to page one', () async {
    var fail = false;
    final pages = <String>[];
    final c = WeiboSearchController(api: SearchApi(getJson: (uri) async {
      pages.add(uri.queryParameters['page']!);
      if (fail) throw const FeedException('断网');
      return postResponse('1');
    }));
    addTearDown(c.dispose);
    await c.submit('猫');
    await c.loadMore();
    expect(c.current.hasMore, false);
    fail = true;
    await c.refresh();
    expect(c.current.posts, hasLength(1));
    fail = false;
    await c.retry();
    expect(pages, ['1', '2', '1', '1']);
  });

  test('mobile search tabs (posts, images, videos) parse Chinese #topic# links safely',
      () async {
    final api = SearchApi(getJson: (uri) async {
      return {
        'ok': 1,
        'data': {
          'cards': [
            {
              'card_type': 9,
              'mblog': {
                'idstr': '5374191680881004',
                'user': {'id': 1001, 'screen_name': '测试用户'},
                'text':
                    '<a href="https://m.weibo.cn/search?containerid=231522type%3D1%26t%3D10%26q%3D%23%E5%AE%9D%E6%A0%BC%E4%B8%BD%E6%82%A6%E5%9C%A8%E6%8C%87%E9%97%B4%23&extparam=%23%E5%AE%9D%E6%A0%BC%E4%B8%BD%E6%82%A6%E5%9C%A8%E6%8C%87%E9%97%B4%23&launchid=10000360-page_H5"><span class="surl-text">#宝格丽悦在指间#</span></a> 内容',
              },
            },
          ],
        },
      };
    });
    for (final kind in [SearchKind.posts, SearchKind.images, SearchKind.videos]) {
      final result = await api.search('宝格丽', kind, page: 1);
      expect(result.posts, hasLength(1), reason: 'Failed for $kind');
      expect(result.posts.single.text, '#宝格丽悦在指间# 内容');
      expect(
        result.posts.single.shortLinks.values
            .any((url) => url.contains('containerid=231522')),
        isFalse,
      );
    }
  });
}
