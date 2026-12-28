import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassAdaptiveScope, GlassQuality;
import 'package:liquid_glass_widgets/utils/glass_quality_adapter.dart'
    show GlassQualityAdapter;
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/page/detail_action_bar.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/grouped_repost_card.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/home_top_bar_glass_settings.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/ui/app_glass.dart';
import 'package:flutterweibo/ui/app_ui.dart';

Widget _app(Widget body) => wrapWithAppLiquidGlass(MaterialApp(
      theme: buildAppTheme(Brightness.light)
          .copyWith(platform: TargetPlatform.iOS),
      locale: const Locale('zh'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: body),
    ));

const _data = <String, dynamic>{
  'idstr': '7',
  'text': 'Body',
  'user': {'idstr': '42', 'screen_name': 'Author', 'following': false},
};

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('bottom icons clear rounded corners and system navigation', () {
    double inset(
            {double width = 393,
            int tabs = 5,
            double bottom = 34,
            TargetPlatform platform = TargetPlatform.iOS}) =>
        computeCircularBottomBarInset(
            systemBottom: bottom,
            barWidth: width,
            tabCount: tabs,
            barHeight: 50,
            displayCornerRadius: platform == TargetPlatform.iOS ? 55 : 36,
            platform: platform);
    expect(inset(), closeTo(10, .1));
    expect(inset(width: 260, tabs: 6), 34);
    final narrow = inset(width: 280);
    expect(narrow, greaterThan(10));
    expect(narrow, closeTo(14.77, .1));
    expect(inset(platform: TargetPlatform.android, bottom: 48), 48);
    expect(
        inset(platform: TargetPlatform.android, bottom: 16), closeTo(5.8, .1));
    expect(inset(bottom: 0), 0);
  });
  test('corner pill preserves minimum and button navigation margins', () {
    double margin(double bottom, TargetPlatform platform) =>
        computeCircularCornerPillBottomMargin(
            systemBottom: bottom,
            displayCornerRadius: platform == TargetPlatform.iOS ? 55 : 36,
            platform: platform);
    expect(margin(34, TargetPlatform.iOS), closeTo(16.30, .1));
    expect(margin(48, TargetPlatform.android), 48);
    expect(margin(0, TargetPlatform.iOS), 10);
  });
  testWidgets('docked detail action bar clears the iPhone circular corner inset',
      (tester) async {
    const size = Size(393, 852);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(const MediaQuery(
        data: MediaQueryData(
            size: size, padding: EdgeInsets.only(top: 59, bottom: 34)),
        child: Align(
            alignment: Alignment.bottomCenter,
            child: DetailActionBar(
                onRepost: null,
                onComment: null,
                onLike: null,
                liked: false)))));
    final bar = tester.getRect(find.byKey(const Key('detail-action-bar')));
    final pill = tester.getRect(find.byKey(const ValueKey('action-comment')));
    expect(bar.left, 0);
    expect(bar.right, size.width);
    expect(bar.bottom, size.height);
    expect(size.height - pill.bottom, greaterThanOrEqualTo(16.5));
    expect(size.height - pill.bottom, lessThan(42));
  });
  test('recom_state alone and own posts do not produce context', () {
    expect(
        WeiboPost.fromJson({'recom_state': 1}, followingFeed: true).feedContext,
        isNull);
    expect(
        WeiboPost.fromJson(_data, followingFeed: true, viewerUid: '42')
            .feedContext,
        isNull);
  });
  testWidgets('private visibility overrides even fallback recommendations',
      (tester) async {
    final post = WeiboPost.fromJson({
      ..._data,
      'visible': {'type': 1, 'text': '仅仅自己可见'}
    }, followingFeed: true);
    expect(post.feedContext, isNull);
    await tester.pumpWidget(_app(PostCard(
        post: post,
        metadataFallback: WeiboPost.fromJson(_data, followingFeed: true))));
    expect(find.text('仅自己可见'), findsOneWidget);
    expect(find.text('未关注 · 系统推荐'), findsNothing);
  });
  testWidgets('recommendation has symmetric gaps and plain header starts at 14',
      (tester) async {
    final post = WeiboPost.fromJson(_data, followingFeed: true);
    expect(post.feedContext,
        const PostFeedContext(kind: PostFeedContextKind.unfollowedInFollowing));
    await tester.pumpWidget(_app(PostCard(post: post)));
    expect(find.text('未关注 · 系统推荐'), findsOneWidget);
    final badge = find.byKey(const ValueKey('post-feed-context-7'));
    final avatar = find.byType(CachedAvatar);
    final card = find.byType(PostCard);
    expect(tester.getTopLeft(badge).dy - tester.getTopLeft(card).dy, 10);
    expect(tester.getTopLeft(avatar).dy - tester.getBottomLeft(badge).dy, 10);
    await tester.pumpWidget(_app(PostCard(post: WeiboPost.fromJson(_data))));
    expect(badge, findsNothing);
    expect(tester.getTopLeft(avatar).dy - tester.getTopLeft(card).dy, 14);
  });
  testWidgets('page bar follows glass preference and route presentation',
      (tester) async {
    final initial = HomeTopBarGlassSettings.enabled.value;
    final previousProbe = GlassQualityAdapter.skipStaticProbeForTesting;
    GlassQualityAdapter.skipStaticProbeForTesting = true;
    addTearDown(() async {
      GlassQualityAdapter.skipStaticProbeForTesting = previousProbe;
      await HomeTopBarGlassSettings.setEnabled(initial);
    });
    await HomeTopBarGlassSettings.setEnabled(false);
    await tester.pumpWidget(GlassAdaptiveScope(
      initialQuality: GlassQuality.standard,
      child: MaterialApp(
        theme: buildAppTheme(Brightness.light)
            .copyWith(platform: TargetPlatform.iOS),
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: SizedBox()),
      ),
    ));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    Future<void> push(bool dialog) async {
      nav.push(MaterialPageRoute<void>(
          fullscreenDialog: dialog,
          builder: (_) =>
              const Scaffold(appBar: AppPageBar(title: Text('Title')))));
      await tester.pumpAndSettle();
    }

    await push(false);
    expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);
    final style = DefaultTextStyle.of(tester.element(find.text('Title'))).style;
    expect(style.fontSize, 17);
    expect(style.fontWeight, FontWeight.w600);
    expect(find.byType(AppGlassBar), findsNothing);
    await HomeTopBarGlassSettings.setEnabled(true);
    await tester.pump();
    expect(find.byType(AppGlassBar), findsOneWidget);
    await push(true);
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
  });
  testWidgets('checkbox row merges semantics and toggles from its label',
      (tester) async {
    var checked = false;
    await tester.pumpWidget(_app(StatefulBuilder(
        builder: (_, update) => AppCheckboxRow(
            title: 'Option',
            value: checked,
            onChanged: (value) => update(() => checked = value)))));
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(
        find.descendant(
            of: find.byType(AppCheckboxRow),
            matching: find.byType(MergeSemantics)),
        findsWidgets);
    await tester.tap(find.text('Option'));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
  });
  testWidgets('sheet marks the active option and insets title by 16',
      (tester) async {
    await tester.pumpWidget(_app(const SizedBox()));
    showAppActionSheet<int>(tester.element(find.byType(Scaffold)),
        title: 'Choose',
        actions: const [
          AppSheetAction(value: 1, label: 'First'),
          AppSheetAction(value: 2, label: 'Second', selected: true)
        ]);
    await tester.pumpAndSettle();
    final check = find.byIcon(Icons.check_rounded);
    expect(check, findsOneWidget);
    expect(
        tester.getCenter(check).dy, tester.getCenter(find.text('Second')).dy);
    expect(
        tester.getTopLeft(find.text('Choose')).dx -
            tester.getTopLeft(find.byType(ListView)).dx,
        16);
  });
  testWidgets('grouped reposts use flat rows and a rounded inset quote',
      (tester) async {
    const original = WeiboPost(id: '1', author: 'Author', text: 'Original');
    await tester.pumpWidget(_app(GroupedRepostCard(
        posts: [
          for (final id in ['2', '3'])
            WeiboPost(
                id: id, author: 'Author $id', text: 'Reply', retweet: original)
        ],
        buildPost: (post) => PostCard(post: post),
        readingKey: ValueKey<String>.new)));
    final group = find.byType(GroupedRepostCard);
    expect(
        find.descendant(of: group, matching: find.byType(Card)), findsNothing);
    final bounds = tester.getRect(find.byType(Scaffold));
    expect(tester.getSize(group).width, bounds.width);
    final quote =
        find.byWidgetPredicate((w) => w is Material && w.child is PostCard);
    final shape =
        tester.widget<Material>(quote).shape as RoundedRectangleBorder;
    expect(appInnerRadius, 12);
    expect(shape.borderRadius, BorderRadius.circular(appInnerRadius));
    for (final part in [find.byType(OverflowBar), quote]) {
      final rect = tester.getRect(part);
      expect(rect.left - bounds.left, 16);
      expect(bounds.right - rect.right, 16);
    }
  });
}
