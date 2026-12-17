import 'package:flutterweibo/detail/drafts_box_page.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutter/services.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/feed/repost_grouping_settings.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/search/search_history_store.dart';
import 'package:flutterweibo/feed/timeline_image_settings.dart';
import 'package:flutterweibo/messages/chat_links.dart';
import 'package:flutterweibo/reading/reading_text_settings.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/supertopics/followed_supertopics_strip.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';

Widget app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

class _MemoryReadingStore extends ReadingStore {
  _MemoryReadingStore(this.posts);
  final List<WeiboPost> posts;

  @override
  Future<Map<String, dynamic>> loadLatest(String uid) async => {
        'posts': posts.map(postToSnapshot).toList(),
        'anchor': posts[14].id,
      };

  @override
  Future<void> saveLatest(String uid, Map<String, dynamic> snapshot) async {}

  @override
  Future<void> saveAnchor(String uid, String id) async {}
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('U07 compose is destination 2 and preserves the active page',
      (tester) async {
    var composed = 0;
    await tester.pumpWidget(app(ClientShell(
      feedBuilder: (_, __) => const Text('Feed'),
      onFeedSelected: (_) {},
      accountStatus: 'Signed in',
      authenticated: true,
      onLogin: () {},
      onSearch: (_, __) {},
      onProfile: () {},
      onClearSession: () async {},
      onCompose: () => composed++,
    )));
    await tester.pumpAndSettle();
    GlassBottomNavigation bar() =>
        tester.widget(find.byType(GlassBottomNavigation));
    expect(bar().destinations.length, 5);
    expect(find.text('我的'), findsNothing);
    await tester.tap(find.descendant(
        of: find.byType(GlassBottomNavigation),
        matching: find.byTooltip('我的')));
    await tester.pumpAndSettle();
    expect(bar().selectedIndex, 4);
    await tester.tap(find.descendant(
        of: find.byType(GlassBottomNavigation),
        matching: find.byIcon(Icons.add)));
    await tester.pumpAndSettle();
    expect(composed, 1);
    expect(bar().selectedIndex, 4);
  });

  testWidgets('new post always exposes the drafts box', (tester) async {
    final store = DraftsBoxStore(const FlutterSecureStorage());
    addTearDown(store.dispose);
    await tester.pumpWidget(app(ActionComposer(
      title: Copy.newPost,
      original: const OriginalPostDraft(),
      draftsBox: store,
      draftOwner: '1',
      sendOriginal: (_) async {},
    )));
    await tester.pumpAndSettle();
    final drafts = find.byTooltip('草稿箱');
    expect(drafts, findsOneWidget);
    expect(find.descendant(of: drafts, matching: find.byType(Badge)),
        findsNothing);
    await tester.tap(drafts);
    await tester.pumpAndSettle();
    expect(find.byType(DraftsBoxPage), findsOneWidget);
  });

  testWidgets('U06 visibility and publish are above the editor counter',
      (tester) async {
    await tester.pumpWidget(app(ActionComposer(
      title: 'Compose',
      original: const OriginalPostDraft(),
      store: OriginalPostDraftStore(const FlutterSecureStorage(), '1'),
      sendOriginal: (_) async {},
    )));
    final toolbar = find.byType(AppBar);
    expect(find.descendant(of: toolbar, matching: find.text('公开')),
        findsOneWidget);
    expect(
        find.descendant(
            of: toolbar, matching: find.byKey(const Key('composer-send'))),
        findsOneWidget);
    final counter = find.text('0/2000');
    expect(tester.getCenter(counter).dy,
        closeTo(tester.getCenter(find.byIcon(Icons.alternate_email)).dy, 1));
  });

