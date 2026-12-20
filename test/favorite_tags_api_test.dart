import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/session/weibo_site.dart';

void main() {
  test(
      'a mixed malformed favorite page is rejected rather than silently truncated',
      () async {
    final api = AccountLibraryApi(
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': 42}
            : {
                'ok': 1,
                'data': {
                  'status': [
                    {'idstr': '51', 'text_raw': '完整条目'},
                    {'idstr': '52'}
                  ]
                }
              });
    await expectLater(api.fetch(AccountLibraryTab.favorites, '42', null),
        throwsA(isA<FeedException>()));
  });
  test('unbounded deleted pages stop with a retryable error', () async {
    var reads = 0;
    final api = AccountLibraryApi(getJson: (uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      reads++;
      return {
        'ok': 1,
        'data': {
          'status': [
            {'deleted': 1, 'idstr': '51'}
          ]
        }
      };
    });
    final page = await api.fetch(AccountLibraryTab.favorites, '42', null);
    expect(page.posts, isEmpty);
    expect(page.next, isNotNull);
    expect(reads, 2);
  });
  test('deleted-only favorite pages do not hide later tagged posts', () async {
    final pages = <String>[];
    final api = AccountLibraryApi(getJson: (uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      final page = uri.queryParameters['page']!;
      pages.add(page);
      return {
        'ok': 1,
        'total_page': 2,
        'data': {
          'status': page == '1'
              ? [
                  {'deleted': 1, 'idstr': '51'}
                ]
              : [
                  {'idstr': '52', 'text_raw': '仍可见的收藏'}
                ]
        }
      };
    });
    final result =
        await api.fetch(AccountLibraryTab.favorites, '42', null, tagId: '5');
    expect(result.posts.single.text, '仍可见的收藏');
    expect(pages, ['1', '2']);
    expect(result.next, isNull);
  });
  test(
      'tag directory follows official top-level shape and cumulative pagination',
      () async {
    final requests = <Uri>[];
    final api = AccountLibraryApi(getJson: (uri) async {
      requests.add(uri);
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '42'};
      return {
        'ok': 1,
        'tags': [
          {
            'id': uri.queryParameters['page'] == '1' ? 5 : 6,
            'tag': '资料',
            'count': 2
          }
        ],
        'total_number': 2,
        'fav_total_num': 8,
        'unclassified_num': 4
      };
    });
    final first = await api.fetchTags('42', null);
    expect(first.tags.single.id, '5');
    expect(first.tags.single.name, '资料');
    expect(first.tags.single.count, 2);
    expect(first.favoritesCount, 8);
    expect(first.untaggedCount, 4);
    expect(requests.last.queryParameters, {'page': '1', 'is_show_total': '1'});
    expect(isWeiboApiUri(requests.last, site: WeiboSite.desktop), true);
    final second = await api.fetchTags('42', first.next);
    expect(second.tags.single.id, '6');
    expect(second.next, isNull);
    expect(requests.last.queryParameters, {'page': '2', 'is_show_total': '1'});
  });
  test('empty tag directory retains favorite and untagged totals', () async {
    final api = AccountLibraryApi(
        getJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': 42}
            : {
                'ok': 1,
                'tags': [],
                'total_number': 0,
                'fav_total_num': 11,
                'unclassified_num': 11
              });
    final page = await api.fetchTags('42', null);
    expect(page.tags, isEmpty);
    expect(page.next, isNull);
    expect(page.untaggedCount, 11);
  });
  for (final tid in ['-1', '5']) {
    test(
        'tag $tid is retained across favorite pages and stops at filtered total',
        () async {
      final requests = <Uri>[];
      final api = AccountLibraryApi(getJson: (uri) async {
        requests.add(uri);
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
        final p = uri.queryParameters['page'];
        return {
          'ok': 1,
          'count': 1,
          'total_page': 2,
          'data': {
            'total_number': 2,
            'status': [
              {'idstr': p == '1' ? '101' : '102', 'text_raw': '收藏正文'}
            ]
          }
        };
      });
      final first =
          await api.fetch(AccountLibraryTab.favorites, '42', null, tagId: tid);
      final second = await api
          .fetch(AccountLibraryTab.favorites, '42', first.next, tagId: tid);
      expect(first.posts.single.id, '101');
      expect(second.posts.single.id, '102');
      expect(second.next, isNull);
      expect(requests.last.path, '/ajax/favorites/all_fav');
      expect(requests.last.queryParameters,
          {'page': '2', 'with_total': 'true', 'tid': tid});
      final before = requests.length;
      await expectLater(
          api.fetch(AccountLibraryTab.favorites, '43', first.next, tagId: tid),
          throwsA(isA<FeedException>()));
      await expectLater(
          api.fetch(AccountLibraryTab.favorites, '42', first.next, tagId: '6'),
          throwsA(isA<FeedException>()));
      await expectLater(api.fetch(AccountLibraryTab.likes, '42', first.next),
          throwsA(isA<FeedException>()));
      expect(requests.length, before);
    });
  }
  test('tag and list reads reject account mismatch and session changes',
      () async {
    var gen = 0, owner = 99;
    final api = AccountLibraryApi(
        generation: () => gen,
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/config')
            return {'ok': 1, 'data': owner};
          gen++;
          return {
            'ok': 1,
            'tags': [],
            'total_number': 0,
            'data': {'status': []}
          };
        });
    await expectLater(
        api.fetchTags('42', null),
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'needsSession', true)));
    owner = 42;
    await expectLater(api.fetchTags('42', null), throwsA(isA<FeedException>()));
    await expectLater(api.fetch(AccountLibraryTab.favorites, '42', null),
        throwsA(isA<FeedException>()));
  });
  test('malformed directory never becomes an empty successful catalog',
      () async {
    final invalid = <Map<String, dynamic>>[
      {'ok': 1, 'tags': false, 'total_number': 0},
      {'ok': 1, 'tags': [], 'total_number': 1},
      {
        'ok': 1,
        'tags': [
          {'id': -1, 'tag': 'reserved'}
        ],
        'total_number': 1
      },
      {
        'ok': 1,
        'tags': [
          {'id': 5, 'tag': ''}
        ],
        'total_number': 1
      },
      {
        'ok': 1,
        'tags': [
          {'id': 5, 'tag': 'A'},
          {'id': 5, 'tag': 'B'}
        ],
        'total_number': 2
      },
      {
        'ok': 1,
        'tags': [
          {'id': 5, 'tag': 'A', 'count': -1}
        ],
        'total_number': 1
      },
    ];
    for (final data in invalid) {
      final api = AccountLibraryApi(
          getJson: (uri) async => uri.path == '/ajax/statuses/config'
              ? {'ok': 1, 'data': 42}
              : data);
      await expectLater(
          api.fetchTags('42', null), throwsA(isA<FeedException>()));
    }
  });
}
