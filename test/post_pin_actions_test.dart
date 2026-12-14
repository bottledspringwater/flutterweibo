import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';

void main() {
  late PostActionsApi api;
  late Set<String> pins;
  late List<(Uri, Map<String, String>)> writes;
  var mobileOwner = '7', desktopOwner = '7', author = '7';
  var mobileGen = 0, desktopGen = 0, visibility = 0;
  var apply = true, acknowledge = true, failReadback = false, replace = true;
  var malformedProfile = false, foreignRow = false, includeTarget = true;
  Completer<void>? dispatch, resume;
  Map<String, dynamic> raw(String id) => {
        'idstr': id,
        'text_raw': '正文$id',
        'user': {'idstr': id == '123' ? author : '7', 'screen_name': '作者'},
        'visible': {'type': id == '123' ? visibility : 0},
        'pic_ids': [],
      };
  setUp(() {
    pins = {'999'};
    writes = [];
    mobileOwner = desktopOwner = author = '7';
    mobileGen = desktopGen = visibility = 0;
    apply = acknowledge = replace = includeTarget = true;
    failReadback = malformedProfile = foreignRow = false;
    dispatch = resume = null;
    api = PostActionsApi(
      generation: () => mobileGen,
      desktopGeneration: () => desktopGen,
      getJson: (uri) async => {
        'ok': 1,
        'data': uri.path == '/api/config'
            ? {'uid': mobileOwner, 'login': true, 'st': 'synthetic'}
            : raw('123')
      },
      postForm: (_, __) async => throw StateError('Wrong mobile write'),
      desktopGetJson: (uri) async {
        if (uri.path == '/ajax/statuses/config')
          return {'ok': 1, 'data': desktopOwner};
        if (failReadback && writes.isNotEmpty)
          throw const FormatException('read failed');
        if (uri.path == '/ajax/statuses/show') return raw('123');
        expect(uri.path, '/ajax/statuses/mymblog');
        expect(uri.queryParameters, {'uid': '7', 'page': '1', 'feature': '0'});
        if (malformedProfile)
          return {
            'ok': 1,
            'data': {'list': false}
          };
        final ids = {...pins, '888', if (includeTarget) '123'};
        return {
          'ok': 1,
          'data': {
            'list': [
              for (final id in ids)
                {
                  ...raw(id),
                  'isTop': pins.contains(id),
                  if (foreignRow) 'user': {'idstr': '8'},
                }
            ]
          }
        };
      },
      guardedDesktopPost: (uri, fields, check) async {
        dispatch?.complete();
        await resume?.future;
        check();
        writes.add((uri, Map.of(fields)));
        if (apply) {
          if (uri.path.endsWith('/setTopStatus')) {
            if (replace) pins.clear();
            pins.add(fields['mid']!);
          } else if (uri.path.endsWith('/cancelTopStatus')) {
            pins.remove(fields['mid']);
          } else {
            fail('Wrong pin endpoint');
          }
        }
        return acknowledge ? {'ok': 1, 'result': 1} : {'ok': 1};
      },
      desktopPostForm: (_, __) async =>
          throw StateError('Must use guarded dispatch'),
    );
  });

  test('pin uses official endpoint, verifies profile and clears replaced pin',
      () async {
    final result = await api.setPinned('123', true, expectedUid: '7');
    expect(writes.single.$1,
        Uri.https('weibo.com', '/ajax/statuses/setTopStatus'));
    expect(writes.single.$2, {'mid': '123'});
    expect(result.post.pinned, true);
    expect(result.post.pinnedObservedAt, result.observedAt);
    expect(result.pins, {'123': true, '999': false});
  });
  test('unpin may cancel a historical nonpublic pin', () async {
    pins = {'123'};
    visibility = 1;
    final result = await api.setPinned('123', false, expectedUid: '7');
    expect(writes.single.$1.path, '/ajax/statuses/cancelTopStatus');
    expect(result.post.pinned, false);
  });
  test('already matching state is a verified no-op without another mutation',
      () async {
    pins = {'123'};
    final result = await api.setPinned('123', true, expectedUid: '7');
    expect(writes, isEmpty);
    expect(result.post.pinned, true);
  });
  test('old target outside first page can be pinned and unpinned', () async {
    includeTarget = false;
    expect(
        (await api.setPinned('123', true, expectedUid: '7')).post.pinned, true);
    expect((await api.setPinned('123', false, expectedUid: '7')).post.pinned,
        false);
    expect(writes, hasLength(2));
  });
  test('multiple surviving pins remain pinned', () async {
    replace = false;
    final result = await api.setPinned('123', true, expectedUid: '7');
    expect(result.pins['999'], isNot(false));
    expect(pins, {'123', '999'});
  });
  test('profile pin refresh is read-only and rejects unusable profiles',
      () async {
    expect(await api.readProfilePins('7'), {'999'});
    malformedProfile = true;
    await expectLater(api.readProfilePins('7'), throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  for (final scope in [1, 6, 9, 10]) {
    test('nonpublic scope$scope cannot create a new pin', () async {
      visibility = scope;
      await expectLater(api.setPinned('123', true, expectedUid: '7'),
          throwsA(isA<FeedException>()));
      expect(writes, isEmpty);
    });
  }
  test(
      'other author, mismatched desktop identity and malformed profile never write',
      () async {
    author = '8';
    await expectLater(api.setPinned('123', true, expectedUid: '7'),
        throwsA(isA<FeedException>()));
    author = '7';
    desktopOwner = '8';
    await expectLater(api.setPinned('123', true, expectedUid: '7'),
        throwsA(isA<FeedException>()));
    desktopOwner = '7';
    malformedProfile = true;
    await expectLater(api.setPinned('123', true, expectedUid: '7'),
        throwsA(isA<FeedException>()));
    malformedProfile = false;
    foreignRow = true;
    await expectLater(api.setPinned('123', true, expectedUid: '7'),
        throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
  test('unknown ack and mismatching or failed readback never confirm success',
      () async {
    acknowledge = false;
    await expectLater(api.setPinned('123', true, expectedUid: '7'),
        throwsA(isA<FeedException>()));
    acknowledge = true;
    apply = false;
    pins = {'999'};
    await expectLater(api.setPinned('123', true, expectedUid: '7'),
        throwsA(isA<FeedException>()));
    apply = true;
    writes.clear();
    failReadback = true;
    await expectLater(api.setPinned('123', true, expectedUid: '7'),
        throwsA(isA<FeedException>()));
  });
  test('delayed dispatch rechecks desktop generation and shares the write lock',
      () async {
    dispatch = Completer<void>();
    resume = Completer<void>();
    final pending = api.setPinned('123', true, expectedUid: '7');
    await dispatch!.future;
    await expectLater(api.setLiked('123', true), throwsA(isA<FeedException>()));
    desktopGen++;
    resume!.complete();
    await expectLater(pending, throwsA(isA<FeedException>()));
    expect(writes, isEmpty);
  });
}
