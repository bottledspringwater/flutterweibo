import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/copy.dart';

void main() {
  test('catalog includes the local subscriptions board beside existing feeds',
      () {
    expect(homeBoards.values.map((board) => board.key), [
      'latest',
      'following',
      'recommended',
      'hot',
      'special',
      'circle',
      'original',
      'videos',
      'super-topic',
      'subscription',
      'group-posts',
      'secret',
      'subscriptions',
    ]);
    expect(isPersistableHomeBoardKey('subscriptions'), isTrue);
    expect(homeBoards[subscriptionsHomeBoardId]!.needsLogin, isTrue);
  });

  test('mobile discovery requests only an authenticated following directory',
      () async {
    final requests = <Uri>[];
    final api = HomeBoardsApi((uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {
          'channel': [
            {'gid': '2', 'name': '科技', 'type': 'trend'},
            {'gid': '3_sample', 'name': '新频道'},
          ],
          'groups': [
            {'gid': '6', 'name': '特别关注'},
            {'gid': '7', 'name': '摄影'},
            {'gid': '8', 'name': '悄悄关注'},
            {'gid': '9', 'name': '互相关注'},
          ],
        },
      };
    });
    expect(await api.discoverMobile(signedIn: false), isEmpty);
    expect(requests, isEmpty);
    final signedIn = await api.discoverMobile(signedIn: true);
    expect(signedIn.single.key, 'mobile-group:7');
    expect(requests.single.path, '/api/config/list');
  });

  test('following groups keep the resolved ID and stop on a repeated cursor',
      () async {
    final requests = <Uri>[];
    final api = HomeBoardsApi((uri) async {
      requests.add(uri);
      if (uri.path == '/api/config/list') {
        return {
          'ok': 1,
          'data': {
            'groups': [
              {'gid': '20123', 'name': '特别关注'},
            ],
          },
        };
      }
      return {
        'ok': 1,
        'data': {
          'statuses': [
            {'idstr': '123', 'text': '微博正文'},
          ],
          'max_id': 'next',
        },
      };
    });
    final first = await api.fetch(homeBoards[4]!, null);
    final second = await api.fetch(homeBoards[4]!, first.next);
    expect(first.posts.single.id, '123');
    expect(second.next, isNull);
    expect(requests.map((uri) => uri.path), [
      '/api/config/list',
      '/feed/group',
      '/feed/group',
    ]);
    expect(requests.last.queryParameters, {'gid': '20123', 'max_id': 'next'});
  });

  for (final board in [
    homeBoards[7]!,
    const HomeBoard('desktop-group:20123', '摄影', HomeSource.desktopGroup, '20123'),
  ]) {
    test('${board.key} keeps mobile pagination after fallback', () async {
      final requests = <Uri>[];
      final api = HomeBoardsApi((uri) async {
        requests.add(uri);
        if (uri.path == '/api/config/list') {
          return {
            'ok': 1,
            'data': {
              'groups': [
                {'gid': '20345', 'name': '原创'},
              ],
            },
          };
        }
        return {
          'ok': 1,
          'data': {
            'statuses': [
              {'idstr': '123', 'text': '微博正文'},
            ],
            'max_id': 'next',
          },
        };
      });
      final first = await api.fetchMobileFallback(board, null, uid: '123');
      final second = await api.fetch(board, first.next, uid: '123');
      final original = board.key == 'original';
      final gid = original ? '20345' : '20123';
      expect(requests.every((uri) => uri.host == 'm.weibo.cn'), isTrue);
      expect(requests.map((uri) => uri.path), [
        if (original) '/api/config/list',
        '/feed/group',
        '/feed/group',
      ]);
      expect(requests[requests.length - 2].queryParameters, {'gid': gid});
      expect(requests.last.queryParameters, {'gid': gid, 'max_id': 'next'});
      expect(second.next, isNull);
    });
  }

  for (final (index, gid) in [(7, '11001123'), (8, '11002123')]) {
    test('missing mobile group defaults to $gid', () async {
      final requests = <Uri>[];
      final api = HomeBoardsApi((uri) async {
        requests.add(uri);
        return {'ok': 1, 'data': {'groups': [], 'statuses': []}};
      });
      await api.fetchMobileFallback(homeBoards[index]!, null, uid: '123');
      expect(requests.map((uri) => uri.path), ['/api/config/list', '/feed/group']);
      expect(requests.last.queryParameters, {'gid': gid});
    });
  }

  test('mobile session errors stop group fallback', () async {
    final requests = <Uri>[];
    const failure = FeedException(Copy.pleaseLogInAgainOrCompleteVerification,
        needsSession: true);
    final api = HomeBoardsApi((uri) async {
      requests.add(uri);
      throw failure;
    });
    await expectLater(api.fetchMobileFallback(homeBoards[7]!, null, uid: '123'),
        throwsA(same(failure)));
    expect(requests.single.path, '/api/config/list');
  });

  for (final data in ['', null, 'null', 0, '0', '456']) {
    test('desktop identity ${data.runtimeType} "$data" requires verification',
        () async {
      final api = HomeBoardsApi((uri) async {
        expect(uri.path, '/ajax/statuses/config');
        return {'ok': 1, 'data': data};
      });
      final message = data == '456'
          ? Copy.yourDesktopLoginBelongsToADifferent
          : Copy.pleaseLogInAgainOrCompleteVerification;
      await expectLater(
          api.fetch(homeBoards[7]!, null, uid: '123'),
          throwsA(isA<FeedException>()
              .having((error) => error.needsSession, 'needsSession', isTrue)
              .having((error) => error.displayMessage, 'message', message)));
    });
  }

  for (final groupResult in ['missing', 'empty', 'failed']) {
    test('super-topic recovers from a $groupResult desktop group feed',
        () async {
      const mobileTopic = '100808aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      const desktopTopic = '100808bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
      final requests = <Uri>[];
      final api = HomeBoardsApi((uri) async {
        requests.add(uri);
        switch (uri.path) {
          case '/ajax/statuses/config':
            return {'ok': 1, 'data': '123'};
          case '/ajax/feed/allGroups':
            return {
              'ok': 1,
              'groups': [
                {
                  'title': '默认分组',
                  'group': [
                    if (groupResult != 'missing')
                      {'title': '超话社区', 'gid': '102123'},
                  ],
                },
              ],
            };
          case '/ajax/feed/groupstimeline':
            expect(uri.queryParameters['list_id'], '102123');
            return groupResult == 'failed'
                ? {'ok': 0}
                : {'ok': 1, 'statuses': []};
          case '/ajax/profile/topicContent':
            expect(uri.queryParameters,
                {'tabid': '231093_-_chaohua', 'page': '1'});
            return {
              'ok': 1,
              'data': {
                'list': [
                  {'oid': mobileTopic, 'title': '移动超话', 'following': 1},
                  {'oid': desktopTopic, 'title': '桌面超话', 'following': 1},
                ],
                'max_page': 1,
              },
            };
          case '/api/container/getIndex':
            if (uri.queryParameters['containerid'] == mobileTopic) {
              final more = uri.queryParameters['since_id'] == 'mobile-next';
              return {
                'ok': 1,
                'data': {
                  'pageInfo': {
                    'page_title': '移动超话',
                    if (!more) 'since_id': 'mobile-next',
                  },
                  'cards': [
                    {
                      'card_group': [
                        {
                          'card_type': 9,
                          'mblog': {
                            'idstr': more ? '125' : '123',
                            'text': '移动微博',
                          },
                        },
                      ],
                    },
                  ],
                },
              };
            }
            return {
              'ok': 1,
              'data': {
                'pageInfo': {'page_title': '桌面超话'},
                'cards': [],
              },
            };
          case '/ajax_proxy/chaohua/page':
            expect(uri.queryParameters['flowId'], desktopTopic);
            return {
              'items': [
                {
                  'category': 'group',
                  'items': [
                    {
                      'category': 'feed',
                      'data': {'idstr': '124', 'text_raw': '桌面微博'},
                    },
                  ],
                },
              ],
            };
          default:
            throw StateError('Unexpected request: ${uri.path}');
        }
      });

      final board = homeBoards[28]!;
      final first = await api.fetch(board, null, uid: '123');
      expect(first.posts, everyElement(isA<WeiboPost>()));
      expect(first.posts.map((post) => post.id), ['123', '124']);
      expect(first.next, isNotNull);
      requests.clear();

      final second = await api.fetch(board, first.next, uid: '123');
      expect(second.posts.map((post) => post.id), ['125']);
      expect(second.next, isNull);
      expect(requests.map((uri) => uri.path), [
        '/ajax/statuses/config',
        '/api/container/getIndex',
      ]);
      expect(requests.last.queryParameters,
          {'containerid': mobileTopic, 'since_id': 'mobile-next'});
    });
  }

  test('super-topic preserves a working desktop group and its next max ID',
      () async {
    final requests = <Uri>[];
    final api = HomeBoardsApi((uri) async {
      requests.add(uri);
      return switch (uri.path) {
        '/ajax/statuses/config' => {'ok': 1, 'data': '123'},
        '/ajax/feed/allGroups' => {
            'ok': 1,
            'groups': [
              {
                'title': '默认分组',
                'group': [
                  {'title': '超话社区', 'gid': '102123'},
                ],
              },
            ],
          },
        '/ajax/feed/groupstimeline' => {
            'ok': 1,
            'statuses': [
              {'idstr': '128', 'text_raw': '分组微博'},
            ],
            'max_id_str': 'desktop-next',
          },
        _ => throw StateError('Unexpected request: ${uri.path}'),
      };
    });
    final board = homeBoards[28]!;
    final first = await api.fetch(board, null, uid: '123');
    expect(first.posts.single.id, '128');
    final second = await api.fetch(board, first.next, uid: '123');
    expect(requests.last.queryParameters['max_id'], 'desktop-next');
    expect(second.next, isNull);
  });

  test('super-topic retries the same cursor and pages past overlapping posts',
      () async {
    const topic = '100808aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    var failOnce = true;
    final requests = <String?>[];
    final api = HomeBoardsApi((uri) async {
      switch (uri.path) {
        case '/ajax/statuses/config':
          return {'ok': 1, 'data': '123'};
        case '/ajax/feed/allGroups':
          return {'ok': 1, 'groups': []};
        case '/ajax/profile/topicContent':
          return {
            'ok': 1,
            'data': {
              'list': [
                {'oid': topic, 'title': '已关注超话'},
              ],
              'max_page': 1,
            },
          };
        case '/api/container/getIndex':
          final since = uri.queryParameters['since_id'];
          requests.add(since);
          if (since == 'one' && failOnce) {
            failOnce = false;
            return {'ok': 0};
          }
          return {
            'ok': 1,
            'data': {
              'pageInfo': {'since_id': since == 'one' ? 'two' : 'one'},
              'cards': [
                {
                  'mblog': {
                    'idstr': since == 'two' ? '125' : '123',
                    'text': '超话微博',
                  },
                },
              ],
            },
          };
        default:
          throw StateError('Unexpected request: ${uri.path}');
      }
    });
    final controller = FeedController(
      keepCursorOnOverlap: true,
      load: (cursor) => api.fetch(homeBoards[28]!, cursor, uid: '123'),
    );
    addTearDown(controller.dispose);

    await controller.refresh();
    await controller.loadMore();
    expect(controller.error, isA<FeedException>());
    await controller.retry();
    expect(controller.error, isNull);
    expect(controller.posts.single.id, '123');
    expect(controller.hasMore, isTrue);
    await controller.loadMore();
    expect(controller.posts.map((post) => post.id), ['123', '125']);
    expect(controller.hasMore, isFalse);
    expect(requests, [null, 'one', 'one', 'two']);
  });

  test('super-topic never falls back across a desktop account mismatch',
      () async {
    final requests = <Uri>[];
    final api = HomeBoardsApi((uri) async {
      requests.add(uri);
      return {'ok': 1, 'data': '456'};
    });

    await expectLater(
        api.fetch(homeBoards[28]!, null, uid: '123'),
        throwsA(isA<FeedException>()
            .having((error) => error.needsSession, 'needsSession', isTrue)));
    expect(requests.single.path, '/ajax/statuses/config');
  });

  test('desktop discovery exposes only custom groups of the verified account',
      () async {
    final requests = <Uri>[];
    final api = HomeBoardsApi((uri) async {
      requests.add(uri);
      if (uri.path == '/ajax/statuses/config') {
        return {'ok': 1, 'data': '123'};
      }
      return {
        'ok': 1,
        'data': {
          'groups': [
            {
              'title': '默认分组',
              'group': [
                {'gid': '20121', 'title': '互相关注'},
              ],
            },
            {
              'title': '我的分组',
              'group': [
                {'gid': '20123', 'title': '摄影'},
              ],
            },
            {
              'title': '我的频道',
              'group': [
                {'gid': '30123', 'title': '娱乐'},
              ],
            },
            {
              'title': '频道推荐',
              'group': [
                {'gid': '40123', 'title': '时尚'},
              ],
            },
          ],
        },
      };
    });
    expect(await api.discoverDesktop('456'), isEmpty);
    expect(requests, hasLength(1));
    final boards = await api.discoverDesktop('123');
    expect(boards.single.key, 'desktop-group:20123');
    expect(boards.single.needsLogin, isTrue);
  });
}