  testWidgets('U06/U11 over-limit input stays visible and cannot send',
      (tester) async {
    final feedback = <Object?>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') feedback.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    var sent = false;
    await tester.pumpWidget(app(ActionComposer(
      title: 'Compose',
      send: (_) async => sent = true,
    )));
    await tester.enterText(find.byType(TextField), '文' * 2001);
    await tester.pump();
    final counter = find.text('2001/2000');
    expect(counter, findsOneWidget);
    final theme = Theme.of(tester.element(counter));
    expect(tester.widget<Text>(counter).style?.color, theme.colorScheme.error);
    expect(feedback, isEmpty);
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pump();
    expect(sent, isFalse);
    expect(feedback, ['HapticFeedbackType.heavyImpact']);
  });

  testWidgets('U09 soft tiles follow light, neutral dark and AMOLED palettes',
      (tester) async {
    final boards = homeBoards.values.take(6).toList();
    final pinned = boards.take(3).toList();
    for (final theme in [
      buildAppTheme(Brightness.light),
      buildAppTheme(Brightness.dark),
      buildAppTheme(Brightness.dark, pureBlack: true),
    ]) {
      await tester.pumpWidget(app(Theme(
        data: theme,
        child: Scaffold(
          body: HomeBoardPanel(
            boards: boards,
            pinned: pinned,
            selected: 'latest',
            editing: false,
            onToggleEditing: () {},
            onBoardPressed: (_) {},
            onReorder: (_, __) {},
          ),
        ),
      )));
      await tester.pumpAndSettle();
      Finder tile(String board) => find.byKey(ValueKey('home-board-$board'));
      BoxDecoration decoration(String board) => tester
          .widget<Container>(
            find.descendant(of: tile(board), matching: find.byType(Container)),
          )
          .decoration! as BoxDecoration;
      final active = decoration('latest');
      final optional = decoration('hot');
      expect(active.color, theme.colorScheme.primary.withValues(alpha: .14));
      expect(optional.color, theme.colorScheme.surfaceContainerHighest);
      expect(optional.borderRadius, BorderRadius.circular(12));
      expect(optional.border, isNull);
      final label = tester.widget<Text>(
          find.descendant(of: tile('latest'), matching: find.byType(Text)));
      expect(label.style?.color, theme.colorScheme.primary);
      expect(label.style?.fontWeight, FontWeight.w600);
    }
  });

