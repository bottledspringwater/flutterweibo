import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/supertopics/supertopic_actions.dart';

const topic = '1008080123456789abcdef0123456789abcdef';

void main() {
  late SuperTopicActionsApi api;
  late PostActionsApi posts;
  late List<(Uri, Map<String, String>)> writes;
  late Map<String, dynamic> page, extend, response;
  var owner = '7', desktopOwner = '7', generation = 0, desktopGeneration = 0;
  var uploads = 0;
  Future<Map<String, dynamic>> desktopRead(Uri uri) async {
    if (uri.path == '/ajax/statuses/config') {
      return {'ok': 1, 'data': desktopOwner};
    }
    if (uri.path == '/ajax_proxy/chaohua/page') {
      expect(uri.queryParameters['flowId'], topic);
      return page;
    }
    if (uri.path == '/ajax_proxy/chaohua/page/extend') {
      expect(uri.queryParameters, {'page_id': topic, 'show_recommend': '1'});
      return extend;
    }
    throw StateError('Unexpected read: $uri');
  }

  setUp(() {
    owner = desktopOwner = '7';
    generation = desktopGeneration = uploads = 0;
    writes = [];
    page = {
      'header': {
        'data': {'oid': '1022:$topic', 'nick': 'Test topic'}
      },
      'items': <dynamic>[]
    };
    extend = {
      'is_followed': false,
      'is_checked': false,
      'follow_btn_text': '关注'
    };
    response = {'code': 100000, 'follow_btn_text': '已关注'};
    posts = PostActionsApi(
      generation: () => generation,
      desktopGeneration: () => desktopGeneration,
      getJson: (uri) async => {
        'ok': 1,
        'data': uri.path == '/api/config'
            ? {'uid': owner, 'login': true, 'st': 'csrf'}
            : {'idstr': owner, 'mbrank': 1, 'mbtype': 2}
      },
      postForm: (_, fields) async =>
          throw StateError('No mobile social writes'),
      desktopGetJson: desktopRead,
      desktopPostForm: (uri, fields) async {
        writes.add((uri, Map.of(fields)));
        if (uri.path.endsWith('/follow')) {
          extend = {...extend, 'is_followed': true, 'follow_btn_text': '已关注'};
        } else if (uri.path.endsWith('/unfollow')) {
          extend = {...extend, 'is_followed': false, 'follow_btn_text': '关注'};
        } else if (uri.path.endsWith('/checkin')) {
          extend = {...extend, 'is_checked': true};
        }
        return response;
      },
      uploadPostPhoto: (_, token) async {
        expect(token, 'csrf');
        uploads++;
        return {'ok': 1, 'pic_id': 'photo$uploads'};
      },
    );
    api = SuperTopicActionsApi(
        postActions: posts,
        timezone: 'Asia/Shanghai',
        platform: 'Android',
        userAgent: 'test-client');
  });
  Future<SuperTopicActionState> state() =>
      api.readState(topic, expectedUid: '7');
  Matcher failure(SuperTopicActionFailure value, {bool? submitted}) =>
      isA<SuperTopicActionException>()
          .having((e) => e.error, 'error', value)
          .having((e) => submitted == null || e.submitted == submitted,
              'submission state', true);

  test(
      'fresh account state controls capabilities; missing metadata grants none',
      () async {
    var value = await state();
    expect(value.ownerUid, '7');
    expect(value.name, 'Test topic');
    expect(value.following, false);
    expect(value.canPublish, false);
    expect(value.canFollow, true);
    extend.remove('is_followed');
    value = await state();
    expect(value.following, isNull);
    expect(value.canFollow, false);
    expect(value.canPublish, false);
  });
  test('follow uses verified desktop form and confirms actual refreshed state',
      () async {
    final result = await api.setFollowing(await state(), true);
    expect(result.state.following, true);
    expect(writes.single.$1.path, '/ajax_proxy/chaohua/page/follow');
    expect(writes.single.$2, {'page_id': topic});
  });
  test('unfollow requires its distinct success code', () async {
    extend['is_followed'] = true;
    response = {'code': 10000};
    final result = await api.setFollowing(await state(), false);
    expect(result.state.following, false);
    expect(writes.single.$1.path, '/ajax_proxy/chaohua/page/unfollow');
  });
  test('pending application or unknown follow state does not submit', () async {
    extend['follow_btn_text'] = '申请中';
    await expectLater(api.setFollowing(await state(), true),
        throwsA(failure(SuperTopicActionFailure.permissionDenied)));
    expect(writes, isEmpty);
  });
  test('intervening server state prevents toggling wrong action', () async {
    final before = await state();
    extend['is_followed'] = true;
    await expectLater(api.setFollowing(before, true),
        throwsA(failure(SuperTopicActionFailure.stateChanged)));
    expect(writes, isEmpty);
  });
  test('redirect or application response is never reported as followed',
      () async {
    response = {
      'code': 100000,
      'scheme': 'https://example.test',
      'follow_btn_text': '申请中'
    };
    await expectLater(
        api.setFollowing(await state(), true),
        throwsA(failure(SuperTopicActionFailure.resultUnconfirmed,
            submitted: true)));
    expect(writes, hasLength(1));
  });
  test('success envelope without changed state is unconfirmed and not retried',
      () async {
    final noChange = SuperTopicActionsApi(
        postActions: PostActionsApi(
            getJson: posts.getJson,
            postForm: posts.postForm,
            desktopGetJson: desktopRead,
            desktopPostForm: (uri, fields) async {
              writes.add((uri, fields));
              return response;
            }),
        timezone: 'Asia/Shanghai',
        platform: 'Android',
        userAgent: 'client');
    final before = await noChange.readState(topic, expectedUid: '7');
    await expectLater(
        noChange.setFollowing(before, true),
        throwsA(failure(SuperTopicActionFailure.resultUnconfirmed,
            submitted: true)));
    expect(writes, hasLength(1));
  });
  test('check-in includes official runtime context and verifies signed state',
      () async {
    extend['is_followed'] = true;
    final result = await api.checkIn(await state());
    expect(result.state.checkedIn, true);
    expect(writes.single.$2, {
      'page_id': topic,
      'scene_id': 'pc_checkin',
      'timezone': 'Asia/Shanghai',
      'lang': 'zh-CN',
      'plat': 'Android',
      'ua': 'test-client'
    });
  });
  test('signed, unfollowed, restricted and unknown states cannot check in',
      () async {
    for (final metadata in [
      {'is_followed': true, 'is_checked': true},
      {'is_followed': false, 'is_checked': false},
      {'is_followed': true},
    ]) {
      extend = metadata;
      await expectLater(api.checkIn(await state()),
          throwsA(isA<SuperTopicActionException>()));
    }
    extend = {'is_followed': true, 'is_checked': false};
    page['items'] = [
      {
        'category': 'card',
        'data': {'card_type': 41}
      }
    ];
    await expectLater(
        api.checkIn(await state()), throwsA(isA<SuperTopicActionException>()));
    expect(writes, isEmpty);
  });
  test('publisher binds topic ID and independent profile sync and images',
      () async {
    extend['is_followed'] = true;
    response = {
      'ok': 1,
      'data': {
        'idstr': '123',
        'user': {'idstr': '7'}
      }
    };
    final result = await api.publish(await state(), ' hello ',
        photos: [File('/unused/a.jpg'), File('/unused/b.jpg')],
        syncToProfile: false);
    expect(result.postId, '123');
    expect(writes.single.$1.path, '/ajax/statuses/update');
    expect(writes.single.$2, {
      'content': 'hello',
      'topic_id': '1022:$topic',
      'sync_mblog': '0',
      'visible': '0',
      'pic_id': '[{"pid":"photo1"},{"pid":"photo2"}]',
      'share_id': '',
      'media': '',
      'vote': ''
    });
    expect(uploads, 2);
  });
  test('publisher accepts image-only content and explicit profile sync',
      () async {
    extend['is_followed'] = true;
    response = {
      'ok': 1,
      'data': {'id': 124}
    };
    await api.publish(await state(), '', photos: [File('/unused/a.jpg')]);
    expect(writes.single.$2['content'], '分享图片');
    expect(writes.single.$2['sync_mblog'], '1');
  });
  test('publish refuses empty, oversized image list and unavailable permission',
      () async {
    final before = await state();
    await expectLater(
        api.publish(before, 'hi'), throwsA(isA<SuperTopicActionException>()));
    extend['is_followed'] = true;
    final allowed = await state();
    await expectLater(
        api.publish(allowed, ''), throwsA(isA<SuperTopicActionException>()));
    await expectLater(
        api.publish(allowed, 'hi',
            photos: List.generate(10, (_) => File('/unused'))),
        throwsA(isA<SuperTopicActionException>()));
    expect(writes, isEmpty);
    expect(uploads, 0);
  });
  test('publisher does not claim success without actual returned post ID',
      () async {
    extend['is_followed'] = true;
    response = {'ok': 1};
    await expectLater(
        api.publish(await state(), 'hello'),
        throwsA(failure(SuperTopicActionFailure.resultUnconfirmed,
            submitted: true)));
    expect(writes, hasLength(1));
  });
  test('stale account, desktop account or generation cannot write', () async {
    var before = await state();
    generation++;
    await expectLater(api.setFollowing(before, true),
        throwsA(isA<SuperTopicActionException>()));
    before = await state();
    desktopGeneration++;
    await expectLater(api.setFollowing(before, true),
        throwsA(isA<SuperTopicActionException>()));
    desktopOwner = '8';
    await expectLater(state(), throwsA(isA<SuperTopicActionException>()));
    desktopOwner = '7';
    owner = '8';
    await expectLater(state(), throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('missing CSRF session rejects before desktop write', () async {
    final missing = SuperTopicActionsApi(
        postActions: PostActionsApi(
            getJson: (_) async => {
                  'ok': 1,
                  'data': {'uid': '7', 'login': true}
                },
            postForm: posts.postForm,
            desktopGetJson: desktopRead,
            desktopPostForm: posts.desktopPostForm),
        timezone: 'Asia/Shanghai',
        platform: 'Android',
        userAgent: 'client');
    await expectLater(missing.readState(topic, expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('wrong or malformed topic identity rejects before actions', () async {
    await expectLater(api.readState('100808guess', expectedUid: '7'),
        throwsA(failure(SuperTopicActionFailure.invalidTarget)));
    page['header'] = {
      'data': {'oid': '100808ffffffffffffffffffffffffffffffff', 'nick': 'Other'}
    };
    await expectLater(
        state(), throwsA(failure(SuperTopicActionFailure.unavailable)));
    expect(writes, isEmpty);
  });
  test('network ambiguity is reported once with submitted flag', () async {
    final failing = SuperTopicActionsApi(
        postActions: PostActionsApi(
            getJson: posts.getJson,
            postForm: posts.postForm,
            desktopGetJson: desktopRead,
            desktopPostForm: (uri, fields) async {
              writes.add((uri, fields));
              throw const SocketException('lost response');
            }),
        timezone: 'Asia/Shanghai',
        platform: 'Android',
        userAgent: 'client');
    final before = await failing.readState(topic, expectedUid: '7');
    await expectLater(
        failing.setFollowing(before, true),
        throwsA(failure(SuperTopicActionFailure.resultUnconfirmed,
            submitted: true)));
    expect(writes, hasLength(1));
  });
  test('missing or error follow label cannot grant write capability', () async {
    extend.remove('follow_btn_text');
    expect((await state()).canFollow, false);
    extend['follow_btn_text'] = '';
    expect((await state()).canFollow, false);
    expect(writes, isEmpty);
  });
  test('ordinary nested feed groups retain follow, check in and publish',
      () async {
    extend['is_followed'] = true;
    page['items'] = [
      {
        'category': 'group',
        'items': [
          {
            'category': 'group',
            'items': [
              {
                'category': 'feed',
                'data': {'idstr': '1', 'text': 'post'}
              }
            ]
          }
        ]
      }
    ];
    final value = await state();
    expect(value.canFollow, true);
    expect(value.canCheckIn, true);
    expect(value.canPublish, true);
    expect(writes, isEmpty);
  });
  test('grouped and unavailable pages grant no publication capabilities',
      () async {
    extend['is_followed'] = true;
    page['items'] = [
      {'category': 'group', 'items': []}
    ];
    final grouped = await state();
    expect(grouped.canFollow, false);
    expect(grouped.canCheckIn, false);
    expect(grouped.canPublish, false);
    page['header'] = {
      'type': 'sgPageUnavailable',
      'data': {'oid': topic, 'nick': 'No access'}
    };
    await expectLater(
        state(), throwsA(failure(SuperTopicActionFailure.unavailable)));
    expect(writes, isEmpty);
  });
  test('session generation changing inside upload blocks submission', () async {
    extend['is_followed'] = true;
    final changing = SuperTopicActionsApi(
        postActions: PostActionsApi(
            generation: () => generation,
            desktopGeneration: () => desktopGeneration,
            getJson: posts.getJson,
            postForm: posts.postForm,
            desktopGetJson: desktopRead,
            desktopPostForm: posts.desktopPostForm,
            uploadPostPhoto: (_, token) async {
              desktopGeneration++;
              return {'ok': 1, 'pic_id': 'photo'};
            }),
        timezone: 'Asia/Shanghai',
        platform: 'Android',
        userAgent: 'client');
    final before = await changing.readState(topic, expectedUid: '7');
    await expectLater(
        changing.publish(before, 'hello', photos: [File('/unused')]),
        throwsA(
            failure(SuperTopicActionFailure.sessionChanged, submitted: false)));
    expect(writes, isEmpty);
  });
  test('changed generation after submit does not return fresh apparent success',
      () async {
    final changing = SuperTopicActionsApi(
        postActions: PostActionsApi(
            generation: () => generation,
            desktopGeneration: () => desktopGeneration,
            getJson: posts.getJson,
            postForm: posts.postForm,
            desktopGetJson: desktopRead,
            desktopPostForm: (uri, fields) async {
              writes.add((uri, fields));
              desktopGeneration++;
              return {'code': 100000, 'follow_btn_text': '已关注'};
            }),
        timezone: 'Asia/Shanghai',
        platform: 'Android',
        userAgent: 'client');
    final before = await changing.readState(topic, expectedUid: '7');
    await expectLater(
        changing.setFollowing(before, true),
        throwsA(
            failure(SuperTopicActionFailure.sessionChanged, submitted: true)));
    expect(writes, hasLength(1));
  });
  test('a server-declared rejection is distinct from an ambiguous write result',
      () async {
    response = {'code': 100003, 'msg': '<b>请先登录</b>'};
    await expectLater(
        api.setFollowing(await state(), true),
        throwsA(failure(SuperTopicActionFailure.permissionDenied,
            submitted: true)));
    expect(writes, hasLength(1));
  });
}
