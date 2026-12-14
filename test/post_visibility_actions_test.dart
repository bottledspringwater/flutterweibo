import 'dart:io';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_visibility.dart';
import 'package:flutterweibo/feed/feed_data.dart';

Map<String, dynamic> status(int visibility,
        [Map<String, dynamic> flags = const {}]) =>
    {
      'idstr': '123',
      'user': {'idstr': '7', 'screen_name': '作者'},
      'text_raw': '原文',
      'visible': {'type': visibility, 'list_id': 0},
      ...flags,
    };

void main() {
  for (final (scope, expected) in [
    (
      0,
      [PostVisibility.followers, PostVisibility.friends, PostVisibility.onlyMe]
    ),
    (
      1,
      [
        PostVisibility.everyone,
        PostVisibility.followers,
        PostVisibility.friends
      ]
    ),
    (
      6,
      [PostVisibility.everyone, PostVisibility.followers, PostVisibility.onlyMe]
    ),
    (
      10,
      [PostVisibility.everyone, PostVisibility.friends, PostVisibility.onlyMe]
    ),
  ]) {
    test('visibility $scope offers official standard destinations only', () {
      expect(PostVisibilityPolicy.fromJson(status(scope)).targets, expected);
    });
  }
  for (final flags in [
    {'isTop': 1},
    {'is_top': true},
    {'in_audit': 1},
    {'showFastRepost': true},
    {
      'screen_name_suffix_new': [0, 1, 2, 3],
      'ori_mid': '99'
    },
    {
      'screen_name_suffix_new': [0, 1, 2, 3],
      'mblogtype': 512
    },
    {'is_paid': true},
    {
      'title': {'text': '置顶'}
    },
  ]) {
    test('restricted post $flags never offers scope changes', () {
      expect(PostVisibilityPolicy.fromJson(status(0, flags)).targets, isEmpty);
    });
  }
  for (final scope in [9, 5, 999]) {
    test('paid, group or unknown visibility $scope is not converted', () {
      expect(PostVisibilityPolicy.fromJson(status(scope)).targets, isEmpty);
    });
  }
  test('post-audit friends/followers only allow self, private allows none', () {
    for (final scope in [6, 10]) {
      expect(
          PostVisibilityPolicy.fromJson(status(scope, {'after_audit': 1}))
              .targets,
          [PostVisibility.onlyMe]);
    }
    expect(PostVisibilityPolicy.fromJson(status(1, {'after_audit': 1})).targets,
        isEmpty);
  });

  late PostActionsApi api;
  late Map<String, dynamic> current;
  Map<String, dynamic>? mobileOverride;
  Completer<void>? dispatchStarted, dispatchResume;
  late List<(Uri, Map<String, String>)> writes;
  var mobileOwner = '7', desktopOwner = '7';
  var mobileGeneration = 0, desktopGeneration = 0;
  var acknowledge = true, updateReadback = true, readbackFails = false;
  var verification = false;
  Future<Map<String, dynamic>> Function(Uri)? desktopRead;
  setUp(() {
    current = status(0);
    mobileOverride = null;
    dispatchStarted = dispatchResume = null;
    writes = [];
    mobileOwner = desktopOwner = '7';
    mobileGeneration = desktopGeneration = 0;
    acknowledge = updateReadback = true;
    readbackFails = verification = false;
    desktopRead = null;
    api = PostActionsApi(
        generation: () => mobileGeneration,
        desktopGeneration: () => desktopGeneration,
        guardedDesktopPost: (uri, fields, check) async {
          dispatchStarted?.complete();
          await dispatchResume?.future;
          check();
          return api.desktopPostForm!(uri, fields);
        },
        getJson: (uri) async => {
              'ok': 1,
              'data': uri.path == '/api/config'
                  ? {'uid': mobileOwner, 'login': true, 'st': 'fixture'}
                  : mobileOverride ?? current
            },
        postForm: (_, __) async => throw StateError('Wrong mobile write'),
        desktopGetJson: (uri) async {
          if (desktopRead != null) return desktopRead!(uri);
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': desktopOwner};
          expect(uri.path, '/ajax/statuses/show');
          expect(uri.queryParameters, {'id': '123'});
          if (readbackFails && writes.isNotEmpty)
            throw const FormatException('Readback failed');
          return current;
        },
        desktopPostForm: (uri, fields) async {
          writes.add((uri, Map.of(fields)));
          if (updateReadback) {
            final code = int.parse(fields['visible']!);
            current = status(code == 2 ? 6 : code);
          }
          return acknowledge
              ? {'ok': 1, 'data': current, if (verification) 'error': true}
              : {};
        });
  });
  for (final (target, sent, read) in [
    (PostVisibility.friends, '2', 6),
    (PostVisibility.followers, '10', 10),
    (PostVisibility.onlyMe, '1', 1),
    (PostVisibility.everyone, '0', 0),
  ]) {
    test('changing to $target submits dedicated mapping and verifies readback',
        () async {
      current = status(target == PostVisibility.everyone ? 6 : 0);
      final snapshot = await api.prepareVisibility('123', expectedUid: '7');
      final post = await api.changeVisibility(snapshot, target);
      expect(writes.single.$1.toString(),
          'https://weibo.com/ajax/statuses/modifyVisible');
      expect(writes.single.$2, {'ids': '123', 'visible': sent});
      expect(post.visibilityType, read);
    });
  }
  test('scope or restrictions changed during confirmation prevents any write',
      () async {
    final snapshot = await api.prepareVisibility('123', expectedUid: '7');
    current = status(0, {'isTop': 1});
    await expectLater(api.changeVisibility(snapshot, PostVisibility.friends),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('fresh desktop post must match both the requested id and owner',
      () async {
    for (final bad in [
      status(0)..['idstr'] = '456',
      status(0)..['user'] = {'idstr': '8'}
    ]) {
      current = bad;
      await expectLater(api.prepareVisibility('123', expectedUid: '7'),
          throwsA(isA<FeedException>()));
    }
    expect(writes, isEmpty);
  });
  test(
      'conflicting explicit mobile and desktop audiences cannot prepare a change',
      () async {
    mobileOverride = status(10);
    await expectLater(api.prepareVisibility('123', expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('missing desktop audience cannot silently inherit the mobile audience',
      () async {
    mobileOverride = status(0);
    current.remove('visible');
    await expectLater(api.prepareVisibility('123', expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test(
      'a contradictory mobile readback never confirms a desktop-only scope change',
      () async {
    mobileOverride = status(0);
    final snapshot = await api.prepareVisibility('123', expectedUid: '7');
    await expectLater(api.changeVisibility(snapshot, PostVisibility.followers),
        throwsA(isA<FeedException>()));
    expect(writes, hasLength(1));
  });
  for (final publish in [false, true]) {
    test(
        'mobile session change before guarded desktop dispatch aborts (publish=$publish)',
        () async {
      final snapshot = await api.prepareVisibility('123', expectedUid: '7');
      dispatchStarted = Completer<void>();
      dispatchResume = Completer<void>();
      final pending = publish
          ? api.publish('新微博',
              visibility: PostVisibility.followers, expectedUid: '7')
          : api.changeVisibility(snapshot, PostVisibility.followers);
      final checked = expectLater(pending, throwsA(isA<FeedException>()));
      await dispatchStarted!.future;
      mobileGeneration++;
      dispatchResume!.complete();
      await checked;
      expect(writes, isEmpty);
    });
  }
  test('desktop account mismatch or account change before submit cannot write',
      () async {
    desktopOwner = '8';
    await expectLater(api.prepareVisibility('123', expectedUid: '7'),
        throwsA(isA<FeedException>()));
    desktopOwner = '7';
    final snapshot = await api.prepareVisibility('123', expectedUid: '7');
    desktopGeneration++;
    await expectLater(api.changeVisibility(snapshot, PostVisibility.onlyMe),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('desktop changes while reading a snapshot reject it before any write',
      () async {
    desktopRead = (uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '7'};
      desktopGeneration++;
      return current;
    };
    await expectLater(api.prepareVisibility('123', expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  for (final mode in [
    'missingAck',
    'wrongReadback',
    'readbackFailure',
    'verification'
  ]) {
    test('$mode cannot report visibility success or retry the write', () async {
      final snapshot = await api.prepareVisibility('123', expectedUid: '7');
      acknowledge = mode != 'missingAck';
      updateReadback = mode != 'wrongReadback';
      readbackFails = mode == 'readbackFailure';
      verification = mode == 'verification';
      await expectLater(api.changeVisibility(snapshot, PostVisibility.friends),
          throwsA(isA<FeedException>()));
      expect(writes, hasLength(1));
    });
  }
  test(
      'followers publishing uses proven desktop protocol and reads actual scope',
      () async {
    await api.publish('新微博',
        visibility: PostVisibility.followers, expectedUid: '7');
    expect(writes.single.$1.path, '/ajax/statuses/update');
    expect(writes.single.$2, {
      'content': '新微博',
      'visible': '10',
      'pic_id': '',
      'share_id': '',
      'media': '',
      'vote': '',
    });
  });
  test('followers publish never falls back to public after desktop mismatch',
      () async {
    desktopOwner = '8';
    await expectLater(
        api.publish('新微博',
            visibility: PostVisibility.followers, expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('followers image posts preserve uploaded pid in the desktop photo array',
      () async {
    final directory = await Directory.systemTemp.createTemp('followers-photo-');
    addTearDown(() => directory.delete(recursive: true));
    final photo =
        await File('${directory.path}/photo.jpg').writeAsBytes([255, 216, 255]);
    final sent = <Map<String, String>>[];
    late final PostActionsApi actions;
    actions = PostActionsApi(
        guardedDesktopPost: (uri, fields, check) {
          check();
          return actions.desktopPostForm!(uri, fields);
        },
        getJson: (uri) async => {
              'ok': 1,
              'data': uri.path == '/api/config'
                  ? {'uid': '7', 'login': true, 'st': 'fixture'}
                  : uri.path == '/api/users/show'
                      ? {'idstr': '7', 'mbrank': 1, 'mbtype': 1}
                      : status(10)
            },
        postForm: (_, __) async => throw StateError('Wrong mobile write'),
        uploadPostPhoto: (_, __) async => {'ok': 1, 'pic_id': 'test_pid'},
        desktopGetJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '7'}
            : status(10),
        desktopPostForm: (_, fields) async {
          sent.add(fields);
          return {'ok': 1, 'data': status(10)};
        });
    await actions.publish('配文',
        photos: [photo],
        visibility: PostVisibility.followers,
        expectedUid: '7');
    expect(sent.single['pic_id'], '[{"pid":"test_pid"}]');
    expect(sent.single['content'], '配文');
    expect(sent.single['visible'], '10');
  });
  test(
      'verified audience updates retain full text and media while clearing old scope text',
      () {
    final original = WeiboPost.fromJson({
      ...status(6),
      'text_raw': '完整内容' * 100,
      'visible': {'type': 6, 'text': '仅好友圈可见'},
      'pics': [
        {
          'large': {'url': 'https://wx1.sinaimg.cn/large/fixture.jpg'},
          'url': 'https://wx1.sinaimg.cn/thumbnail/fixture.jpg'
        }
      ]
    });
    final updated =
        applyVerifiedVisibility(original, WeiboPost.fromJson(status(0)));
    expect(updated.text, original.text);
    expect(updated.images.map((v) => v.fullUrl),
        original.images.map((v) => v.fullUrl));
    expect(updated.visibilityType, 0);
    expect(updated.visibilityLabel, isNull);
  });
}
