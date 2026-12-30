import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/detail_action_bar_settings.dart';
import 'package:flutterweibo/detail/page/detail_action_bar.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/feed/feed_actions_settings.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/sharing/share_menu.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';

const _rawTime = 'Sat Dec 05 15:10:00 +0800 2026';

PostDetailApi _buildApi({
  String? authorUid = '42',
  int commentCount = 0,
  int repostCount = 12,
  int likeCount = 34,
  bool favorited = false,
  void Function(Uri)? onRequest,
}) {
  return PostDetailApi(getJson: (uri) async {
    onRequest?.call(uri);
    if (uri.path == '/statuses/show') {
      return {
        'ok': 1,
        'data': {
          'idstr': '701',
          'text': '胶片质感测试正文，包含完整详情页布局验证。',
          'created_at': _rawTime,
          'source': 'iPhone 18 Pro',
          'region_name': '发布于 上海',
          'reposts_count': repostCount,
          'comments_count': commentCount,
          'attitudes_count': likeCount,
          'attitudes_status': 0,
          'favorited': favorited,
          'user': {
            if (authorUid != null) 'idstr': authorUid,
            'screen_name': '胶片观测站',
          },
        },
      };
    }
    if (uri.path == '/ajax/profile/info') {
      return {
        'ok': 1,
        'data': {
          'user': {'idstr': authorUid ?? '42', 'screen_name': '胶片观测站'},
          'tabList': [
            {'name': 'feed', 'tabName': '微博'}
          ],
        },
      };
    }
    return {
      'ok': 1,
      'data': {
        'max': 0,
        'data': [
          for (var i = 1; i <= commentCount; i++)
            {
              'idstr': '${1000 + i}',
              'text': '第 $i 条评论文案内容用于测试',
              'created_at': _rawTime,
              'user': {'idstr': '${200 + i}', 'screen_name': '评论者$i'},
            },
        ],
      },
    };
  });
}

