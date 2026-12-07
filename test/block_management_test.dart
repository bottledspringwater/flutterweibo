import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/identity/user_identity.dart';

void main() {
  test(
      'block list uses numeric pages and only follows a valid server continuation',
      () async {
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'uid': '7', 'login': true}
            },
        postForm: (_, __) async => throw StateError('unexpected'),
        desktopGetJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '7'};
          expect(uri.path, '/ajax/setting/getFilteredUsers');
          expect(uri.queryParameters, {'page': '2'});
          return {
            'ok': 1,
            'card_group': [
              {
                'title_sub': 'Alice',
                'pic': 'https://example.org/a.jpg',
                'desc1': '微博/互动/关注'
              }
            ],
            'next_cursor': 3,
            'total': 21
          };
        });
    final page = await api.blockedUsers(2);
    expect(page.owner, '7');
    expect(page.users.single.name, 'Alice');
    expect(page.users.single.identity.known, isFalse);
    expect(page.more, true);
  });
  test('block list uses structured identity and never guesses from card icons',
      () async {
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'uid': '7', 'login': true}
            },
        postForm: (_, __) async => throw StateError('unexpected'),
        desktopGetJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '7'}
            : {
                'ok': 1,
                'card_group': [
                  {
                    'title_sub': 'Member',
                    'user': {
                      'mbtype': 12,
                      'mbrank': 7,
                      'svip': 1,
                      'verified': true,
                      'verified_type': 0,
                    },
                  },
                  {
                    'title_sub': 'Revoked',
                    'mbtype': 0,
                    'mbrank': 7,
                    'verified': false,
                  },
                  {
                    'title_sub': 'Unknown',
                    'icon': 'https://example.org/vip7.png',
                  },
                ],
                'next_cursor': 0,
              });
    final users = (await api.blockedUsers(1)).users;
    expect(users[0].identity.membership, Membership.svip);
    expect(users[0].identity.verification, Verification.personal);
    expect(users[1].identity.known, isTrue);
    expect(users[1].identity.isEmpty, isTrue);
    expect(users[2].identity.known, isFalse);
    expect(users[2].identity.isEmpty, isTrue);
  });
  test(
      'unblock verifies both accounts and sends the official UID or screen-name payload',
      () async {
    var owner = '7';
    var desktopOwner = '8';
    final writes = <(String, Map<String, String>)>[];
    final api = PostActionsApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {'uid': owner, 'login': true}
            },
        postForm: (_, __) async => throw StateError('unexpected'),
        desktopGetJson: (_) async => {'ok': 1, 'data': desktopOwner},
        desktopPostForm: (uri, body) async {
          writes.add((uri.path, body));
          return {'ok': 1};
        });
    await expectLater(api.unblockUser(uid: '12', expectedOwner: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
    desktopOwner = '7';
    await api.unblockUser(uid: '12', expectedOwner: '7');
    await api.unblockUser(screenName: 'Alice', expectedOwner: '7');
    expect(writes.map((w) => w.$1),
        ['/ajax/statuses/deleteFilters', '/ajax/setting/deleteFilteredUser']);
    expect(writes[0].$2, {'uid': '12'});
    expect(writes[1].$2, {'screen_name': 'Alice'});
    owner = '9';
    await expectLater(api.unblockUser(screenName: 'Alice', expectedOwner: '7'),
        throwsA(isA<FeedException>()));
    expect(writes.length, 2);
  });
  test('only explicit block flags restrict a profile; stale session reads fail',
      () async {
    var revision = 0;
    var stale = false;
    var explicit = false;
    final api = PostActionsApi(
        generation: () => revision,
        getJson: (_) async => {
              'ok': 1,
              'data': {'uid': '7', 'login': true}
            },
        postForm: (_, __) async => {'ok': 1},
        desktopGetJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': '7'};
          if (stale) revision++;
          return {
            'ok': 1,
            'data': {
              'user': {'id': 12},
              if (explicit) 'block_me': true,
              if (explicit) 'block': false
            }
          };
        });
    final unknown = await api.readBlockState('12');
    expect(unknown.blockedBy, isNull);
    expect(unknown.blocked, isNull);
    explicit = true;
    expect((await api.readBlockState('12')).blockedBy, true);
    stale = true;
    await expectLater(api.readBlockState('12'), throwsA(isA<FeedException>()));
  });
}
