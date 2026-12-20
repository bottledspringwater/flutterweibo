import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';

void main() {
  for (final deleted in [true, false]) {
    test(
        'favorites retain the cursor after two ${deleted ? 'deleted' : 'empty'} pages',
        () async {
      final pages = <String>[];
      final api = AccountLibraryApi(getJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
        final page = uri.queryParameters['page']!;
        pages.add(page);
        return {
          'ok': 1,
          'total_page': 3,
          'data': {
            'status': [
              if (page == '3')
                {'idstr': '9', 'text': 'visible'}
              else if (deleted)
                {'deleted': 1}
            ]
          }
        };
      });
      final first = await api.fetch(AccountLibraryTab.favorites, '42', null);
      expect(pages, ['1', '2']);
      expect(first.posts, isEmpty);
      expect(first.next?.parameters['page'], '3');
      final more =
          await api.fetch(AccountLibraryTab.favorites, '42', first.next);
      expect(more.posts.single.id, '9');
      expect(more.next, isNull);
    });
  }
  test('favorites and my likes read distinct lists and paginate', () async {
    final requests = <Uri>[];
    final api = AccountLibraryApi(getJson: (uri) async {
      requests.add(uri);
      expect(isWeiboApiUri(uri, site: WeiboSite.desktop), isTrue);
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      if (uri.path == '/ajax/favorites/all_fav') {
        return {
          'ok': 1,
          'total_page': 1,
          'data': {
            'status': [
              {'idstr': '9', 'text': '收藏的微博'}
            ],
          },
        };
      }
      expect(uri.path, '/ajax/statuses/likelist');
      expect(uri.queryParameters['uid'], '42');
      return {
        'ok': 1,
        'data': {
          'list': uri.queryParameters['page'] == '1'
              ? [
                  {'idstr': '10', 'text_raw': '赞过的微博'}
                ]
              : [],
        },
      };
    });
    final favorites = await api.fetch(AccountLibraryTab.favorites, '42', null);
    expect(favorites.posts.single.id, '9');
    expect(favorites.next, isNull);
    final likes = await api.fetch(AccountLibraryTab.likes, '42', null);
    expect(likes.posts.single.id, '10');
    final end = await api.fetch(AccountLibraryTab.likes, '42', likes.next);
    expect(end.posts, isEmpty);
    expect(end.next, isNull);
    expect(requests.last.queryParameters['page'], '2');
  });

  test('a different desktop identity cannot read private lists', () async {
    final api = AccountLibraryApi(getJson: (uri) async {
      expect(uri.path, '/ajax/statuses/config');
      return {'ok': 1, 'data': 99};
    });
    await expectLater(
        api.fetch(AccountLibraryTab.favorites, '42', null),
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'needsSession', true)));
  });
}
