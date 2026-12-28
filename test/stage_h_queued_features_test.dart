import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/rendering.dart' show BackdropFilterLayer;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/home_top_bar_glass_settings.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/navigation/scroll_chrome_scaffold.dart';
import 'package:flutterweibo/performance/background_work.dart';
import 'package:flutterweibo/profile/profile_cache.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/profile/profile_section_view.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/ui/app_glass.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/reading/reading_position.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';

Widget stageHApp(Widget home, {Locale locale = const Locale('en')}) =>
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 200 && !ready(); attempt++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
  }
  expect(ready(), isTrue);
}

Map<String, dynamic> userProfileResponse({bool withVideo = false}) => {
      'ok': 1,
      'data': {
        'userInfo': {'id': 2, 'screen_name': 'Author'},
        'tabsInfo': {
          'tabs': [
            {'title': 'Posts', 'tab_type': 'weibo', 'containerid': 'posts'},
            if (withVideo)
              {
                'title': 'Video',
                'tab_type': 'cardlist',
                'containerid': '231567123'
              },
          ]
        },
      }
    };

Map<String, dynamic> timelinePost(int id, String text, int day,
        {bool pinned = false}) =>
    {
      'idstr': '$id',
      'text': text,
      'created_at': 'Wed Dec ${'$day'.padLeft(2, '0')} 09:00:00 +0800 2026',
      'user': {'id': 2, 'screen_name': 'Author'},
      if (pinned) 'isTop': true,
    };

ClientShell testShell({
  required ClientShellPreferences preferences,
  required List<int?> selected,
  required Set<int> built,
  String? owner = '42',
  Map<int, HomeBoard> boards = homeBoards,
  bool catalogPending = false,
}) =>
    ClientShell(
      preferences: preferences,
      homeFeedOwner: owner,
      homeBoardCatalogPending: catalogPending,
      boards: boards,
      accountStatus: 'Connected',
      authenticated: owner != null,
      onFeedSelected: selected.add,
      onLogin: () {},
      onSearch: (_, __) {},
      onProfile: () {},
      onClearSession: () async {},
      feedBuilder: (id, controller) {
        built.add(id);
        return ListView(
          key: ValueKey('feed-$id'),
          controller: controller,
          children: [
            Builder(
                builder: (context) => SizedBox(
                      key: const ValueKey('test-content-inset'),
                      height: ClientShell.homeFeedTopInsetOf(context),
                    )),
            for (var row = 0; row < 30; row++)
              SizedBox(height: 80, child: Text('Board $id row $row')),
          ],
        );
      },
    );

