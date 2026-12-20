import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/profile/subscriptions_api.dart';

void main() {
  test(
      'special authors are checked in bounded chunks without repeating the group read',
      () async {
    int profiles = 0, groups = 0;
    final api = SubscriptionsApi(
        uid: '1',
        post: (_, __) async => fail('no writes'),
        getJson: (uri) async {
          expect(uri.queryParameters.containsKey('_localSpecial'), false);
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '1'};
          if (uri.path == '/api/config/list')
            return {
              'ok': 1,
              'data': {
                'groups': [
                  {'name': '特别关注', 'gid': '987654'}
                ]
              }
            };
          if (uri.path == '/ajax/profile/info') {
            profiles++;
            final id = uri.queryParameters['uid'];
            return {
              'ok': 1,
              'data': {
                'user': {'idstr': id, 'special_follow': id != '4'}
              }
            };
          }
          groups++;
          return {
            'ok': 1,
            'data': {
              'statuses': [
                for (var i = 2; i <= 8; i++)
                  {
                    'idstr': '$i',
                    'text': 'ok',
                    'user': {'idstr': '$i', 'screen_name': 'user'}
                  }
              ],
              'max_id': '1'
            }
          };
        });
    var first = await api.specialPosts(null);
    expect(profiles, 3);
    expect(first.posts.map((p) => p.id), ['2', '3']);
    final next = await api.specialPosts(first.next);
    expect(profiles, 6);
    expect(next.posts.map((p) => p.id), ['5', '6', '7']);
    final end = await api.specialPosts(next.next);
    expect(profiles, 7);
    expect(end.next?.parameters['max_id'], '1');
    expect(groups, 1);
  });
  test(
      'following preserves identity across sparse duplicates and honors expiry',
      () async {
    Map<String, dynamic> active(String id) => {
          'idstr': id,
          'screen_name': 'Account $id',
          'mbtype': 12,
          'mbrank': 6,
          'svip': 1,
          'verified': true,
          'verified_type': 2,
        };
    final api = SubscriptionsApi(
        uid: '1',
        post: (_, __) async => fail('no writes'),
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config') {
            return {'ok': 1, 'data': '1'};
          }
          expect(uri.path, '/ajax/profile/followContent');
          return {
            'ok': 1,
            'data': {
              'follows': {
                'users': [
                  {'user': active('2')},
                  active('3'),
                  {'idstr': '4', 'screen_name': 'Sparse account'},
                  active('5'),
                ],
                'next_cursor_str': '42',
              },
              'specialAttention': {
                'users': [
                  {'idstr': '2', 'screen_name': 'Sparse duplicate'},
                  {
                    'user': {
                      'idstr': '3',
                      'screen_name': 'Expired account',
                      'mbtype': 2,
                      'mbrank': 6,
                    },
                  },
                  {
                    'idstr': '5',
                    'screen_name': 'Unverified member',
                    'verified': false,
                  },
                ],
              },
            },
          };
        });
    final result = await api.following(1, null);
    expect(result.cursor, '42');
    expect(result.users.map((user) => user.special), [true, true, null, true]);
    final [activeUser, expiredUser, sparseUser, unverifiedUser] = result.users;
    expect(activeUser.identity.membership, Membership.svip);
    expect(activeUser.identity.verification, Verification.organization);
    expect(expiredUser.identity.known, isTrue);
    expect(expiredUser.identity.membership, isNull);
    expect(expiredUser.identity.verification, Verification.organization);
    expect(sparseUser.identity.known, isFalse);
    expect(unverifiedUser.identity.membership, Membership.svip);
    expect(unverifiedUser.identity.verification, isNull);
  });

  test('special source validates outer authors before publishing any rows',
      () async {
    final allowed = Completer<Map<String, dynamic>>();
    final checked = <String>[];
    var stillSpecial = true;
    Map<String, dynamic> post(String id, String? author) => {
          'idstr': id,
          'text_raw': 'post $id',
          if (author != null)
            'user': {'idstr': author, 'screen_name': 'author'},
          if (author == '2')
            'retweeted_status': {
              'idstr': '50',
              'text_raw': 'quoted post',
              'user': {'idstr': '9', 'screen_name': 'quoted author'}
            },
        };
    final api = SubscriptionsApi(
        uid: '1',
        post: (_, __) async => fail('no writes'),
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '1'};
          if (uri.path == '/api/config/list')
            return {
              'ok': 1,
              'data': {
                'groups': [
                  {'name': '特别关注', 'gid': '987654'}
                ]
              }
            };
          if (uri.path == '/ajax/profile/info') {
            final target = uri.queryParameters['uid']!;
            checked.add(target);
            if (target == '2' && stillSpecial) return allowed.future;
            return {
              'ok': 1,
              'data': {
                'user': {'idstr': target, 'special_follow': false}
              }
            };
          }
          return {
            'ok': 1,
            'data': {
              'statuses': [
                post('100', '3'),
                post('90', '2'),
                post('80', null),
                post('70', '2')
              ],
              'max_id': '60'
            }
          };
        });
    var published = false;
    final pending = api.specialPosts(null).then((page) {
      published = true;
      return page;
    });
    await Future<void>.delayed(Duration.zero);
    expect(published, isFalse);
    allowed.complete({
      'ok': 1,
      'data': {
        'user': {'idstr': '2', 'special_follow': true}
      }
    });
    final result = await pending;
    expect(result.posts.map((post) => post.id), ['90', '70']);
    expect(result.posts.first.retweet!.authorUid, '9');
    expect(checked.toSet(), {'2', '3'});
    expect(checked.length, 2);
    expect(result.next!.parameters['max_id'], '60');
    final warm = await api.specialPosts(null, revalidate: false);
    expect(warm.posts.length, 2);
    expect(checked.length, 2);
    stillSpecial = false;
    final refreshed = await api.specialPosts(null);
    expect(refreshed.posts, isEmpty);
    expect(refreshed.next!.parameters['max_id'], '60');
  });

  for (final unknownRelationship in [true, false]) {
    test(
        'unverified special membership or changed owner rejects the page '
        '(unknown=$unknownRelationship)', () async {
      var identityReads = 0;
      final api = SubscriptionsApi(
          uid: '1',
          post: (_, __) async => fail('no writes'),
          getJson: (uri) async {
            if (uri.path == '/ajax/statuses/config') {
              identityReads++;
              return {'ok': 1, 'data': identityReads == 1 ? '1' : '99'};
            }
            if (uri.path == '/api/config/list')
              return {
                'ok': 1,
                'data': {
                  'groups': [
                    {'name': '特别关注', 'gid': '987654'}
                  ]
                }
              };
            if (uri.path == '/ajax/profile/info')
              return {
                'ok': 1,
                'data': {
                  'user': {
                    'idstr': '2',
                    if (!unknownRelationship) 'special_follow': true
                  }
                }
              };
            return {
              'ok': 1,
              'data': {
                'statuses': [
                  {
                    'idstr': '90',
                    'text_raw': 'unverified',
                    'user': {'idstr': '2', 'screen_name': 'author'}
                  }
                ],
                'max_id': 0
              }
            };
          });
      await expectLater(api.specialPosts(null), throwsA(isA<FeedException>()));
    });
  }

  test('author timeline reads profile pages and carries author cursor',
      () async {
    final requests = <Uri>[];
    final api = SubscriptionsApi(
        uid: '1',
        getJson: (uri) async {
          requests.add(uri);
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '1'};
          return {
            'ok': 1,
            'data': {
              'list': [
                {
                  'idstr': '42',
                  'text_raw': 'hello',
                  'user': {'idstr': '2', 'screen_name': 'A'}
                }
              ],
              'since_id': '40'
            }
          };
        },
        post: (_, __) async => fail('read-only subscription feed'));
    final result = await api.authorPosts(
        '2', const FeedCursor({'page': '3', 'since_id': '50'}));
    expect(result.posts.single.id, '42');
    expect(result.next!.parameters, {'page': '4', 'since_id': '40'});
    expect(requests.map((request) => request.path), [
      '/ajax/statuses/config',
      '/ajax/statuses/mymblog',
      '/ajax/statuses/config',
    ]);
    final uri = requests[1];
    expect(uri.queryParameters,
        {'uid': '2', 'page': '3', 'feature': '0', 'since_id': '50'});
  });

  test(
      'author source excludes other authors without losing reposts or pagination',
      () async {
    Map<String, dynamic> post(String id, String? author,
            {bool repost = false}) =>
        {
          'idstr': id,
          'text_raw': 'post',
          if (author != null)
            'user': {'idstr': author, 'screen_name': 'author'},
          if (repost)
            'retweeted_status': {
              'idstr': '96',
              'text_raw': 'original',
              'user': {'idstr': '3', 'screen_name': 'original author'}
            }
        };
    final api = SubscriptionsApi(
        uid: '1',
        post: (_, __) async => fail('no writes'),
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '1'};
          final page = uri.queryParameters['page'] ?? '1';
          return {
            'ok': 1,
            'data': {
              'list': switch (page) {
                '1' => [
                    post('100', '3'),
                    {
                      'card_group': [post('99', '4')]
                    },
                    post('98', null),
                    post('97', '2', repost: true)
                  ],
                '2' => [post('94', '3')],
                _ => [post('92', '2')]
              },
              'since_id': page == '1' ? '95' : '93',
              'bottom_tips_visible': page == '3'
            }
          };
        });
    final first = await api.authorPosts('2', null);
    expect(first.posts.map((post) => post.id), ['97']);
    expect(first.posts.single.retweet!.authorUid, '3');
    final second = await api.authorPosts('2', first.next);
    expect(second.posts, isEmpty);
    expect(second.next, isNotNull);
    final third = await api.authorPosts('2', second.next);
    expect(third.posts.single.id, '92');
    expect(third.next, isNull);
  });

  test('special feed discovers current group and carries its own cursor',
      () async {
    final requests = <Uri>[];
    final api = SubscriptionsApi(
        uid: '1',
        getJson: (uri) async {
          requests.add(uri);
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '1'};
          if (uri.path == '/ajax/profile/info')
            return {
              'ok': 1,
              'data': {
                'user': {'idstr': '2', 'special_follow': true}
              }
            };
          if (uri.path == '/api/config/list') {
            return {
              'ok': 1,
              'data': {
                'groups': [
                  {'name': '特别关注', 'gid': '987654'}
                ]
              }
            };
          }
          return {
            'ok': 1,
            'data': {
              'statuses': [
                {
                  'idstr': '42',
                  'text_raw': 'hello',
                  'user': {'idstr': '2', 'screen_name': 'Author'}
                }
              ],
              'max_id': '40'
            }
          };
        },
        post: (_, __) async => fail('read-only subscription feed'));
    final result = await api.specialPosts(null);
    expect(result.posts.single.id, '42');
    expect(result.next!.parameters, {'max_id': '40', 'gid': '987654'});
    await api.specialPosts(result.next);
    expect(requests.where((u) => u.path == '/api/config/list').length, 1);
    final group = requests.lastWhere((uri) => uri.path == '/feed/group');
    expect(group.queryParameters['gid'], '987654');
    expect(group.queryParameters['max_id'], '40');
  });

  test('read-only timeline rejects a different web account before requests',
      () async {
    final api = SubscriptionsApi(
        uid: '1',
        getJson: (_) async => {'ok': 1, 'data': '99'},
        post: (_, __) async => fail('no writes'));
    await expectLater(
        api.authorPosts('2', null), throwsA(isA<FeedException>()));
    await expectLater(api.specialPosts(null), throwsA(isA<FeedException>()));
  });
}
