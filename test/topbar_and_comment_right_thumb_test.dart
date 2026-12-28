import 'dart:math' as math;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/comment_images.dart';
import 'package:flutterweibo/detail/entry_meta_line.dart';
import 'package:flutterweibo/detail/page/detail_interaction_row.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/timeline_image_settings.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/messages_page.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/navigation/home_top_bar_glass_settings.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

Future<Map<String, dynamic>> _emptyJson(Uri uri) async => {'ok': 1, 'data': {}};

class _LargerImageSettings extends TimelineImageSettings {
  @override
  bool get useLargerImages => true;
}

Widget _app({
  required Widget home,
  required TargetPlatform platform,
  double safeTop = 0,
  double textScale = 1.0,
}) =>
    MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: ThemeData(platform: platform, useMaterial3: true),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            padding: EdgeInsets.only(top: safeTop),
            viewPadding: EdgeInsets.only(top: safeTop),
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        );
      },
      home: home,
    );

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('TopBarMetrics tiers and search bar contraction', () {
    test('resolves platform-appropriate bar heights and pull-up offsets', () {
      final island = TopBarMetrics.resolve(
        platform: TargetPlatform.iOS,
        safeTop: 62,
      );
      expect(island.outerToolbarHeight, 36);
      expect(island.topPullUp, 5);
      expect(island.innerToolbarHeight, 41);
      expect(island.floatingActionTop, 58);

      final notch = TopBarMetrics.resolve(
        platform: TargetPlatform.iOS,
        safeTop: 47,
      );
      expect(notch.outerToolbarHeight, 36);
      expect(notch.topPullUp, 5);

      final classicIos = TopBarMetrics.resolve(
        platform: TargetPlatform.iOS,
        safeTop: 20,
      );
      expect(classicIos.outerToolbarHeight, 44);
      expect(classicIos.topPullUp, 0);

      final androidPunch = TopBarMetrics.resolve(
        platform: TargetPlatform.android,
        safeTop: 38,
      );
      expect(androidPunch.outerToolbarHeight, 40);
      expect(androidPunch.topPullUp, 0);
      expect(androidPunch.innerToolbarHeight, 40);

      final androidClassic = TopBarMetrics.resolve(
        platform: TargetPlatform.android,
        safeTop: 24,
      );
      expect(androidClassic.outerToolbarHeight, 42);
      expect(androidClassic.topPullUp, 0);

      final macos = TopBarMetrics.resolve(
        platform: TargetPlatform.macOS,
        safeTop: 0,
      );
      expect(macos.outerToolbarHeight, 48);
      expect(macos.topPullUp, 0);

      final iosSearch = TopBarMetrics.searchToolbar(
        platform: TargetPlatform.iOS,
        safeTop: 62,
        scaledText16: 16,
      );
      expect(iosSearch, (outerHeight: 46.0, topPullUp: 1.5));

      final androidSearch = TopBarMetrics.searchToolbar(
        platform: TargetPlatform.android,
        safeTop: 38,
        scaledText16: 16,
      );
      expect(androidSearch, (outerHeight: 48.0, topPullUp: 0.0));
    });

    testWidgets(
        'AppPageBar and HomeStyleTopBar contract cleanly on Dynamic Island iOS and Android punch-hole',
        (tester) async {
      await HomeTopBarGlassSettings.setEnabled(false);
      addTearDown(() => HomeTopBarGlassSettings.setEnabled(true));

      await tester.pumpWidget(_app(
        platform: TargetPlatform.iOS,
        safeTop: 62,
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppPageBar(
              title: const Text('Title'),
              toolbarHeight: TopBarMetrics.of(context).outerToolbarHeight,
            ),
            body: const SizedBox.expand(),
          ),
        ),
      ));
      expect(tester.getSize(find.byType(AppPageBar)).height, 98);
      final titleTop = tester.getTopLeft(find.text('Title')).dy;
      expect(titleTop, greaterThanOrEqualTo(57));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(_app(
        platform: TargetPlatform.android,
        safeTop: 38,
        home: Builder(
          builder: (context) {
            final metrics = TopBarMetrics.of(context);
            return Scaffold(
              appBar: HomeStyleTopBar(
                toolbarHeight: metrics.outerToolbarHeight,
                tabs: HomeStyleTabs<int>(
                  id: 't',
                  labels: const {0: '关注', 1: '推荐'},
                  selected: 0,
                  onSelected: (_) {},
                ),
              ),
              body: const SizedBox.expand(),
            );
          },
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(HomeStyleTopBar)).height, 78);
      expect(tester.getTopLeft(find.text('关注')).dy, greaterThan(38));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'SearchPage banner contracts cleanly without overflow across 0.85x/1x/2x scale',
        (tester) async {
      for (final scale in [0.85, 1.0, 2.0]) {
        await tester.pumpWidget(_app(
          platform: TargetPlatform.iOS,
          safeTop: 62,
          textScale: scale,
          home: SearchPage(
            api: SearchApi(getJson: _emptyJson),
            detailApi: PostDetailApi(getJson: _emptyJson),
            initialKind: SearchKind.following,
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.byType(AppSearchField), findsOneWidget);
        expect(find.byType(HomeStyleTabs<SearchKind>), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('Right-side 1:1 crisp comment thumbnails', () {
    test('resolveCommentThumbUrl upgrades small blurry sinaimg variants and respects useLargerImages',
        () {
      const blurry = PostImage(
        thumbnailUrl: 'https://wx1.sinaimg.cn/thumbnail/abc123.jpg',
        viewerUrl: 'https://wx1.sinaimg.cn/bmiddle/abc123.jpg',
        fullUrl: 'https://wx1.sinaimg.cn/large/abc123.jpg',
      );
      expect(resolveCommentThumbUrl(blurry),
          'https://wx1.sinaimg.cn/orj360/abc123.jpg');
      expect(resolveCommentThumbUrl(blurry, useLargerImages: true),
          'https://wx1.sinaimg.cn/bmiddle/abc123.jpg');

      const alreadyOrj = PostImage(
        thumbnailUrl: 'https://wx2.sinaimg.cn/orj360/xyz.jpg',
        viewerUrl: 'https://wx2.sinaimg.cn/large/xyz.jpg',
        fullUrl: 'https://wx2.sinaimg.cn/large/xyz.jpg',
      );
      expect(resolveCommentThumbUrl(alreadyOrj),
          'https://wx2.sinaimg.cn/orj360/xyz.jpg');

      const gifThumb = PostImage(
        thumbnailUrl: 'https://wx3.sinaimg.cn/thumb180/anim.gif',
        viewerUrl: 'https://wx3.sinaimg.cn/bmiddle/anim.gif',
        fullUrl: 'https://wx3.sinaimg.cn/large/anim.gif',
      );
      expect(resolveCommentThumbUrl(gifThumb),
          'https://wx3.sinaimg.cn/orj360/anim.gif');
    });

    testWidgets(
        'Messages notification list renders 54x54 thumbnail on the right and keeps context card full-width',
        (tester) async {
      final api = MessagesApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {
            'maxPage': 1,
            'data': [
              {
                'idstr': '100',
                'created_at': 'Thu Dec 25 22:38:00 +0800 2026',
                'user': {'idstr': '10', 'screen_name': '测试读者甲'},
                'text': '',
                'pic': {
                  'pid': 'cat1',
                  'url': 'https://wx1.sinaimg.cn/thumbnail/cat1.jpg',
                  'bmiddle': {'url': 'https://wx1.sinaimg.cn/bmiddle/cat1.jpg'},
                  'large': {'url': 'https://wx1.sinaimg.cn/large/cat1.jpg'},
                },
                'status': {
                  'idstr': '200',
                  'user': {'idstr': '20', 'screen_name': '原帖作者乙'},
                  'text': '示例微博正文内容',
                },
              },
            ],
          },
        },
        getDesktopJson: (_) async => throw const FeedException('mobile'),
      );

      final larger = _LargerImageSettings();
      addTearDown(larger.dispose);

      await tester.pumpWidget(_app(
        platform: TargetPlatform.iOS,
        safeTop: 62,
        home: TimelineImageScope(
          settings: larger,
          child: MessagesPage(
            kind: MessageKind.comments,
            api: api,
            onLogin: () async {},
            sessionGeneration: () => 0,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final thumb = find.byType(CommentImages);
      final author = find.text('测试读者甲');
      final quote = find.byWidgetPredicate((w) =>
          w.key is ValueKey<String> &&
          (w.key as ValueKey<String>)
              .value
              .startsWith('notification-context-card-'));
      expect(thumb, findsOneWidget);
      expect(quote, findsOneWidget);
      final thumbRect = tester.getRect(thumb);
      final authorRect = tester.getRect(author);
      final quoteRect = tester.getRect(quote);

      expect(thumbRect.size, const Size(54, 54));
      expect(thumbRect.left, greaterThan(authorRect.right));
      expect(thumbRect.top, closeTo(authorRect.top, 2));
      expect(quoteRect.top, greaterThanOrEqualTo(thumbRect.bottom - 1));
      expect(quoteRect.right, closeTo(thumbRect.right, 2));
      expect(
        tester
            .widget<CachedImage>(find
                .descendant(of: thumb, matching: find.byType(CachedImage))
                .first)
            .url,
        'https://wx1.sinaimg.cn/bmiddle/cat1.jpg',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'PostDetailPage and SubCommentSheet dock 1:1 thumbnails on the right with pure-image labels',
        (tester) async {
      final api = PostDetailApi(
        getJson: (uri) async => switch (uri.path) {
          '/statuses/show' => {
              'ok': 1,
              'data': {'idstr': '1', 'text': '原帖正文'},
            },
          '/comments/hotFlowChild' => {
              'ok': 1,
              'data': [
                {
                  'idstr': '3',
                  'text': '查看图片',
                  'user': {'idstr': '30', 'screen_name': '子楼层图评'},
                  'pic': {'url': 'https://wx1.sinaimg.cn/thumbnail/sub1.jpg'},
                },
              ],
            },
          _ => {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'idstr': '2',
                    'text': '查看图片',
                    'reply_count': 1,
                    'user': {'idstr': '20', 'screen_name': '主楼纯图评论'},
                    'pic': {
                      'url': 'https://wx1.sinaimg.cn/thumbnail/parent1.jpg',
                      'large': {'url': 'https://wx1.sinaimg.cn/large/parent1.jpg'},
                    },
                    'comments': [
                      {
                        'idstr': '4',
                        'text': '内联回复正文',
                        'user': {'idstr': '40', 'screen_name': '内联用户'},
                      },
                    ],
                  },
                ],
              },
            },
        },
      );

      await tester.pumpWidget(_app(
        platform: TargetPlatform.android,
        safeTop: 38,
        home: PostDetailPage(
          initial: const WeiboPost(id: '1', author: '原帖作者', text: '原帖正文'),
          api: api,
        ),
      ));
      await tester.pumpAndSettle();

      final author = find.text('主楼纯图评论');
      final pureLabel = find.byType(CommentPureImageLabel);
      final thumb = find.byType(CommentImages);
      final thread = find.byKey(const ValueKey('inline-replies-2'));

      expect(pureLabel, findsOneWidget);
      expect(thumb, findsOneWidget);
      expect(thread, findsOneWidget);
      expect(tester.getSize(thumb), const Size(54, 54));
      expect(tester.getTopLeft(thumb).dx,
          greaterThan(tester.getTopRight(author).dx));
      expect(tester.getBottomRight(thread).dx,
          closeTo(tester.getBottomRight(thumb).dx, 2));
      expect(
        tester
            .widget<CachedImage>(find
                .descendant(of: thumb, matching: find.byType(CachedImage))
                .first)
            .url,
        'https://wx1.sinaimg.cn/orj360/parent1.jpg',
      );

      // SubCommentSheet renders both root and child right-side 54x54 thumbnails.
      await tester.pumpWidget(_app(
        platform: TargetPlatform.iOS,
        safeTop: 62,
        home: Scaffold(
          body: PostActions(
            api: PostActionsApi(
              getJson: _emptyJson,
              postForm: (_, __) async => {},
            ),
            child: SubCommentSheet(
              postId: '1',
              postAuthorUid: '99',
              rootEntry: const DetailEntry(
                id: '2',
                author: '根评论作者',
                text: '根评论文字',
                images: [
                  PostImage(
                    thumbnailUrl: 'https://wx1.sinaimg.cn/thumbnail/root.jpg',
                    viewerUrl: 'https://wx1.sinaimg.cn/large/root.jpg',
                    fullUrl: 'https://wx1.sinaimg.cn/large/root.jpg',
                  ),
                ],
              ),
              getJson: api.getJson,
              loadReplies: (_, __) async => const DetailEntries(
                [
                  DetailEntry(
                    id: '3',
                    author: '子回复纯图',
                    text: '',
                    images: [
                      PostImage(
                        thumbnailUrl: 'https://wx2.sinaimg.cn/thumb180/c1.gif',
                        viewerUrl: 'https://wx2.sinaimg.cn/large/c1.gif',
                        fullUrl: 'https://wx2.sinaimg.cn/large/c1.gif',
                      ),
                    ],
                  ),
                ],
                hasMore: false,
              ),
              onOpenFullComposerReply: (_) async => false,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final thumbs = find.byType(CommentImages);
      expect(thumbs, findsNWidgets(2));
      expect(find.byType(CommentPureImageLabel), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        expect(tester.getSize(thumbs.at(i)), const Size(54, 54));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'PostDetailPage balances top and inter-comment margins without dividers and keeps compact like taps',
        (tester) async {
      final likedCalls = <(String, bool)>[];
      final api = PostDetailApi(
        getJson: (uri) async => switch (uri.path) {
          '/statuses/show' => {
              'ok': 1,
              'data': {
                'idstr': '100',
                'text': '原帖正文',
                'user': {'idstr': '99', 'screen_name': '原帖作者'},
                'comments_count': 2,
                'attitudes_count': 0,
                'reposts_count': 0,
              },
            },
          '/comments/hotflow' => {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'idstr': '10',
                    'text': '第一条评论',
                    'created_at': '今天 00:23',
                    'source': '广东',
                    'like_count': 0,
                    'liked': false,
                    'user': {'idstr': '101', 'screen_name': '评论甲'},
                  },
                  {
                    'idstr': '11',
                    'text': '第二条评论',
                    'created_at': '今天 00:14',
                    'source': '上海',
                    'like_count': 2,
                    'liked': false,
                    'user': {'idstr': '102', 'screen_name': '评论乙'},
                  },
                ],
                'max': 1,
              },
            },
          _ => {
              'ok': 1,
              'data': {'data': [], 'max': 1},
            },
        },
      );
      final actions = PostActionsApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {'login': true, 'st': 'tok'},
        },
        postForm: (uri, fields, {photo}) async {
          likedCalls.add((fields['id'] ?? '', uri.path.endsWith('/update')));
          return {'ok': 1};
        },
      );

      await tester.pumpWidget(_app(
        platform: TargetPlatform.iOS,
        safeTop: 59,
        home: PostActions(
          api: actions,
          child: PostDetailPage(
            initial: const WeiboPost(
              id: '100',
              author: '原帖作者',
              authorUid: '99',
              text: '原帖正文',
            ),
            api: api,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final rows = find.byType(DetailInteractionRow);
      expect(rows, findsNWidgets(2));
      expect(
        find.descendant(of: rows, matching: find.byType(Divider)),
        findsNothing,
      );

      final tabsBottom =
          tester.getBottomLeft(find.byKey(const ValueKey('detail-tabs'))).dy;
      final firstAvatar = find
          .descendant(of: rows.at(0), matching: find.byType(CachedAvatar))
          .first;
      final secondAvatar = find
          .descendant(of: rows.at(1), matching: find.byType(CachedAvatar))
          .first;
      final firstMeta = find
          .descendant(of: rows.at(0), matching: find.byType(EntryMetaLine))
          .first;
      final firstHeart = find
          .descendant(
            of: rows.at(0),
            matching: find.byIcon(Icons.favorite_border_rounded),
          )
          .first;

      final topGap = tester.getTopLeft(firstAvatar).dy - tabsBottom;
      final firstFooterBottom = math.max(
        tester.getBottomLeft(firstMeta).dy,
        tester.getBottomLeft(firstHeart).dy,
      );
      final interCommentGap =
          tester.getTopLeft(secondAvatar).dy - firstFooterBottom;

      expect(topGap, closeTo(20.0, 1.0));
      expect((topGap - interCommentGap).abs(), lessThanOrEqualTo(2.0));

      final likeBtn = find.byKey(const ValueKey('comment-like-10'));
      expect(tester.getSize(likeBtn).height, greaterThanOrEqualTo(42));
      await tester.tap(likeBtn);
      await tester.pumpAndSettle();
      expect(likedCalls, [('10', true)]);
    });
  });
}
