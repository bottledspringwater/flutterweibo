import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/settings/official_blocking.dart';

void main() {
  const initialOwner = ('7', 1, 2);
  var owner = initialOwner;
  late OfficialBlockingSettings settings;
  var pageRequests = <String>[];
  var writes = <(String, Map<String, String>)>[];
  var fail = false;
  Map<String, dynamic> response = {};
  Future<Map<String, dynamic>> getJson(Uri uri) async {
    if (uri.host == 'm.weibo.cn') {
      return {
        'ok': 1,
        'data': {'uid': owner.$1, 'login': true}
      };
    }
    if (uri.path == '/ajax/statuses/config') {
      return {'ok': 1, 'data': owner.$1};
    }
    pageRequests.add(uri.toString());
    if (fail) throw StateError('network failure');
    return response;
  }

  setUp(() {
    owner = initialOwner;
    pageRequests = [];
    writes = [];
    fail = false;
    response = {'ok': 1, 'card_group': [], 'next_cursor': 0};
    settings = OfficialBlockingSettings(
      owner: () => owner,
      getJson: getJson,
      postForm: (uri, body) async {
        writes.add((uri.path, body));
        return {'ok': 1};
      },
    );
  });
  tearDown(() => settings.dispose());

  test('keyword directory keeps official scope without inventing an expiry',
      () async {
    response = {
      'ok': 1,
      'card_group': [
        {'title_sub': '示例词', 'desc': '微博、互动', 'future_field': 30}
      ],
      'next_cursor': 0,
    };
    await settings.load(OfficialBlockingKind.keywords, refresh: true);
    final state = settings.state(OfficialBlockingKind.keywords);
    expect(state.entries.single.id, '示例词');
    expect(state.entries.single.description, '微博、互动');
    expect(state.entries.single.raw['future_field'], 30);
    expect(state.hasMore, isFalse);
    expect(
        pageRequests.single, 'https://weibo.com/ajax/setting/getFilteredWords');
  });

  test('failed continuation keeps rows and retry uses the same page', () async {
    response = {
      'ok': 1,
      'card_group': [
        {'mid': '12', 'desc1': 'unavailable'}
      ],
      'next_cursor': 2
    };
    await settings.load(OfficialBlockingKind.posts, refresh: true);
    fail = true;
    await settings.load(OfficialBlockingKind.posts);
    expect(settings.state(OfficialBlockingKind.posts).entries.single.id, '12');
    expect(settings.state(OfficialBlockingKind.posts).error, isNotNull);
    fail = false;
    response = {
      'ok': 1,
      'card_group': [
        {'mid': '13'}
      ],
      'next_cursor': 0
    };
    await settings.retry(OfficialBlockingKind.posts);
    expect(settings.state(OfficialBlockingKind.posts).entries.map((e) => e.id),
        ['12', '13']);
    expect(pageRequests.map((s) => Uri.parse(s).queryParameters['page']),
        ['1', '2', '2']);
  });

  test('repeated cursor and repeated rows both stop continuation', () async {
    response = {
      'ok': 1,
      'card_group': [
        {'mid': '12'}
      ],
      'next_cursor': 2
    };
    await settings.load(OfficialBlockingKind.posts, refresh: true);
    response = {
      'ok': 1,
      'card_group': [
        {'mid': '13'}
      ],
      'next_cursor': 2
    };
    await settings.load(OfficialBlockingKind.posts);
    expect(settings.state(OfficialBlockingKind.posts).hasMore, isFalse);
    await settings.load(OfficialBlockingKind.posts);
    expect(pageRequests.length, 2);
    await settings.load(OfficialBlockingKind.posts, refresh: true);
    response = {
      'ok': 1,
      'card_group': [
        {'mid': '13'}
      ],
      'next_cursor': 3
    };
    await settings.load(OfficialBlockingKind.posts);
    expect(settings.state(OfficialBlockingKind.posts).hasMore, isFalse);
  });

  test('empty and malformed responses never claim another page', () async {
    response = {'ok': 1, 'card_group': [], 'next_cursor': 2};
    await settings.load(OfficialBlockingKind.posts, refresh: true);
    expect(settings.state(OfficialBlockingKind.posts).hasMore, isFalse);
    response = {
      'ok': 1,
      'card_group': [
        {'title_sub': 'missing mid'}
      ],
      'next_cursor': 0
    };
    await settings.load(OfficialBlockingKind.posts, refresh: true);
    expect(settings.state(OfficialBlockingKind.posts).error, isNotNull);
  });

  test('account switch hides old directory and rejects stale removal',
      () async {
    response = {
      'ok': 1,
      'card_group': [
        {'mid': '12'}
      ],
      'next_cursor': 0
    };
    await settings.load(OfficialBlockingKind.posts, refresh: true);
    final entry = settings.state(OfficialBlockingKind.posts).entries.single;
    owner = ('8', 2, 3);
    expect(settings.state(OfficialBlockingKind.posts).entries, isEmpty);
    await expectLater(
        settings.remove(OfficialBlockingKind.posts, entry), throwsStateError);
    expect(writes, isEmpty);
  });

  test('account switch during a read discards its result', () async {
    final pending = Completer<Map<String, dynamic>>();
    final other = OfficialBlockingSettings(
        owner: () => owner,
        getJson: (uri) async {
          if (uri.path.contains('getFiltered')) return pending.future;
          return getJson(uri);
        });
    addTearDown(other.dispose);
    final load = other.load(OfficialBlockingKind.posts, refresh: true);
    await Future<void>.delayed(Duration.zero);
    owner = ('8', 2, 3);
    pending.complete({
      'ok': 1,
      'card_group': [
        {'mid': '12'}
      ],
      'next_cursor': 0
    });
    await load;
    expect(other.state(OfficialBlockingKind.posts).entries, isEmpty);
  });

  test('desktop account mismatch never reads or writes the directory',
      () async {
    final other = OfficialBlockingSettings(
      owner: () => owner,
      getJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') {
          return {'ok': 1, 'data': '8'};
        }
        return getJson(uri);
      },
    );
    addTearDown(other.dispose);
    await other.load(OfficialBlockingKind.posts, refresh: true);
    expect(other.state(OfficialBlockingKind.posts).error, isNotNull);
    expect(pageRequests, isEmpty);
    expect(writes, isEmpty);
  });

  test('guarded transport catches account changes during token lookup',
      () async {
    response = {
      'ok': 1,
      'card_group': [
        {'mid': '12'}
      ],
      'next_cursor': 0
    };
    var dispatched = false;
    final other = OfficialBlockingSettings(
      owner: () => owner,
      getJson: getJson,
      guardedPostForm: (uri, body, check) async {
        owner = ('8', 2, 3);
        check();
        dispatched = true;
        return {'ok': 1};
      },
    );
    addTearDown(other.dispose);
    await other.load(OfficialBlockingKind.posts, refresh: true);
    final entry = other.state(OfficialBlockingKind.posts).entries.single;
    await expectLater(
        other.remove(OfficialBlockingKind.posts, entry), throwsStateError);
    expect(dispatched, isFalse);
    expect(other.state(OfficialBlockingKind.posts).entries, isEmpty);
  });

  test(
      'unsupported keyword continuation does not silently truncate the directory',
      () async {
    response = {
      'ok': 1,
      'card_group': [
        {'title_sub': '示例词'}
      ],
      'next_cursor': 2
    };
    await settings.load(OfficialBlockingKind.keywords, refresh: true);
    expect(settings.state(OfficialBlockingKind.keywords).error, isNotNull);
    expect(settings.state(OfficialBlockingKind.keywords).entries, isEmpty);
    expect(pageRequests.length, 1);
  });

  test('successful removal rechecks page one instead of deleting local rules',
      () async {
    response = {
      'ok': 1,
      'card_group': [
        {'title_sub': '示例词', 'desc': '互动'}
      ],
      'next_cursor': 0
    };
    await settings.load(OfficialBlockingKind.keywords, refresh: true);
    final entry = settings.state(OfficialBlockingKind.keywords).entries.single;
    response = {'ok': 1, 'card_group': [], 'next_cursor': 0};
    await settings.remove(OfficialBlockingKind.keywords, entry);
    expect(writes.single.$1, '/ajax/setting/deleteFilteredWords');
    expect(writes.single.$2, {'value': '示例词'});
    expect(settings.state(OfficialBlockingKind.keywords).entries, isEmpty);
    expect(pageRequests.length, 2);
  });

  test('keyword creation preserves each selected official range then rereads',
      () async {
    Map<String, dynamic>? jsonBody;
    final other = OfficialBlockingSettings(
      owner: () => owner,
      getJson: getJson,
      postJson: (uri, body) async {
        expect(uri.path, '/ajax/setting/updateBlockWords');
        jsonBody = body;
        response = {
          'ok': 1,
          'card_group': [
            {'title_sub': '示例词', 'desc': '互动'}
          ],
          'next_cursor': 0
        };
        return {'ok': 1};
      },
    );
    addTearDown(other.dispose);
    await other.addKeyword(' 示例词 ',
        statuses: false, interactions: true, expectedOwner: owner);
    expect(jsonBody, {'value': '示例词', 'status': 0, 'comment': 1});
    expect(jsonBody!['status'], isA<int>());
    expect(jsonBody!['comment'], isA<int>());
    expect(
        other.state(OfficialBlockingKind.keywords).entries.single.description,
        '互动');
  });

  test('keyword JSON guard rejects account changes after token lookup',
      () async {
    var dispatched = false;
    final other = OfficialBlockingSettings(
      owner: () => owner,
      getJson: getJson,
      guardedPostJson: (uri, body, check) async {
        owner = ('8', 2, 3);
        check();
        dispatched = true;
        return {'ok': 1};
      },
    );
    addTearDown(other.dispose);
    await expectLater(
        other.addKeyword('hello',
            statuses: true, interactions: false, expectedOwner: owner),
        throwsStateError);
    expect(dispatched, isFalse);
  });

  test(
      'page two target still present cannot be confirmed from page one absence',
      () async {
    final reads = <int>[];
    final other = OfficialBlockingSettings(
      owner: () => owner,
      getJson: (uri) async {
        if (!uri.path.contains('getFiltered')) return getJson(uri);
        final page = int.parse(uri.queryParameters['page']!);
        reads.add(page);
        return {
          'ok': 1,
          'card_group': [
            {'mid': page == 1 ? '11' : '12'}
          ],
          'next_cursor': page == 1 ? 2 : 0
        };
      },
      postForm: (_, __) async => {'ok': 1},
    );
    addTearDown(other.dispose);
    await other.load(OfficialBlockingKind.posts, refresh: true);
    await other.load(OfficialBlockingKind.posts);
    final target = other.state(OfficialBlockingKind.posts).entries.last;
    await expectLater(
        other.remove(OfficialBlockingKind.posts, target), throwsStateError);
    expect(reads, [1, 2, 1, 2]);
    expect(other.state(OfficialBlockingKind.posts).entries.map((e) => e.id),
        ['11', '12']);
  });

  test('confirmed removal retains all reread pages and stable next page',
      () async {
    var removed = false;
    final other = OfficialBlockingSettings(
      owner: () => owner,
      getJson: (uri) async {
        if (!uri.path.contains('getFiltered')) return getJson(uri);
        final page = int.parse(uri.queryParameters['page']!);
        return {
          'ok': 1,
          'card_group': [
            {
              'mid': page == 1
                  ? '11'
                  : removed
                      ? '13'
                      : '12'
            },
          ],
          'next_cursor': page == 1 ? 2 : 0
        };
      },
      postForm: (_, __) async {
        removed = true;
        return {'ok': 1};
      },
    );
    addTearDown(other.dispose);
    await other.load(OfficialBlockingKind.posts, refresh: true);
    await other.load(OfficialBlockingKind.posts);
    await other.remove(OfficialBlockingKind.posts,
        other.state(OfficialBlockingKind.posts).entries.last);
    final state = other.state(OfficialBlockingKind.posts);
    expect(state.entries.map((e) => e.id), ['11', '13']);
    expect(state.page, 3);
    expect(state.hasMore, isFalse);
  });

  test('incomplete deletion readback preserves the known snapshot', () async {
    var removed = false;
    final other = OfficialBlockingSettings(
      owner: () => owner,
      getJson: (uri) async {
        if (!uri.path.contains('getFiltered')) return getJson(uri);
        return {
          'ok': 1,
          'card_group': [
            {'mid': removed ? '11' : '12'}
          ],
          'next_cursor': 2
        };
      },
      postForm: (_, __) async {
        removed = true;
        return {'ok': 1};
      },
    );
    addTearDown(other.dispose);
    await other.load(OfficialBlockingKind.posts, refresh: true);
    final entry = other.state(OfficialBlockingKind.posts).entries.single;
    await expectLater(
        other.remove(OfficialBlockingKind.posts, entry), throwsStateError);
    expect(other.state(OfficialBlockingKind.posts).entries.single.id, '12');
  });

  test('invalid creation and stale dialog account never send a write',
      () async {
    await expectLater(
        settings.addKeyword('x',
            statuses: false, interactions: false, expectedOwner: owner),
        throwsFormatException);
    await expectLater(
        settings.addKeyword('12345678901',
            statuses: true, interactions: false, expectedOwner: owner),
        throwsFormatException);
    await expectLater(
        settings.blockPost('abc', expectedOwner: owner), throwsFormatException);
    final before = owner;
    owner = ('8', 2, 3);
    await expectLater(
        settings.blockPost('12', expectedOwner: before), throwsStateError);
    expect(writes, isEmpty);
    expect(pageRequests, isEmpty);
  });

  test(
      'post creation uses the homepage protocol and requires directory confirmation',
      () async {
    final other = OfficialBlockingSettings(
      owner: () => owner,
      getJson: getJson,
      postForm: (uri, body) async {
        writes.add((uri.path, body));
        response = {
          'ok': 1,
          'card_group': [
            {'mid': '12'}
          ],
          'next_cursor': 0
        };
        return {'ok': 1};
      },
    );
    addTearDown(other.dispose);
    await other.blockPost('12', expectedOwner: owner);
    expect(writes.single.$1, '/ajax/statuses/filterWeibo');
    expect(writes.single.$2, {'id': '12'});
    expect(other.state(OfficialBlockingKind.posts).entries.single.id, '12');
  });

  test('unconfirmed post removal retains entry and does not retry writes',
      () async {
    response = {
      'ok': 1,
      'card_group': [
        {'mid': '12'}
      ],
      'next_cursor': 0
    };
    await settings.load(OfficialBlockingKind.posts, refresh: true);
    final entry = settings.state(OfficialBlockingKind.posts).entries.single;
    await expectLater(
        settings.remove(OfficialBlockingKind.posts, entry), throwsStateError);
    expect(writes.single.$1, '/ajax/setting/deleteFilteredStatus');
    expect(writes.single.$2, {'status_id': '12'});
    expect(settings.state(OfficialBlockingKind.posts).entries.single.id, '12');
  });
}
