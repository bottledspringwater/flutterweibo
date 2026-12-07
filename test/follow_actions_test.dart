import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  var following = false, generation = 0, owner = '7';
  Object? reported = false;
  var acceptWrite = true;
  final writes = <(String, Map<String, String>)>[];
  Completer<void>? gate;
  late PostActionsApi api;
  setUp(() {
    following = false;
    generation = 0;
    owner = '7';
    reported = false;
    acceptWrite = true;
    writes.clear();
    gate = null;
    api = PostActionsApi(
      generation: () => generation,
      getJson: (uri) async {
        if (uri.path == '/api/config')
          return {
            'ok': 1,
            'data': {'login': true, 'uid': owner, 'st': 'token'}
          };
        await gate?.future;
        return {
          'ok': 1,
          'data': {
            'userInfo': {'id': '12', 'screen_name': '作者', 'following': reported}
          }
        };
      },
      postForm: (uri, fields) async {
        writes.add((uri.path, fields));
        if (acceptWrite) {
          following = !following;
          reported = following;
        }
        return {'ok': 1};
      },
    );
  });
  test(
      'follow and unfollow send official current sub_type then verify readback',
      () async {
    final state = await api.readFollowState('12');
    expect(state.owner, '7');
    expect(state.profile.isFollowing, false);
    await api.setFollowing('12', true,
        expectedUid: '7', expectedFollowing: false);
    await api.setFollowing('12', false,
        expectedUid: '7', expectedFollowing: true);
    expect(writes.map((write) => write.$1),
        ['/api/friendships/create', '/api/friendships/destory']);
    expect(writes.map((write) => write.$2), [
      {'uid': '12', 'sub_type': '0', 'st': 'token'},
      {'uid': '12', 'sub_type': '1', 'st': 'token'},
    ]);
  });
  test(
      'self, unknown state, stale relationship and changed account never write',
      () async {
    for (final value in [null, true]) {
      reported = value;
      await expectLater(
          api.setFollowing('12', true,
              expectedUid: '7', expectedFollowing: false),
          throwsA(isA<FeedException>()));
    }
    reported = false;
    owner = '12';
    await expectLater(
        api.setFollowing('12', true,
            expectedUid: '12', expectedFollowing: false),
        throwsA(isA<FeedException>()));
    owner = '8';
    await expectLater(
        api.setFollowing('12', true,
            expectedUid: '7', expectedFollowing: false),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('server success without relationship readback is not confirmed',
      () async {
    acceptWrite = false;
    await expectLater(
        api.setFollowing('12', true,
            expectedUid: '7', expectedFollowing: false),
        throwsA(isA<FeedException>()));
    expect(writes, hasLength(1));
  });
  test('concurrent action and session change during preflight prevent writes',
      () async {
    gate = Completer<void>();
    final first = api.setFollowing('12', true,
        expectedUid: '7', expectedFollowing: false);
    await Future<void>.delayed(Duration.zero);
    await expectLater(
        api.setFollowing('12', true,
            expectedUid: '7', expectedFollowing: false),
        throwsA(isA<FeedException>()));
    generation++;
    final failed = expectLater(first, throwsA(isA<FeedException>()));
    gate!.complete();
    await failed;
    expect(writes, isEmpty);
  });
}