Widget _wrapDetail(
  Widget child, {
  ThemeData? theme,
  Locale locale = const Locale('zh'),
  double textScale = 1.0,
  List<String>? favWrites,
}) {
  return PostActions(
    api: PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'tok', 'uid': '7'},
      },
      postForm: (uri, _) async {
        favWrites?.add(uri.path);
        return {'ok': 1};
      },
    ),
    child: MaterialApp(
      locale: locale,
      theme: theme,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, content) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: content!,
      ),
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await AppHaptics.load();
    await DetailActionBarSettings.load();
    await FeedActionsSettings.load();
  });

  testWidgets(
      '1A+1B: sticky tabs pin beneath AppBar, author reveals on scroll, and bookmark stays in the dock',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final writes = <String>[];
    final api = _buildApi(commentCount: 25, favorited: false);
    await tester.pumpWidget(_wrapDetail(
      PostDetailPage(
        initial: const WeiboPost(
          id: '701',
          author: '胶片观测站',
          authorUid: '42',
          text: '胶片质感测试正文，包含完整详情页布局验证。',
        ),
        api: api,
      ),
      favWrites: writes,
    ));
    await tester.pumpAndSettle();

    // Initially at offset 0: AppBar has no title, bookmark only in the dock.
    expect(tester.widget<AppBar>(find.byType(AppBar)).title, isNull);
    expect(find.byKey(const ValueKey('detail-topbar-author')), findsNothing);
    final topBookmark = find.byKey(const ValueKey('detail-top-bookmark'));
    final bottomBookmark = find.byKey(const ValueKey('action-bookmark'));
    expect(topBookmark, findsNothing);
    expect(bottomBookmark, findsOneWidget);

    final bar = find.byType(AppPageBar);
    expect(find.descendant(of: bar, matching: find.byType(GlassCircleButton)),
        findsNothing);
    expect(find.descendant(of: bar, matching: find.byType(GlassActionGroup)),
        findsNothing);
    expect(find.byType(ShareButton), findsOneWidget);
    final scroll =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    for (final (offset, visible) in [
      (0.0, false),
      (32.0, true),
      (420.0, false)
    ]) {
      if (offset != 0) {
        scroll.controller!.jumpTo(offset);
        await tester.pumpAndSettle();
      }
      expect(scroll.controller!.offset, offset);
      expect(tester.widget<AppPageBar>(bar).showBottomDivider, visible,
          reason: 'offset $offset');
    }

    // Author identity fades beside the back button, and detail-tabs pins flush below AppPageBar.
    final topAuthor = find.byKey(const ValueKey('detail-topbar-author'));
    expect(topAuthor, findsOneWidget);
    expect(find.descendant(of: topAuthor, matching: find.byType(CachedAvatar)),
        findsOneWidget);
    expect(find.descendant(of: topAuthor, matching: find.text('胶片观测站')),
        findsOneWidget);

    expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isFalse);
    expect(tester.getTopLeft(topAuthor).dx,
        lessThan(tester.getCenter(find.byType(AppPageBar)).dx));
    expect(tester.getBottomRight(topAuthor).dx,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(ShareButton)).dx));

    final appBarBottom = tester.getBottomLeft(find.byType(AppPageBar)).dy;
    final tabsTop =
        tester.getTopLeft(find.byKey(const ValueKey('detail-tabs'))).dy;
    expect(tabsTop, closeTo(appBarBottom, 0.5));

    await tester.tap(bottomBookmark);
    await tester.pumpAndSettle();
    expect(writes, ['/api/statuses/createfav']);
    expect(
        find.descendant(
            of: bottomBookmark, matching: find.byIcon(Icons.bookmark_rounded)),
        findsOneWidget);

    // Tapping top-bar author navigates to ProfilePage when authorUid is present.
    await tester.tap(topAuthor);
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
  });

  testWidgets('tapping top-bar author scrolls back to top when profile is unavailable',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final api = _buildApi(authorUid: null, commentCount: 25);
    await tester.pumpWidget(_wrapDetail(
      PostDetailPage(
        initial: const WeiboPost(
          id: '701',
          author: '胶片观测站',
          text: '胶片质感测试正文，包含完整详情页布局验证。',
        ),
        api: api,
      ),
    ));
    await tester.pumpAndSettle();

    final scroll =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    scroll.controller!.jumpTo(300);
    await tester.pumpAndSettle();

    final topAuthor = find.byKey(const ValueKey('detail-topbar-author'));
    expect(topAuthor, findsOneWidget);
    await tester.tap(topAuthor);
    await tester.pumpAndSettle();
    expect(scroll.controller!.offset, 0);
    expect(find.byKey(const ValueKey('detail-topbar-author')), findsNothing);
  });

  testWidgets(
      '2A+2B: exact YYYY-MM-DD HH:mm time, airy 1.58 body, NO double-line band, and NO 原帖详情',
      (tester) async {
    final parsed = parseWeiboTime(_rawTime)!.toLocal();
    String two(int v) => '$v'.padLeft(2, '0');
    final expectedExact =
        '${parsed.year}-${two(parsed.month)}-${two(parsed.day)} ${two(parsed.hour)}:${two(parsed.minute)}';

    final api = _buildApi(commentCount: 2);
    await tester.pumpWidget(_wrapDetail(
      PostDetailPage(
        initial: const WeiboPost(
          id: '701',
          author: '胶片观测站',
          authorUid: '42',
          text: '胶片质感测试正文，包含完整详情页布局验证。',
        ),
        api: api,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('原帖详情'), findsNothing);
    expect(find.textContaining(expectedExact), findsOneWidget);

    final bodyText = tester.widget<PostBodyText>(find.descendant(
        of: find.byType(PostCard), matching: find.byType(PostBodyText)));
    expect(bodyText.style?.height, 1.58);

    expect(find.byKey(const ValueKey('detail-section-band')), findsNothing);
    final postCardBottom = tester.getBottomLeft(find.byType(PostCard)).dy;
    final tabsTop =
        tester.getTopLeft(find.byKey(const ValueKey('detail-tabs'))).dy;
    expect(tabsTop, closeTo(postCardBottom, 0.5));

    // Timeline PostCard still uses formatWeiboTime (not forced to exact YYYY-MM-DD).
    final relativeText =
        ui(tester.element(find.byType(PostDetailPage)), formatWeiboTime(_rawTime));
    await tester.pumpWidget(_wrapDetail(const Scaffold(
      body: PostCard(
        post: WeiboPost(
          id: '702',
          author: '作者',
          text: '时间线正文',
          rawTime: _rawTime,
        ),
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is SafeEmojiText && w.data == relativeText),
        findsOneWidget);
  });

  testWidgets('3A: docked bar renders counts, quick reply pill, and fits 360px at 2.0x AMOLED',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final api = _buildApi(
      commentCount: 3,
      repostCount: 12345,
      likeCount: 67890,
    );
    await tester.pumpWidget(_wrapDetail(
      PostDetailPage(
        initial: const WeiboPost(
          id: '701',
          author: '胶片观测站与超长用户名展示测试验证文本',
          authorUid: '42',
          text: '胶片质感测试正文，包含完整详情页布局验证。',
        ),
        api: api,
      ),
      theme: buildAppTheme(Brightness.dark, pureBlack: true),
      textScale: 2.0,
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final dock = find.byKey(const Key('detail-action-bar'));
    expect(
        find.descendant(of: dock, matching: find.text('1.2万')), findsOneWidget);
    expect(
        find.descendant(of: dock, matching: find.text('6.8万')), findsOneWidget);
    expect(
        find.descendant(of: dock, matching: find.text('写评论…')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('action-comment')));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    Navigator.of(tester.element(find.byType(ActionComposer))).pop();
    await tester.pumpAndSettle();

    // Scroll to verify long author title inside top bar does not overflow at 2.0x/360px.
    final scroll =
        tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    scroll.controller!.jumpTo(120);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail-topbar-author')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Check DetailActionBar English placeholder as well.
    await tester.pumpWidget(_wrapDetail(
      const Scaffold(
        bottomNavigationBar: DetailActionBar(
          onRepost: null,
          onComment: null,
          onLike: null,
          liked: false,
        ),
      ),
      locale: const Locale('en'),
    ));
    expect(find.text('Write a comment...'), findsOneWidget);
  });

  testWidgets('4A: short list hides 没有更多内容 while empty and long list (>5) show end labels, no 4B/4C',
      (tester) async {
    Future<void> pumpWithCount(int count) async {
      await tester.pumpWidget(_wrapDetail(PostDetailPage(
        key: ValueKey('detail-count-$count'),
        initial: WeiboPost(
          id: '701-$count',
          author: '胶片观测站',
          authorUid: '42',
          text: '正文',
          comments: count,
        ),
        api: _buildApi(commentCount: count),
      )));
      await tester.pumpAndSettle();
    }

    // 0 comments -> shows empty label "暂无评论", no "没有更多内容".
    await pumpWithCount(0);
    expect(find.text('暂无评论'), findsOneWidget);
    expect(find.text('没有更多内容'), findsNothing);
    expect(find.text('只看作者'), findsNothing);

    // 5 comments (<= 5) -> scroll to the bottom and confirm redundant "没有更多内容" stays hidden.
    await pumpWithCount(5);
    final shortScroll = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('第 5 条评论文案内容用于测试'),
      200,
      scrollable: shortScroll,
    );
    await tester.pumpAndSettle();
    expect(find.text('第 5 条评论文案内容用于测试'), findsOneWidget);
    expect(find.text('没有更多内容'), findsNothing);
    expect(find.text('只看作者'), findsNothing);

    // Tapping a comment opens comment action sheet (4C stays OFF), not composer.
    await tester.scrollUntilVisible(
      find.text('第 1 条评论文案内容用于测试'),
      -200,
      scrollable: shortScroll,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('第 1 条评论文案内容用于测试'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('复制全文'), findsOneWidget);
    Navigator.of(tester.element(find.text('复制全文'))).pop();
    await tester.pumpAndSettle();

    // 6 comments (> 5) -> still shows "没有更多内容" after scrolling to end.
    await pumpWithCount(6);
    final verticalScroll = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('没有更多内容'),
      200,
      scrollable: verticalScroll,
    );
    expect(find.text('没有更多内容'), findsOneWidget);
  });
}
