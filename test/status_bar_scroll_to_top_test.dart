import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/account_library_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/profile/subscription_store.dart';
import 'package:flutterweibo/profile/subscriptions_page.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/supertopics/super_topics_page.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';

typedef Get = Future<Map<String, dynamic>> Function(Uri);
Future<void> statusTap(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/status_bar',
      const JSONMethodCodec()
          .encodeMethodCall(const MethodCall('handleScrollToTop')),
      (_) {});
  await tester.pumpAndSettle();
}

Widget app(Widget child) => MaterialApp(
    theme: ThemeData(platform: TargetPlatform.iOS),
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates
    ],
    home: child);
Map<String, dynamic> post(int id) => {
      'idstr': '$id',
      'text_raw': 'post $id',
      'user': {'idstr': '2', 'screen_name': 'author'}
    };
Future<Map<String, dynamic>> response(Uri uri) async {
  if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '1'};
  if (uri.path == '/statuses/show')
    return {
      'ok': 1,
      'data': {...post(123), 'text_raw': List.filled(80, '正文一行').join('\n')}
    };
  if (uri.path == '/ajax/profile/info')
    return {
      'ok': 1,
      'data': {
        'user': {'idstr': '2'},
        'tabList': [
          {'name': 'feed', 'tabName': '微博'}
        ]
      }
    };
  if (uri.path == '/api/container/getIndex' &&
      uri.queryParameters['type'] == 'uid' &&
      uri.queryParameters['containerid'] == null) {
    return {
      'ok': 1,
      'data': {
        'userInfo': {'idstr': '2', 'screen_name': 'author'},
        'tabsInfo': {
          'tabs': [
            {'tab_type': 'weibo', 'title': '微博', 'containerid': 'posts'}
          ]
        }
      }
    };
  }
  if (uri.path == '/ajax/profile/followContent')
    return {
      'ok': 1,
      'data': {
        'follows': {
          'users': [
            for (var i = 2; i < 42; i++)
              {'idstr': '$i', 'screen_name': 'user $i'}
          ],
          'next_cursor': 0
        }
      }
    };
  if (uri.path.endsWith('/cates'))
    return {
      'data': [
        {'id': 1, 'name': '热门'}
      ]
    };
  if (uri.path == '/ajax/stopic/list')
    return {
      'data': [
        for (var i = 0; i < 40; i++)
          {'page_id': '100808topic$i', 'title': '超话$i'}
      ],
      'count': 1
    };
  if (uri.path == '/comments/hotflow' ||
      uri.path == '/ajax/statuses/buildComments')
    return {
      'ok': 1,
      'data': {'data': [], 'max_id': 0}
    };
  final posts = [for (var i = 100; i > 60; i--) post(i)];
  return {
    'ok': 1,
    'data': {
      'list': posts,
      'status': posts,
      'statuses': posts,
      'cards': [
        for (final post in posts) {'mblog': post}
      ],
      'bottom_tips_visible': true,
      'total_number': 40,
      'page_size': 40
    }
  };
}

void main() {
  final pages = <String, Widget Function(Get)>{
    'search': (get) => SearchPage(
        api: SearchApi(getJson: get),
        detailApi: PostDetailApi(getJson: get),
        initialQuery: 'query'),
    'profile': (get) => ProfilePage(uid: '2', getJson: get),
    'post detail': (get) => PostDetailPage(
        initial: const WeiboPost(id: '123', author: 'author', text: 'initial'),
        api: PostDetailApi(getJson: get)),
    'supertopics': (get) => SuperTopicsPage(api: SuperTopicApi(getJson: get)),
    'bookmarks': (get) => AccountLibraryPage(
        uid: '1',
        api: AccountLibraryApi(getJson: get),
        detailApi: PostDetailApi(getJson: get),
        onLogin: () {})
  };
  for (final entry in pages.entries) {
    testWidgets(
        '${entry.key} custom list handles native status-bar event without fetching',
        (tester) async {
      var requests = 0;
      await tester.pumpWidget(app(entry.value((uri) async {
        requests++;
        return response(uri);
      })));
      await tester.pumpAndSettle();
      final scroll = tester
          .widget<StatusBarScrollToTop>(find.byType(StatusBarScrollToTop))
          .controller()!;
      expect(scroll.position.maxScrollExtent, greaterThan(500));
      scroll.jumpTo(500);
      await tester.pumpAndSettle();
      final before = requests;
      await statusTap(tester);
      expect(scroll.offset, scroll.position.minScrollExtent);
      expect(requests, before);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
      'subscription status tap chooses the visible feed or account list',
      (tester) async {
    final store = SubscriptionStore(
        uid: '1', read: (_) async => null, write: (_, __) async {});
    await store.setIncludeSpecial(false);
    await store.setSubscribed((
      id: '2',
      name: 'author',
      avatar: null,
      special: null,
      identity: const UserIdentity()
    ), true);
    addTearDown(store.dispose);
    await tester.pumpWidget(app(SubscriptionsPage(
        store: store,
        api: SubscriptionsApi(
            uid: '1',
            getJson: response,
            post: (_, __) async => throw StateError('no writes')))));
    await tester.pumpAndSettle();
    ScrollController active() => tester
        .widget<StatusBarScrollToTop>(find.byType(StatusBarScrollToTop))
        .controller()!;
    final feed = active();
    feed.jumpTo(400);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('管理订阅'));
    await tester.pumpAndSettle();
    final accounts = active();
    expect(accounts, isNot(same(feed)));
    accounts.jumpTo(400);
    await tester.pumpAndSettle();
    await statusTap(tester);
    expect(accounts.offset, 0);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(feed.offset, 400);
    await statusTap(tester);
    expect(feed.offset, 0);
  });
  testWidgets('native status tap respects a negative timeline start',
      (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    const center = ValueKey('center');
    await tester.pumpWidget(app(StatusBarScrollToTop(
        controller: () => scroll,
        child: Scaffold(
            body:
                CustomScrollView(controller: scroll, center: center, slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 1200)),
          const SliverToBoxAdapter(key: center, child: SizedBox(height: 1200))
        ])))));
    await tester.pumpAndSettle();
    expect(scroll.position.minScrollExtent, -1200);
    await statusTap(tester);
    expect(scroll.offset, -1200);
  });
}
