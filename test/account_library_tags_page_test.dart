import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/account_library_page.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

Future<void> mount(
        WidgetTester tester, Future<Map<String, dynamic>> Function(Uri) get,
        {String uid = '42', String language = 'zh'}) =>
    tester.pumpWidget(MaterialApp(
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: AccountLibraryPage(
            uid: uid,
            api: AccountLibraryApi(getJson: get),
            detailApi: PostDetailApi(getJson: get),
            onLogin: () {})));
Map<String, dynamic> posts(String text, {bool more = false}) => {
      'ok': 1,
      'total_page': more ? 2 : 1,
      'data': {
        'status': [
          for (var i = 1; i <= 8; i++)
            {'idstr': '${text.hashCode.abs()}$i', 'text_raw': '$text $i'}
        ]
      }
    };

void main() {
  testWidgets(
      'standalone favorites uses top tab dropdown without duplicate filter bar',
      (tester) async {
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      if (uri.path == '/ajax/favorites/tags') {
        return {
          'ok': 1,
          'tags': [
            {'id': 5, 'tag': '资料', 'count': 8}
          ],
          'total_number': 1,
        };
      }
      return posts('内容');
    }

    await mount(tester, get);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('account-library-tag-filter')),
      findsNothing,
    );
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('收藏标签'), findsOneWidget);
    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('library-tab-AccountLibraryTab.favorites')),
        matching: find.text('资料'),
      ),
      findsOneWidget,
    );

    // Embedded profile mode retains its inline filter pill.
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Scaffold(
        body: AccountLibraryPage(
          uid: '42',
          embeddedTab: AccountLibraryTab.favorites,
          api: AccountLibraryApi(getJson: get),
          detailApi: PostDetailApi(getJson: get),
          onLogin: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final embeddedFilter =
        find.byKey(const ValueKey<String>('account-library-tag-filter'));
    expect(embeddedFilter, findsOneWidget);
    expect(
      find.descendant(of: embeddedFilter, matching: find.text('收藏')),
      findsOneWidget,
    );
    await tester.tap(embeddedFilter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: embeddedFilter, matching: find.text('资料')),
      findsOneWidget,
    );
  });

  testWidgets(
      'an explicit API replacement refreshes same-account private state',
      (tester) async {
    var text = '旧接口内容';
    Future<Map<String, dynamic>> get(Uri uri) async =>
        uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': 42}
            : posts(text);
    await mount(tester, get);
    await tester.pumpAndSettle();
    expect(find.text('旧接口内容 1'), findsOneWidget);
    text = '新接口内容';
    await mount(tester, get);
    await tester.pumpAndSettle();
    expect(find.text('新接口内容 1'), findsOneWidget);
    expect(find.text('旧接口内容 1'), findsNothing);
  });
  testWidgets('favorite picker opens from keyboard and the full tab hit area',
      (tester) async {
    Future<Map<String, dynamic>> get(Uri uri) async =>
        uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': 42}
            : uri.path == '/ajax/favorites/tags'
                ? {'ok': 1, 'tags': [], 'total_number': 0}
                : {
                    'ok': 1,
                    'data': {'status': []}
                  };
    await mount(tester, get);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('收藏标签'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('favorite-tag-0')));
    await tester.pumpAndSettle();
    final rect = tester.getRect(
        find.byKey(const ValueKey('library-tab-AccountLibraryTab.favorites')));
    await tester.tapAt(Offset(rect.center.dx, rect.top + 2));
    await tester.pumpAndSettle();
    expect(find.text('收藏标签'), findsOneWidget);
  });
  testWidgets('tag selection keeps favorite and likes scopes separate',
      (tester) async {
    final requests = <Uri>[];
    Future<Map<String, dynamic>> get(Uri uri) async {
      requests.add(uri);
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      if (uri.path == '/ajax/favorites/tags')
        return {
          'ok': 1,
          'tags': [
            {'id': 5, 'tag': '资料', 'count': 16}
          ],
          'total_number': 1,
          'fav_total_num': 16,
          'unclassified_num': 0
        };
      if (uri.path == '/ajax/statuses/likelist')
        return {
          'ok': 1,
          'total_page': 1,
          'data': {
            'list': [
              {'idstr': '999', 'text': '点赞内容'}
            ]
          }
        };
      return posts(uri.queryParameters['tid'] == '5' ? '标签内容' : '全部内容');
    }

    await mount(tester, get);
    await tester.pumpAndSettle();
    expect(find.text('全部内容 1'), findsOneWidget);
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('收藏标签'), findsOneWidget);
    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    expect(find.text('标签内容 1'), findsOneWidget);
    expect(find.text('全部内容 1'), findsNothing);
    await tester.tap(find.text('我的点赞'));
    await tester.pumpAndSettle();
    expect(find.text('点赞内容'), findsOneWidget);
    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    expect(find.text('收藏标签'), findsNothing);
    expect(find.text('标签内容 1'), findsOneWidget);
    expect(
        requests.where((r) =>
            r.path == '/ajax/favorites/all_fav' &&
            r.queryParameters['tid'] == '5'),
        hasLength(1));
  });
  testWidgets('a slow old tag does not replace selected untagged content',
      (tester) async {
    final slow = Completer<Map<String, dynamic>>();
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      if (uri.path == '/ajax/favorites/tags')
        return {
          'ok': 1,
          'tags': [
            {'id': 5, 'tag': '慢标签'}
          ],
          'total_number': 1
        };
      if (uri.queryParameters['tid'] == '5') return slow.future;
      return posts(uri.queryParameters['tid'] == '-1' ? '未分类内容' : '全部内容');
    }

    await mount(tester, get);
    await tester.pumpAndSettle();
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('慢标签'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('慢标签'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('未加标签'));
    await tester.pumpAndSettle();
    slow.complete(posts('旧标签内容'));
    await tester.pumpAndSettle();
    expect(find.text('未分类内容 1'), findsOneWidget);
    expect(find.text('旧标签内容 1'), findsNothing);
  });
  testWidgets('tag directory failures allow retry and English system items',
      (tester) async {
    var failed = true;
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      if (uri.path == '/ajax/favorites/tags') {
        if (failed) throw StateError('offline');
        return {
          'ok': 1,
          'tags': [
            {'id': 5, 'tag': 'Research'}
          ],
          'total_number': 1
        };
      }
      return posts('Body');
    }

    await mount(tester, get, language: 'en');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bookmark'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('favorite-tag-0')),
            matching: find.text('All bookmarks')),
        findsOneWidget);
    expect(find.text('Untagged'), findsOneWidget);
    expect(find.text("Couldn't load tags"), findsOneWidget);
    failed = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Research'), findsOneWidget);
  });
  testWidgets(
      'short directory and tagged feed automatically fetch their next pages',
      (tester) async {
    final catalogPages = <String>[], feedPages = <String>[];
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      final p = uri.queryParameters['page']!;
      if (uri.path == '/ajax/favorites/tags') {
        catalogPages.add(p);
        return {
          'ok': 1,
          'tags': [
            {'id': p == '1' ? 5 : 6, 'tag': p == '1' ? '资料' : '旅行'}
          ],
          'total_number': 2
        };
      }
      if (uri.queryParameters['tid'] == '5') {
        feedPages.add(p);
        return {
          'ok': 1,
          'total_page': 2,
          'data': {
            'status': [
              {'idstr': p == '1' ? '51' : '52', 'text_raw': '资料第$p页'}
            ]
          }
        };
      }
      return posts('全部内容');
    }

    await mount(tester, get);
    await tester.pumpAndSettle();
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(catalogPages, ['1', '2']);
    expect(find.text('旅行'), findsOneWidget);
    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    expect(feedPages, ['1', '2']);
    expect(find.text('资料第2页'), findsOneWidget);
  });
  testWidgets('switching favorite scopes restores their own scroll position',
      (tester) async {
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      if (uri.path == '/ajax/favorites/tags')
        return {
          'ok': 1,
          'tags': [
            {'id': 5, 'tag': '资料'}
          ],
          'total_number': 1
        };
      return posts(uri.queryParameters['tid'] == '5' ? '标签内容' : '全部内容');
    }

    await mount(tester, get);
    await tester.pumpAndSettle();
    await tester.drag(
        find.byType(CustomScrollView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    final before = tester
        .widget<FeedList>(find.byType(FeedList).first)
        .scrollController!
        .offset;
    expect(before, greaterThan(200));
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FeedList>(find.byType(FeedList).first)
            .scrollController!
            .offset,
        0);
    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('favorite-tag-0')));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FeedList>(find.byType(FeedList).first)
            .scrollController!
            .offset,
        closeTo(before, 1));
  });
  testWidgets(
      'changing account dismisses its open private directory and late reply',
      (tester) async {
    var owner = '42';
    final lateTags = Completer<Map<String, dynamic>>();
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': owner};
      if (uri.path == '/ajax/favorites/tags') return lateTags.future;
      return posts('账号$owner');
    }

    await mount(tester, get);
    await tester.pumpAndSettle();
    await tester.tap(find.text('收藏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    owner = '43';
    await mount(tester, get, uid: '43');
    await tester.pumpAndSettle();
    lateTags.complete({
      'ok': 1,
      'tags': [
        {'id': 5, 'tag': '旧账号私有标签'}
      ],
      'total_number': 1
    });
    await tester.pumpAndSettle();
    expect(find.text('收藏标签'), findsNothing);
    expect(find.text('旧账号私有标签'), findsNothing);
    expect(find.text('账号43 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('small screen retains long tag selection with large text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const name = '一个很长的收藏标签名称用于检查窄屏';
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      if (uri.path == '/ajax/favorites/tags')
        return {
          'ok': 1,
          'tags': [
            {'id': 5, 'tag': name, 'count': 9999}
          ],
          'total_number': 1
        };
      return posts('内容');
    }

    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!),
        home: AccountLibraryPage(
            uid: '42',
            api: AccountLibraryApi(getJson: get),
            detailApi: PostDetailApi(getJson: get),
            onLogin: () {})));
    await tester.pumpAndSettle();
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    expect(find.text(name), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'directory refresh updates a renamed selection and removes a deleted scope',
      (tester) async {
    var name = '旧标签', removed = false;
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': 42};
      if (uri.path == '/ajax/favorites/tags')
        return {
          'ok': 1,
          'tags': [
            if (!removed) {'id': 5, 'tag': name}
          ],
          'total_number': removed ? 0 : 1
        };
      return posts(uri.queryParameters['tid'] == '5' ? '标签内容' : '全部内容');
    }

    await mount(tester, get);
    await tester.pumpAndSettle();
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('旧标签'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('旧标签'));
    await tester.pumpAndSettle();
    name = '新标签';
    await tester.tap(find.byTooltip('刷新'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('favorite-tag-5')));
    await tester.pumpAndSettle();
    expect(find.text('新标签'), findsOneWidget);
    expect(find.text('旧标签'), findsNothing);
    await tester.tap(find.text('新标签'));
    await tester.pumpAndSettle();
    removed = true;
    await tester.tap(find.byTooltip('刷新'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('favorite-tag-0')));
    await tester.pumpAndSettle();
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('全部内容 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AccountLibraryPage embeddedTab defers fetch while hidden and auto-refreshes on stale revisit',
      (tester) async {
    var version = 1;
    var fetches = 0;
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/statuses/config') {
        return {'ok': 1, 'data': '42'};
      }
      fetches++;
      return {
        'ok': 1,
        'total_page': 1,
        'data': {
          'list': [
            {'idstr': '$version', 'text_raw': '赞列表第$version版'},
          ],
        },
      };
    }

    final api = AccountLibraryApi(getJson: get);
    final detailApi = PostDetailApi(getJson: get);

    Widget host({required bool visible, required Duration interval}) =>
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: TickerMode(
              enabled: visible,
              child: AccountLibraryPage(
                uid: '42',
                embeddedTab: AccountLibraryTab.likes,
                revisitRefreshInterval: interval,
                api: api,
                detailApi: detailApi,
                onLogin: () {},
              ),
            ),
          ),
        );

    await tester
        .pumpWidget(host(visible: false, interval: const Duration(minutes: 5)));
    await tester.pumpAndSettle();
    expect(fetches, 0);

    await tester
        .pumpWidget(host(visible: true, interval: const Duration(minutes: 5)));
    await tester.pumpAndSettle();
    expect(fetches, 1);
    expect(find.text('赞列表第1版'), findsOneWidget);

    await tester
        .pumpWidget(host(visible: false, interval: const Duration(minutes: 5)));
    await tester.pumpAndSettle();
    await tester
        .pumpWidget(host(visible: true, interval: const Duration(minutes: 5)));
    await tester.pumpAndSettle();
    expect(fetches, 1);

    await tester.pumpWidget(host(visible: false, interval: Duration.zero));
    await tester.pumpAndSettle();
    version = 2;
    await tester.pumpWidget(host(visible: true, interval: Duration.zero));
    await tester.pumpAndSettle();
    expect(fetches, 2);
    expect(find.text('赞列表第2版'), findsOneWidget);
  });
}
