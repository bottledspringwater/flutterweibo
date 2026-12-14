import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/profile/new_followers_api.dart';

void main() {
  test('reads actual new follower section with owner and notification count',
      () async {
    final requests = <Uri>[];
    final api = NewFollowersApi(
        uid: '42',
        newFollowerCount: 7,
        getJson: (uri) async {
          requests.add(uri);
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '42'};
          expect(uri.path, '/ajax/friendships/friends');
          expect(uri.queryParameters, {
            'uid': '42',
            'type': 'new_follows',
            'relate': 'fans',
            'page': '2',
            'count': '20',
            'newFollowerCount': '7'
          });
          return {
            'ok': 1,
            'users': [
              {'id': 99, 'screen_name': 'General fan'}
            ],
            'new_follows': {
              'title': 'New fans',
              'tips': 'Recent followers',
              'list': [
                {
                  'idstr': '11',
                  'screen_name': '<b>New fan</b>',
                  'description': 'Hello',
                  'mbtype': 12,
                  'mbrank': 4,
                  'verified': true,
                  'origin_source_info': {'text': 'Profile'}
                },
                {
                  'id': 11,
                  'screen_name': 'Duplicate fan',
                  'mbtype': 0,
                },
              ]
            }
          };
        });
    final result = await api.fetch(2);
    expect(requests.first.queryParameters, {'type': 'uid'});
    expect(result.users.single.id, '11');
    expect(result.users.single.name, 'New fan');
    expect(result.users.single.description, 'Hello');
    expect(result.users.single.identity.known, isTrue);
    expect(result.users.single.identity.membership, isNull);
    expect(result.users.single.identity.verification, isNotNull);
    expect(result.tips, 'Recent followers');
    expect(result.hasMore, isTrue);
  });
  test('mismatching account blocks private follower read', () async {
    final api = NewFollowersApi(
        uid: '42',
        getJson: (uri) async {
          expect(uri.path, '/ajax/statuses/config');
          return {'ok': 1, 'data': '99'};
        });
    await expectLater(
        api.fetch(1),
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'needsSession', true)));
  });
  test('missing section ends official new followers list', () async {
    final api = NewFollowersApi(
        uid: '42',
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': 42}
            : {
                'ok': 1,
                'users': [
                  {'id': 99, 'screen_name': 'General fan'}
                ]
              });
    final result = await api.fetch(1);
    expect(result.users, isEmpty);
    expect(result.hasMore, isFalse);
  });
  test('malformed nonempty notification list is an error', () async {
    final api = NewFollowersApi(
        uid: '42',
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': 42}
            : {
                'ok': 1,
                'new_follows': {
                  'list': [
                    {'id': 'not-a-user'}
                  ]
                }
              });
    await expectLater(api.fetch(1), throwsA(isA<FeedException>()));
  });
}
