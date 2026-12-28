import 'dart:io';
import "package:flutterweibo/reading/reading_history.dart";
import "package:flutterweibo/reading/reading_store.dart";
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/desktop_feed_api.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/feed/weibo_api.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/reading/offline_database.dart';
import 'package:material_ui/material_ui.dart';

const normal = <String, dynamic>{
  'id': '7',
  'text_raw': '正文',
  'isAd': false,
  'user': {'id': '1893801487', 'screen_name': '微天下', 'following': false}
};
final ad = {
  ...normal,
  'id': '8',
  'isAd': true,
  'mblogtype': 1,
  'content_auth': 5,
  'readtimetype': 'adMblog',
  'mark': '3_reallog_mark_ad:8|...',
  'promotion': {'type': 'ad', 'recommend': '热推'},
  'extra_button_info': {
    'actionlog': {'source': 'ad_reduce'}
  }
};
const social = {
  ...normal,
  'is_second_attention': 1,
  'title': {
    'text': '测试关注人 关注了',
    'scheme': 'sinaweibo://userinfo?uid=7530568384',
    'structs': [
      {'name': '测试关注人', 'uid': 7530568384}
    ]
  }
};
Map<String, dynamic> batch(List<Object> rows, [int max = 22]) => {
      'ok': 1,
      'data': {'statuses': rows, 'max_id': max}
    };