void main() {
  testWidgets(
      'P-RESUME work is staggered and a cancelled cycle never runs later slots',
      (tester) async {
    final calls = <String>[];
    final work = ForegroundResumeWork();
    void start() => work.start(
          recheck: () => calls.add('account'),
          unread: () => calls.add('unread'),
          notificationSettings: () => calls.add('settings'),
          discoverBoards: () => calls.add('boards'),
        );
    start();
    await tester.pump(const Duration(milliseconds: 899));
    expect(calls, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.idle();
    expect(calls, ['account']);
    work.cancel();
    await tester.pump(const Duration(seconds: 3));
    expect(calls, ['account']);
    calls.clear();
    start();
    for (final (elapsed, expected) in [
      (900, ['account']),
      (600, ['account', 'unread']),
      (600, ['account', 'unread', 'settings']),
      (600, ['account', 'unread', 'settings', 'boards']),
    ]) {
      await tester.pump(Duration(milliseconds: elapsed));
      await tester.idle();
      expect(calls, expected);
    }
    work.cancel();
  });

  test('P0-VID merges mobile IDs and legacy same-label video tabs', () {
    expect(
      parseMobileProfileSections([
        {
          'tabKey': 'video_owner',
          'tab_type': 'cardlist',
          'containerid': 'opaque',
          'title': '视频'
        },
        {'tab_type': 'cardlist', 'containerid': '231522123', 'title': '视频'},
        {'tabKey': 'weibo_video', 'containerid': '231567123', 'title': '视频'},
      ]).map((section) => section.id),
      ['newVideo'],
    );
    const desktop =
        ProfileSection(id: 'newVideo', label: 'Video', desktopName: 'video');
    final result = mergeProfileSections(
      const [
        ProfileSection(id: 'legacy', label: ' VIDEO ', container: 'legacy')
      ],
      const [desktop],
    );
    expect(result.map((section) => section.id), ['newVideo']);
  });

  test(
      'P0-VID a legacy cached catalogue keeps the existing mobile video source',
      () {
    const desktopCopy =
        ProfileSection(id: 'newVideo', label: '视频', desktopName: 'video');
    const mobileCopy = ProfileSection(
        id: '231567123',
        label: '视频',
        container: '231567123',
        filters: [
          ProfileSection(
              id: '231567123:filter:sub', label: 'Sub', container: 'sub'),
        ]);
    for (final desktop in [
      const <ProfileSection>[],
      [desktopCopy]
    ]) {
      final merged = mergeProfileSections([desktopCopy, mobileCopy], desktop);
      expect(merged.single.id, 'newVideo');
      expect(merged.single.container, '231567123');
      expect(merged.single.filters.single.id, 'newVideo:filter:sub');
    }
  });

  test('F16 desktop album and mobile cards retain each original post ID',
      () async {
    final api = ProfileSectionsApi(getJson: (uri) async {
      final rows = [
        {'pic_big': 'https://wx1.sinaimg.cn/large/one.jpg', 'mid': '101'},
        {
          'mid': 102,
          'card_group': [
            {'pic_big': 'https://wx1.sinaimg.cn/large/two.jpg'}
          ]
        },
        {
          'pic_big': 'https://wx1.sinaimg.cn/large/three.jpg',
          'mblogid': '../bad'
        },
      ];
      return {
        'ok': 1,
        'data': {uri.host == 'm.weibo.cn' ? 'cards' : 'list': rows}
      };
    });
    for (final section in [
      const ProfileSection(id: 'album', label: 'Album'),
      const ProfileSection(id: 'album', label: 'Album', container: 'mobile'),
      const ProfileSection(
          id: 'albumDetail',
          label: 'Album',
          desktopName: 'albumDetail',
          container: 'desktop'),
    ]) {
      final page = await api.fetch('1', section);
      expect(
          page.images.map((image) => image.originPostId), ['101', '102', null]);
    }
  });

  test(
      'F15 older and pinned posts cannot replace the latest published post seen',
      () {
    WeiboPost post(String id, int day, {bool pinned = false}) => WeiboPost(
          id: id,
          author: 'Author',
          text: id,
          createdAt: DateTime.utc(2026, 12, day),
          pinned: pinned,
        );
    LatestSeenPost? anchor;
    for (final item in [
      post('10', 3),
      post('9', 2),
      post('8', 1),
      post('7', 5, pinned: true)
    ]) {
      final candidate = LatestSeenPost.fromPost(item);
      if (candidate != null && candidate.isNewerThan(anchor))
        anchor = candidate;
    }
    expect(anchor?.id, '10');
    expect(LatestSeenPost.fromPost(post('11', 4))!.isNewerThan(anchor), isTrue);
  });

  testWidgets(
      'P0-VID selected mobile video stays selected and mounted when desktop arrives',
      (tester) async {
    final desktop = Completer<Map<String, dynamic>>();
    var videoRequests = 0;
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/profile/info') return desktop.future;
      if (uri.host == 'weibo.com') return {'ok': 0};
      final container = uri.queryParameters['containerid'];
      if (container == null) return userProfileResponse(withVideo: true);
      return {
        'ok': 1,
        'data': {
          'statuses': [
            if (container.startsWith('231567')) ...[
              timelinePost(++videoRequests, 'Mobile video result', 3),
            ],
          ],
          'cards': [
            if (container.startsWith('231567'))
              {'mblog': timelinePost(videoRequests, 'Mobile video result', 3)},
          ],
        },
      };
    }

    await tester.pumpWidget(stageHApp(ProfilePage(uid: '2', getJson: get)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();
    expect(find.text('Mobile video result'), findsOneWidget);
    desktop.complete({
      'ok': 1,
      'data': {
        'user': {'id': 2},
        'tabList': [
          {'name': 'feed', 'tabName': 'Posts'},
          {'name': 'video', 'tabName': 'Video'},
          {'name': 'album', 'tabName': 'Album'},
        ],
      },
    });
    await tester.pumpAndSettle();
    expect(find.text('Video'), findsOneWidget);
    expect(find.text('Mobile video result'), findsOneWidget);
    expect((() {
      final tabs = find.byType(HomeStyleTabs<String>);
      final widget = tester.widget<HomeStyleTabs<String>>(tabs);
      return widget.labels.keys.toList().indexOf(widget.selected);
    })(), 1);
    expect(videoRequests, 1);
  });

  testWidgets(
      'F16 album long-press and gallery HUD open the current original post',
      (tester) async {
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path != '/ajax/profile/getImageWall') return {'ok': 0};
      return {
        'ok': 1,
        'data': {
          'list': [
            for (final (name, id) in [
              ('one', '101'),
              ('two', '102'),
              ('three', null)
            ])
              {'pic_big': 'https://wx1.sinaimg.cn/large/$name.jpg', 'mid': id},
          ],
        },
      };
    }

    final api = ProfileSectionsApi(getJson: get);
    const section = ProfileSection(id: 'album', label: 'Album');
    final page = await api.fetch('2', section);
    expect(
        ProfileCache.decodePage(ProfileCache.encodePage(page))!
            .images
            .map((image) => image.originPostId),
        ['101', '102', null]);

    await tester.pumpWidget(stageHApp(ProfileSectionPageView(
      uid: '2',
      section: section,
      getJson: get,
    )));
    await tester.pumpAndSettle();
    final thumbnails = find.descendant(
        of: find.byType(SliverGrid), matching: find.byType(InkWell));
    await tester.longPress(thumbnails.first);
    await tester.pumpAndSettle();
    expect(find.text('View full image'), findsOneWidget);
    expect(find.text('Save image'), findsOneWidget);
    await tester.tap(find.text('View original post'));
    await tester.pumpAndSettle();
    expect(
        tester.widget<PostDetailPage>(find.byType(PostDetailPage)).initial.id,
        '101');
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    await tester.tap(thumbnails.first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('View original post'), findsOneWidget);
    final viewer = find.descendant(
        of: find.byType(ImageViewer), matching: find.byType(PageView));
    await tester.fling(viewer, const Offset(-600, 0), 1100);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View original post'));
    await tester.pumpAndSettle();
    expect(
        tester.widget<PostDetailPage>(find.byType(PostDetailPage)).initial.id,
        '102');
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.fling(viewer, const Offset(-600, 0), 1100);
    await tester.pumpAndSettle();
    expect(find.byTooltip('View original post'), findsNothing);
  });

  testWidgets(
      'F15 preserves A after visiting C, jumps through pagination, and advances the following visit',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('stage-h-seen-')))!;
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    var visit = 1;
    var jumpRequests = 0;
    bool waitingForJump = false;
    final a = timelinePost(10, 'Anchor A', 3);
    final b = timelinePost(9, 'Older B', 2);
    final c = timelinePost(8, 'Older C', 1);
    final x = timelinePost(12, 'Newest X', 5);
    final y = timelinePost(11, 'Newer Y', 4);
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.host != 'm.weibo.cn') return {'ok': 0};
      if (!uri.queryParameters.containsKey('containerid'))
        return userProfileResponse();
      final laterPage = uri.queryParameters.containsKey('since_id');
      if (laterPage) {
        expect(waitingForJump, isTrue);
        jumpRequests++;
      }
      final posts = switch (visit) {
        1 => [timelinePost(4, 'Pinned headline', 1, pinned: true), a, b, c],
        2 when laterPage => [a, b, c],
        2 => [
            x,
            y,
            for (var i = 0; i < 12; i++)
              timelinePost(100 + i,
                  'Additional timeline post $i\nLine two\nLine three', 4)
          ],
        _ => [x, y, a, b, c],
      };
      return {
        'ok': 1,
        'data': {
          'statuses': posts,
          if (visit == 2 && !laterPage) 'cardlistInfo': {'since_id': 'next'},
        },
      };
    }

    Finder post(String id) =>
        find.byWidgetPredicate((w) => w is PostCard && w.post.id == id);
    Future<void> open() async {
      await tester.pumpWidget(stageHApp(ReadingScope(
        store: store,
        child: ProfilePage(key: ValueKey(visit), uid: '2', getJson: get),
      )));
      await waitFor(
          tester,
          () =>
              find.byType(PostCard).evaluate().isNotEmpty &&
              find.byType(LinearProgressIndicator).evaluate().isEmpty);
      await tester.pumpAndSettle();
    }

    await open();
    await tester.scrollUntilVisible(post('8'), 220,
        scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(post('8').hitTestable(), findsOneWidget);

    final snapshots = <Map<String, dynamic>>[];
    store
        .loadSharedSnapshot('1', 'profile:2:reading-latest-seen')
        .then(snapshots.add);
    await waitFor(tester, () => snapshots.isNotEmpty);
    expect(snapshots.single['id'], '10');

    visit = 2;
    ProfileMemoryCache.clear();
    await open();
    await waitFor(
        tester, () => find.text('Last seen: Anchor A').evaluate().isNotEmpty);
    expect(jumpRequests, 0);
    waitingForJump = true;
    await tester.tap(find.text('Jump'));
    for (var frame = 0;
        frame < 100 && post('10').hitTestable().evaluate().isEmpty;
        frame++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    await tester.pumpAndSettle();
    expect(jumpRequests, 1);
    expect(post('10').hitTestable(), findsOneWidget);
    expect(find.text('Last seen: Anchor A'), findsNothing);

    visit = 3;
    ProfileMemoryCache.clear();
    await open();
    expect(find.text('Jump'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    Map<String, dynamic>? current;
    store
        .loadSharedSnapshot('1', 'profile:2:reading-latest-seen')
        .then((value) => current = value);
    await waitFor(tester, () => current != null);
    expect(current!['id'], '12');
    store.owner.value = '5';
    Map<String, dynamic>? other;
    store
        .loadSharedSnapshot('5', 'profile:2:reading-latest-seen')
        .then((value) => other = value);
    await waitFor(tester, () => other != null);
    expect(other, isEmpty);
    await tester.runAsync(() async {
      await store.close();
      await dir.delete(recursive: true);
    });
  });

  testWidgets(
      'F17 a pinned second board is saved per owner and is the only cold-start feed',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final selected = <int?>[], built = <int>{};
    Future<void> open({String? owner = '42'}) async {
      final preferences = await ClientShellPreferences.load();
      await tester.pumpWidget(stageHApp(testShell(
        preferences: preferences,
        selected: selected,
        built: built,
        owner: owner,
      )));
      await tester.pumpAndSettle();
    }

    await open();
    await tester.tap(find.byKey(const ValueKey('home-feed-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-default-following')));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<IconButton>(
                find.byKey(const ValueKey('home-default-following')))
            .isSelected,
        isTrue);
    expect(selected.last, 3);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    Finder tile(String board) => find.byKey(ValueKey('home-board-$board'));
    expect(
        find.descendant(
            of: tile('following'), matching: find.byIcon(Icons.star_rounded)),
        findsOneWidget);
    expect(
        tester.widget<Semantics>(tile('latest')).properties.selected, isTrue);
    expect(tester.widget<Semantics>(tile('following')).properties.selected,
        isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    selected.clear();
    built.clear();

    await open();
    expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.initialPage,
        1);
    expect(selected.whereType<int>(), [2]);
    expect(built, {2});
    await tester.fling(
        find.byKey(const ValueKey('feed-2')), const Offset(500, 0), 1000);
    await tester.pumpAndSettle();
    expect(selected.last, 3);
    expect(built, {2, 3});
    await tester.fling(
        find.byKey(const ValueKey('feed-3')), const Offset(-500, 0), 1000);
    await tester.pumpAndSettle();
    await tester.fling(
        find.byKey(const ValueKey('feed-2')), const Offset(-500, 0), 1000);
    await tester.pumpAndSettle();
    expect(selected.last, 0);
    expect(built, {0, 2, 3});

    await tester.pumpWidget(const SizedBox.shrink());
    await open(owner: '99');
    expect(selected.last, 3);
  });

  testWidgets('F17 waits for a saved custom default before loading any board',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.home_boards': '["latest","mobile-group:1234"]',
      'weibo.appearance.home_default_boards': '{"42":"mobile-group:1234"}',
    });
    final preferences = await ClientShellPreferences.load();
    final selected = <int?>[], built = <int>{};
    await tester.pumpWidget(stageHApp(testShell(
      preferences: preferences,
      selected: selected,
      built: built,
      catalogPending: true,
    )));
    await tester.pumpAndSettle();
    expect(built, isEmpty);
    expect(selected.whereType<int>(), isEmpty);
    await tester.pumpWidget(stageHApp(testShell(
      preferences: preferences,
      selected: selected,
      built: built,
      boards: {
        ...homeBoards,
        100: const HomeBoard(
            'mobile-group:1234', 'Group', HomeSource.mobileGroup, '1234')
      },
    )));
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 1);
    expect(built, {100});
    expect(selected.whereType<int>(), [100]);
  });

  testWidgets(
      'F17 settings can choose a guest default and unpinning it falls back',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final selected = <int?>[], built = <int>{};
    Future<void> open() async {
      final preferences = await ClientShellPreferences.load();
      await tester.pumpWidget(stageHApp(testShell(
        preferences: preferences,
        selected: selected,
        built: built,
        owner: null,
      )));
      await tester.pumpAndSettle();
    }

    await open();
    tester
        .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation))
        .onDestinationSelected(4);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    final setting = find.widgetWithText(AppRow, 'Default home board');
    await tester.scrollUntilVisible(setting, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(setting);
    await tester.pumpAndSettle();
    await tester.tap(setting);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('Following'),
    ));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    built.clear();
    await open();
    expect(selected.last, 2);
    expect(built, {2});
    await tester.tap(find.byKey(const ValueKey('home-feed-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    final remove = find.descendant(
      of: find.byKey(const ValueKey('home-pin-following')),
      matching: find.byIcon(Icons.close_rounded),
    );
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(selected.last, 3);
    expect(
        (await const FlutterSecureStorage()
            .read(key: 'weibo.appearance.home_default_boards')),
        '{"guest":"latest"}');
  });

  testWidgets('U17 toggle updates the Home glass and the persisted preference',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await HomeTopBarGlassSettings.load();
    final preferences = await ClientShellPreferences.load();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 24),
          viewPadding: const EdgeInsets.only(top: 24),
        ),
        child: child!,
      ),
      home: testShell(preferences: preferences, selected: [], built: {}),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(AppGlassBar), findsOneWidget);
    final inset = find.byKey(const ValueKey('test-content-inset'));
    expect(tester.getSize(inset).height,
        24 + TopBarMetrics.of(tester.element(inset)).outerToolbarHeight);
    expect(tester.getTopLeft(inset).dy, 0);
    expect(
        tester
            .widget<ScrollChromeScaffold>(find.byType(ScrollChromeScaffold))
            .extendBodyBehindAppBar,
        isTrue);

    final nav = tester
        .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation));
    nav.onDestinationSelected(4);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    final toggle = find.text('Translucent glass top bar');
    await tester.ensureVisible(toggle);
    await Scrollable.ensureVisible(tester.element(toggle), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(HomeTopBarGlassSettings.enabled.value, isFalse);
    await HomeTopBarGlassSettings.load();
    expect(HomeTopBarGlassSettings.enabled.value, isFalse);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    tester
        .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation))
        .onDestinationSelected(0);
    await tester.pumpAndSettle();
    expect(find.byType(AppGlassBar), findsNothing);
    expect(tester.getSize(inset).height,
        TopBarMetrics.of(tester.element(inset)).outerToolbarHeight);
    expect(tester.getTopLeft(inset).dy, 24);
    await HomeTopBarGlassSettings.setEnabled(true);
  });

  testWidgets('U17 completely hidden top chrome has zero backdrop paint layers',
      (tester) async {
    Future<void> show(bool hidden) async {
      await tester.pumpWidget(stageHApp(ScrollChromeScaffold(
        hidden: hidden,
        scope: 'home',
        extendBody: true,
        extendBodyBehindAppBar: true,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: ClipRect(
              child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: const ColoredBox(color: Color(0x88000000)),
          )),
        ),
        body: const ColoredBox(color: Colors.white),
      )));
      await tester.pumpAndSettle();
    }

    await show(false);
    expect(tester.layers.whereType<BackdropFilterLayer>(), hasLength(1));
    await show(true);
    expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);
    expect(find.byType(BackdropFilter, skipOffstage: false), findsOneWidget);
    await show(false);
    expect(tester.layers.whereType<BackdropFilterLayer>(), hasLength(1));
  });

  testWidgets('U18 global search scope tabs are below the search input',
      (tester) async {
    Future<Map<String, dynamic>> get(Uri _) async => {'ok': 0};
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(stageHApp(SearchPage(
      api: SearchApi(getJson: get, readHistory: () async => []),
      detailApi: PostDetailApi(getJson: get),
    )));
    await tester.pump();
    final tabs = find.byType(HomeStyleTabs<SearchKind>);
    final input = find.byType(TextField);
    expect(tabs, findsOneWidget);
    expect(tester.getTopLeft(tabs).dy,
        greaterThan(tester.getBottomLeft(input).dy));
    expect(find.byIcon(Icons.arrow_drop_down), findsNothing);
    expect(find.byIcon(Icons.search), findsOneWidget);
    for (final label in [
      'All',
      'Live',
      'People',
      'Images',
      'Videos',
      'Following',
      'Popular',
      'Topics',
      'Super Topics',
      'Local'
    ]) {
      expect(find.descendant(of: tabs, matching: find.text(label)),
          findsOneWidget);
    }
    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    expect(tester.widget<HomeStyleTabs<SearchKind>>(tabs).selected,
        SearchKind.users);
    await tester.ensureVisible(find.text('Following'));
    await tester.tap(find.text('Following').hitTestable());
    await tester.pumpAndSettle();
    expect(tester.widget<HomeStyleTabs<SearchKind>>(tabs).selected,
        SearchKind.following);

    await tester.pumpWidget(stageHApp(SearchPage(
      key: const ValueKey('profile-search'),
      api: SearchApi(getJson: get, profileUid: '2'),
      detailApi: PostDetailApi(getJson: get),
    )));
    await tester.pump();
    expect(tabs, findsNothing);
    expect(input, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final (locale, dark, black, scale) in [
    (const Locale('en'), Brightness.light, false, 1.8),
    (const Locale('zh'), Brightness.dark, false, 2.0),
    (const Locale('en'), Brightness.dark, true, 2.0),
  ]) {
    testWidgets(
        'U18 $locale $dark pureBlack=$black remains usable at ${scale}x with reduced effects',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<Map<String, dynamic>> get(Uri _) async => {'ok': 0};
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        theme: buildAppTheme(dark, pureBlack: black),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
            accessibleNavigation: true,
          ),
          child:
              GlassAccessibilityScope(reduceTransparency: true, child: child!),
        ),
        home: SearchPage(
          api: SearchApi(getJson: get, readHistory: () async => []),
          detailApi: PostDetailApi(getJson: get),
        ),
      ));
      await tester.pumpAndSettle();
      final tabs = find.byType(HomeStyleTabs<SearchKind>);
      expect(
        find.descendant(of: tabs, matching: find.byType(SingleChildScrollView)),
        findsOneWidget,
      );
      expect(appGlassQuality(tester.element(tabs)), GlassQuality.minimal);
      expect(find.descendant(of: tabs, matching: find.byType(GlassContainer)),
          findsNothing);
      final first = find.text(locale.languageCode == 'en' ? 'People' : '用户');
      await tester.ensureVisible(first);
      await tester.tap(first.hitTestable());
      await tester.pumpAndSettle();
      expect(tester.widget<HomeStyleTabs<SearchKind>>(tabs).selected,
          SearchKind.users);
      expect(tester.takeException(), isNull);
    });
  }
}