  testWidgets('U09 pinned rows reorder vertically using their leading handles',
      (tester) async {
    tester.view.physicalSize = const Size(350, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final pinned = homeBoards.values.take(5).toList();
    (int, int)? reordered;
    await tester.pumpWidget(app(Scaffold(
        body: HomeBoardPanel(
      boards: pinned,
      pinned: pinned,
      selected: pinned.first.key,
      editing: true,
      onToggleEditing: () {},
      onBoardPressed: (_) {},
      onReorder: (from, to) => reordered = (from, to),
    ))));
    final first = find.byKey(ValueKey('home-pin-${pinned.first.key}'));
    final last = find.byKey(ValueKey('home-pin-${pinned.last.key}'));
    expect(
        tester.getTopLeft(last).dy, greaterThan(tester.getTopLeft(first).dy));
    expect(tester.getRect(last).left, tester.getRect(first).left);
    expect(tester.getSize(last).width, tester.getSize(first).width);
    final handle = find.descendant(
        of: first, matching: find.byType(ReorderableDragStartListener));
    final start = tester.getCenter(handle);
    final destination = Offset(start.dx, tester.getRect(last).bottom);
    final gesture = await tester.startGesture(start);
    for (var step = 1; step <= 16; step++) {
      await gesture.moveTo(Offset.lerp(start, destination, step / 16)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(reordered, (0, pinned.length - 1));
  });

  test('F01 recognizes the first supported post link and resolves base62', () {
    expect(
        firstSharedWeiboPost(
            'https://weibo.com/u/123 来看看 https://www.weibo.com/12/1a0001。 '
            'https://m.weibo.cn/status/5101234567890123'),
        (id: '720000001', slug: '1a0001'));
    expect(firstSharedWeiboPost('https://weibo.com/12/5101234567890123')?.id,
        '5101234567890123');
    expect(firstSharedWeiboPost('https://example.com/detail/123'), isNull);
    expect(
        firstSharedWeiboPost(
                'https://m.weibo.cn/detail/%FF https://m.weibo.cn/detail/123')
            ?.id,
        '123');
  });

  testWidgets('F01 a pasted link opens detail by tap or keyboard search',
      (tester) async {
    final requests = <Uri>[];
    Future<Map<String, dynamic>> getJson(Uri uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {'id': '123', 'text': 'Direct result', 'data': []}
      };
    }

    await tester.pumpWidget(app(SearchPage(
      api: SearchApi(getJson: getJson),
      detailApi: PostDetailApi(getJson: getJson),
    )));
    await tester.enterText(
        find.byType(TextField), '来看看 https://m.weibo.cn/status/123');
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.text('打开微博正文'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.tap(find.text('打开微博正文'));
    await tester.pumpAndSettle();
    expect(find.byType(PostDetailPage), findsOneWidget);
    expect(
        requests
            .where((uri) => uri.path == '/statuses/show')
            .single
            .queryParameters['id'],
        '123');
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField), 'https://weibo.com/1/1a0001');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(
        requests
            .where((uri) => uri.path == '/statuses/show')
            .last
            .queryParameters['id'],
        '720000001');
  });

  testWidgets(
      'F02 groups only adjacent reposts and supports temporary expansion',
      (tester) async {
    const original =
        WeiboPost(id: '70', author: 'Original author', text: 'Shared body');
    final posts = [
      for (var id = 1; id <= 4; id++)
        WeiboPost(
            id: '$id',
            author: 'Author $id',
            text: 'Comment $id',
            retweet: id == 3 ? null : original),
    ];
    final requested = <String>[];
    final detailApi = PostDetailApi(getJson: (uri) async {
      final id = uri.queryParameters['id'];
      if (uri.path == '/statuses/show' && id != null) {
        requested.add(id);
        return {
          'ok': 1,
          'data': {'id': id, 'text': 'Detail $id'}
        };
      }
      return {
        'ok': 1,
        'data': {'data': [], 'max_id': 0}
      };
    });
    final controller =
        FeedController(load: (_) async => FeedPage(posts: posts));
    await controller.refresh();
    addTearDown(controller.dispose);
    await tester.pumpWidget(app(Scaffold(
        body: FeedList(
      controller: controller,
      storageKey: 'grouped',
      detailApi: detailApi,
      hasSession: true,
      onOpenSession: () {},
    ))));
    final groupedCards = find.descendant(
        of: find.byKey(const ValueKey('grouped-repost-1')),
        matching: find.byType(PostCard));
    expect(tester.widget<PostCard>(groupedCards).showBottomDivider, isFalse);
    expect(find.text('2 人连续转发了同一条微博'), findsOneWidget);
    expect(find.text('Comment 1'), findsOneWidget);
    expect(find.text('Comment 2'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('grouped-repost-1')),
            matching: find.text('Shared body')),
        findsOneWidget);
    for (final (label, id) in [('Comment 2', '2'), ('Shared body', '70')]) {
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('grouped-repost-1')),
          matching: find.text(label)));
      await tester.pumpAndSettle();
      expect(find.byType(PostDetailPage), findsOneWidget);
      expect(requested.last, id);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('展开单看'));
    await tester.pump();
    expect(groupedCards, findsNWidgets(2));
    expect(
        tester
            .widgetList<PostCard>(groupedCards)
            .map((card) => card.showBottomDivider),
        everyElement(isFalse));
    expect(find.text('合并'), findsOneWidget);
    expect(find.byKey(const ValueKey('grouped-repost-4')), findsNothing);
    addTearDown(() => RepostGroupingSettings.setEnabled(true));
    await RepostGroupingSettings.setEnabled(false);
    await RepostGroupingSettings.load();
    await tester.pumpAndSettle();
    expect(find.text('合并'), findsNothing);
    expect(find.text('2 人连续转发了同一条微博'), findsNothing);
  });

  testWidgets('U10 real reading controls clear the shell bar and safe area',
      (tester) async {
    final posts = [
      for (var id = 30; id >= 1; id--)
        WeiboPost(id: '$id', author: 'Author', text: 'Post $id'),
    ];
    final store = _MemoryReadingStore(posts);
    final controller = FeedController(
        readingStore: store, load: (_) async => FeedPage(posts: posts));
    addTearDown(store.dispose);
    addTearDown(controller.dispose);
    await controller.restoreTimeline('1');
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(app(Scaffold(
        body: FeedList(
      controller: controller,
      storageKey: 'reading',
      hasSession: true,
      onOpenSession: () {},
      scrollController: scroll,
      bottomOverlayClearance: 110,
    ))));
    await tester.pumpAndSettle();
    final newer = find.widgetWithText(ReadingFeedButton, '查看新微博');
    final returning = find.widgetWithText(ReadingFeedButton, '回到刚才');
    expect(newer, findsNothing);
    scrollControllerToTop(scroll);
    await tester.pumpAndSettle();
    final bounds = tester.getRect(returning);
    expect(bounds.right, 784);
    expect(bounds.bottom, lessThanOrEqualTo(490));
    expect(bounds.bottom, greaterThan(430));
    expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    await tester.pump(const Duration(seconds: 8));
    expect(returning, findsNothing);
  });

  testWidgets('U11 pull feedback occurs once at the armed threshold',
      (tester) async {
    final feedback = <Object?>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') feedback.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    var refreshed = 0;
    await tester.pumpWidget(app(Scaffold(
        body: AppRefreshIndicator(
      onRefresh: () async => refreshed++,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [SizedBox(height: 800, child: Text('Feed'))],
      ),
    ))));
    final target = find.byType(ListView);
    final gesture = await tester
        .startGesture(tester.getCenter(target) - const Offset(0, 150));
    await gesture.moveBy(const Offset(0, 45));
    await tester.pump();
    expect(feedback, isEmpty);
    await gesture.moveBy(const Offset(0, 250));
    await tester.pump();
    expect(feedback, ['HapticFeedbackType.lightImpact']);
    expect(refreshed, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(refreshed, 1);
    expect(feedback, hasLength(1));
  });

  testWidgets(
      'U11 feedback tiers follow the persisted setting with accessible navigation',
      (tester) async {
    final feedback = <Object?>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') feedback.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.runAsync(AppHaptics.load);
    await tester.pumpWidget(app(const Scaffold(body: Text('Feedback'))));
    final context = tester.element(find.text('Feedback'));
    await AppHaptics.selection(context);
    await AppHaptics.light(context);
    await AppHaptics.medium(context);
    await AppHaptics.heavy(context);
    expect(feedback, [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.mediumImpact',
      'HapticFeedbackType.heavyImpact'
    ]);
    await tester.runAsync(() async {
      await AppHaptics.setEnabled(false);
      await AppHaptics.load();
    });
    await AppHaptics.light(context);
    expect(feedback, hasLength(4));
    await tester.runAsync(() => AppHaptics.setEnabled(true));
    await tester.pumpWidget(app(Builder(
        builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
              child: const Scaffold(body: Text('Accessible')),
            ))));
    await AppHaptics.heavy(tester.element(find.text('Accessible')));
    expect(feedback, hasLength(5));
    expect(feedback.last, 'HapticFeedbackType.heavyImpact');
  });

  testWidgets('U08 settings expose font size and image choices inline',
      (tester) async {
    final textSettings = ReadingTextSettings();
    final images = TimelineImageSettings();
    addTearDown(textSettings.dispose);
    addTearDown(images.dispose);
    await tester.pumpWidget(ReadingTextScope(
        settings: textSettings,
        child: TimelineImageScope(
            settings: images,
            child: app(ClientShell(
              feedBuilder: (_, __) => const Text('Feed'),
              onFeedSelected: (_) {},
              accountStatus: 'Signed in',
              authenticated: true,
              onLogin: () {},
              onSearch: (_, __) {},
              onProfile: () {},
              onClearSession: () async {},
            )))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '搜索设置'), '字号');
    await tester.pumpAndSettle();
    expect(find.byType(AppSegmentedControl<ReadingTextSize>), findsOneWidget);
    await tester.tap(find.text('特大'));
    await tester.pumpAndSettle();
    expect(textSettings.value.name, 'extraLarge');
    await tester.enterText(find.widgetWithText(TextField, '搜索设置'), '自动加载高清大图');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppRow, '自动加载高清大图'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仅 Wi-Fi'));
    await tester.pumpAndSettle();
    expect(images.enabled(TimelineImageNetwork.wifi), isTrue);
    expect(images.enabled(TimelineImageNetwork.mobile), isFalse);
  });

  test('U08 clears guest and account search history only', () async {
    final store = SearchHistoryStore();
    addTearDown(store.dispose);
    final storage = const FlutterSecureStorage();
    await storage.write(key: 'weibo.keep', value: 'kept');
    await store.record(null, 'guest');
    await store.record('one', 'first account');
    await store.record('two', 'second account');
    await store.clearAll();
    expect(await store.read(null), isEmpty);
    expect(await store.read('one'), isEmpty);
    expect(await store.read('two'), isEmpty);
    expect(await storage.read(key: 'weibo.keep'), 'kept');
  });

  testWidgets('F03 feed header sits above posts and scrolls with the timeline',
      (tester) async {
    final controller = FeedController(
        load: (_) async => FeedPage(posts: [
              for (var i = 0; i < 20; i++)
                WeiboPost(id: '$i', author: 'Author', text: 'Timeline post $i'),
            ]));
    addTearDown(controller.dispose);
    await controller.refresh();
    await tester.pumpWidget(app(Scaffold(
        body: FeedList(
      controller: controller,
      storageKey: 'topics',
      hasSession: true,
      onOpenSession: () {},
      header: const SizedBox(
        height: 72,
        child: Center(child: Text('Followed topics header')),
      ),
    ))));
    final header = find.text('Followed topics header');
    expect(tester.getBottomLeft(header).dy,
        lessThan(tester.getTopLeft(find.text('Timeline post 0')).dy));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(header.hitTestable(), findsNothing);
  });

  testWidgets(
      'F03 followed strip fetches once per session, refreshes and opens topics',
      (tester) async {
    var calls = 0;
    String? opened;
    var all = false;
    final api = SuperTopicApi(getJson: (_) async {
      calls++;
      return {
        'ok': 1,
        'data': {
          'list': [
            {
              'oid': '100808abcdefabcdefabcdefabcdefabcdefab',
              'title': 'Topic',
              'checked_in': 0,
            },
          ]
        }
      };
    });
    Widget strip(int generation, int revision) => app(Scaffold(
            body: FollowedSuperTopicsStrip(
          load: () => api.followed(),
          session: ('1', generation, 0),
          refreshRevision: revision,
          onOpenSuperTopic: (id) => opened = id,
          onOpenAll: () => all = true,
        )));
    await tester.pumpWidget(strip(0, 0));
    await tester.pumpAndSettle();
    await tester.pumpWidget(strip(0, 0));
    await tester.pumpAndSettle();
    expect(calls, 1);
    final semantics = tester.ensureSemantics();
    try {
      expect(find.bySemanticsLabel('Topic，尚未签到'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
    await tester.tap(find.text('Topic'));
    await tester.tap(find.text('全部'));
    expect(opened, '100808abcdefabcdefabcdefabcdefabcdefab');
    expect(all, isTrue);
    await tester.pumpWidget(strip(0, 1));
    await tester.pumpAndSettle();
    await tester.pumpWidget(strip(1, 1));
    await tester.pumpAndSettle();
    expect(calls, 3);
  });
}