void main() {
  test('discard desktop ads and mobile ad wrappers before unwrapping', () {
    final page = FeedPage.fromJson({
      'ok': 1,
      'data': {
        'cards': [
          normal,
          ad,
          {
            'mblog': {...normal, 'id': 9, 'ad_state': 1}
          },
          {...normal, 'id': 10, 'is_ad': 1},
          {...normal, 'id': 11, 'mblogtypename': '广告'},
          {
            'card_type_name': '广告',
            'card_group': [
              {...normal, 'id': 12}
            ]
          }
        ]
      }
    });
    expect(page.posts.map((p) => p.id), ['7']);
  });
  test('each commercial marker alone suffices, unrelated promotions stay', () {
    for (final marker in <Map<String, dynamic>>[
      {'isAd': true},
      {'is_ad': '1'},
      {'ad_state': '1'},
      {'content_auth': 5},
      {'readtimetype': ' adMblog '},
      {'mark': ad['mark']},
      {'extra_button_info': ad['extra_button_info']},
      {
        'promotion': {'type': 'ad'}
      },
      for (final key in [
        'adtype',
        'ad_tag',
        'monitor_log',
        'monitor_url',
        'cust_id',
        'mark',
        'recommend'
      ])
        {
          'promotion': {key: 0}
        },
      for (final label in ['广告', '推广', '热推', '品牌推广', '商业推广'])
        {
          'title': {'text': ' <b>$label</b> '}
        },
    ]) {
      expect(isWeiboCommercialAd(marker), isTrue, reason: '$marker');
      expect(parsePostFeedContext({...social, ...marker}), isNull);
    }
    expect(
        isWeiboCommercialAd({
          ...normal,
          'promotion': {'type': 'other'}
        }),
        isFalse);
  });
  test('all following APIs retain all-ad cursors and classify mixed batches',
      () async {
    var response = batch([ad]);
    Future<Map<String, dynamic>> get(Uri uri) async =>
        uri.path.endsWith('/config') ? {'ok': 1, 'data': '42'} : response;
    final desktop = DesktopFeedApi(getJson: get);
    final mobile = WeiboApi(getJson: get);
    final boards = HomeBoardsApi(get);
    const board = HomeBoard(
        'desktop-group:1000142', '全部关注', HomeSource.desktopGroup, '1000142');
    final loaders = [
      () => desktop.fetchFeed(latest: false),
      () => boards.fetch(board, null, uid: '42'),
      () => mobile.fetchFeed(FeedKind.following),
    ];
    for (final load in loaders) {
      response = batch([ad]);
      final page = await load();
      expect(page.posts, isEmpty);
      expect(page.filteredAds, 1);
      expect(page.next?.parameters['max_id'], '22');
      response = batch([ad, normal]);
      final mixed = await load();
      expect(mixed.filteredAds, 1);
      expect(mixed.posts.single.feedContext?.kind,
          PostFeedContextKind.unfollowedInFollowing);
    }
    response = batch([
      {
        ...normal,
        'user': {'id': 42, 'following': false}
      }
    ]);
    for (final load in loaders.take(2)) {
      expect((await load()).posts.single.feedContext, isNull);
    }
  });
  test(
      'controller crosses all-ad and overlapping pages but stops repeated cursor',
      () async {
    final responses = [
      batch([normal], 1),
      batch([ad], 2),
      batch([normal, ad], 3),
      batch([ad], 3)
    ];
    final controller = FeedController(
        load: (_) async => FeedPage.fromJson(responses.removeAt(0)));
    addTearDown(controller.dispose);
    await controller.refresh();
    for (final expected in ['2', '3', null]) {
      await controller.loadMore();
      expect(controller.nextCursor?.parameters['max_id'], expected);
      expect(controller.posts.single.id, '7');
    }
  });
  test('social attribution, scheme fallback and snapshot fidelity', () {
    final post = WeiboPost.fromJson({...social, 'retweeted_status': social},
        followingFeed: true);
    expect(post.retweet?.feedContext, isNull);
    expect(
        post.feedContext,
        const PostFeedContext(
            kind: PostFeedContextKind.socialContext,
            label: '测试关注人 关注了',
            targetUid: '7530568384',
            targetName: '测试关注人'));
    expect(
        postFromSnapshot(postToSnapshot(post)).feedContext, post.feedContext);
    for (final title in [
      {'text': '热门', 'scheme': 'sinaweibo://userinfo?uid=123'},
      {
        'text': '热门',
        'structs': [
          {'uid': 0},
          {'scheme': 'sinaweibo://userinfo?a=b&uid=123&x=y'}
        ]
      }
    ]) {
      expect(parsePostFeedContext({'title': title})?.targetUid, '123');
    }
  });
  test('ignore unrelated titles and distinguish following feed and self', () {
    for (final label in [
      '置顶',
      '仅自己可见',
      '好友圈',
      '2025年',
      '2025年12月',
      '12月',
      '自定义范围'
    ]) {
      expect(
          parsePostFeedContext({
            'title': {'text': label},
            'visible': {'label': '自定义范围'}
          }),
          isNull);
    }
    expect(parsePostFeedContext(normal), isNull);
    expect(
        parsePostFeedContext(normal,
            followingFeed: true, viewerUid: '1893801487'),
        isNull);
    expect(
        parsePostFeedContext({...normal, 'can_edit': 1}, followingFeed: true),
        isNull);
    expect(parsePostFeedContext({'recom_state': '0'}), isNull);
    expect(parsePostFeedContext({'mblogtypename': '你可能感兴趣'})?.label, '你可能感兴趣');
    expect(parsePostFeedContext({'recom_state': '1'}), isNull);
    expect(parsePostFeedContext({'recom_state': '1'}, followingFeed: true),
        isNull);
    expect(parsePostFeedContext({...social, 'can_edit': true}), isNull);
    expect(parsePostFeedContext(social, viewerUid: '1893801487'), isNull);
    for (final type in [1, 6, 10, 99]) {
      expect(
          parsePostFeedContext({
            ...social,
            'visible': {'type': type},
            'recom_state': '-1',
          }, followingFeed: true),
          isNull);
    }
    expect(
        parsePostFeedContext({
          'visible': {'type': 1},
          'recom_state': '-1'
        }),
        isNull);
    for (final marker in [
      {'is_second_attention': 1},
      {
        'mblog_feed_back_menus_format': [
          {'name': '今日不看此类推荐'}
        ]
      },
      {
        'menus': [
          {
            'actionlog': {'unLike_type': 9}
          }
        ]
      },
    ]) {
      expect(parsePostFeedContext(marker), isNull);
      expect(parsePostFeedContext(marker, followingFeed: true)?.kind,
          PostFeedContextKind.unfollowedInFollowing);
    }
  });
  test('authoritative detail merge preserves timeline attribution', () async {
    final dir = await Directory.systemTemp.createTemp('feed-context-');
    final db = OfflineDatabase('${dir.path}/content.db');
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final post = WeiboPost.fromJson(social);
    await db.write('42', 'latest', {
      'posts': [postToSnapshot(post)]
    });
    await db.write(
        '42',
        'detail',
        {
          'posts': [postToSnapshot(WeiboPost.fromJson(normal))]
        },
        authoritative: true);
    final row = (await db.read('42', 'latest'))!['posts'][0];
    expect(postFromSnapshot(asMap(row)).feedContext, post.feedContext);
  });
  Future<void> pump(WidgetTester tester, WeiboPost post,
      {String lang = 'zh', ReadingStore? store, WeiboPost? fallback}) async {
    Widget card = PostCard(
        post: post,
        metadataFallback: fallback,
        showMetrics: false,
        getJson: (_) async => {'ok': 0});
    if (store != null) card = ReadingScope(store: store, child: card);
    await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SizedBox(width: 280, child: card))));
    await tester.pump();
  }

  testWidgets('badge spacing is symmetric and tracks owner changes',
      (tester) async {
    final store = ReadingStore()..owner.value = '42';
    addTearDown(store.dispose);
    await pump(tester, WeiboPost.fromJson(social), store: store);
    final badge = find.byKey(const ValueKey('post-feed-context-7'));
    final card = find.byType(PostCard);
    final avatar = find.byType(CachedAvatar);
    expect(tester.getTopLeft(badge).dy - tester.getTopLeft(card).dy, 10);
    expect(tester.getTopLeft(avatar).dy - tester.getBottomLeft(badge).dy, 10);
    store.owner.value = '1893801487';
    await tester.pump();
    expect(badge, findsNothing);
    expect(tester.getTopLeft(avatar).dy - tester.getTopLeft(card).dy, 14);
  });

  testWidgets('attribution opens the recommending profile', (tester) async {
    await pump(tester, WeiboPost.fromJson(normal),
        fallback: WeiboPost.fromJson(social));
    expect(find.text('测试关注人 关注了'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('post-context-link-7')));
    await tester.pumpAndSettle();
    expect(
        tester.widget<ProfilePage>(find.byType(ProfilePage)).uid, '7530568384');
  });
  testWidgets('localized tips, own account suppression and long titles',
      (tester) async {
    final recommended = WeiboPost.fromJson({
      ...normal,
      'mblog_feed_back_menus_format': [
        {
          'actionlog': {'unLike_type': 9}
        }
      ]
    });
    await pump(tester, recommended);
    expect(find.text('推荐'), findsNothing);
    await pump(tester, recommended, lang: 'en');
    expect(find.text('Recommended'), findsNothing);
    final injected = WeiboPost.fromJson(normal, followingFeed: true);
    await pump(tester, injected);
    expect(find.text('未关注 · 系统推荐'), findsOneWidget);
    final store = ReadingStore()..owner.value = '1893801487';
    addTearDown(store.dispose);
    await pump(tester, WeiboPost.fromJson(social), store: store);
    expect(find.byKey(const ValueKey('post-feed-context-7')), findsNothing);
    await pump(
        tester,
        WeiboPost.fromJson({
          ...normal,
          'visible': {'type': 1}
        }),
        fallback: WeiboPost.fromJson(social));
    expect(find.byKey(const ValueKey('post-feed-context-7')), findsNothing);
    await pump(tester, injected, store: store);
    expect(find.byKey(const ValueKey('post-feed-context-7')), findsNothing);
    await pump(
        tester,
        WeiboPost.fromJson({
          ...normal,
          'title': {'text': '很长的昵称' * 50}
        }));
    expect(find.byKey(const ValueKey('post-feed-context-7')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
