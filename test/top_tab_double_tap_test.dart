import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/navigation/top_tab_double_tap_settings.dart';
import 'package:flutterweibo/profile/profile_chrome.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/ui/app_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppPreferencesStore.instance.resetForTest();
    FlutterSecureStorage.setMockInitialValues({});
    TopTabDoubleTapSettings.resetForTest();
  });

  tearDown(() {
    AppPreferencesStore.instance.resetForTest();
    FlutterSecureStorage.setMockInitialValues({});
    TopTabDoubleTapSettings.resetForTest();
  });

  testWidgets('profile tabs fade on overflow and reveal selection',
      (tester) async {
    Future<void> show(String selected, {bool short = false}) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: SizedBox(
                width: 420,
                child: ProfileTabStrip(
                  labels: short
                      ? const {'posts': 'Posts', 'album': 'Album'}
                      : const {
                          'posts': 'Posts',
                          'comments': 'Comments',
                          'likes': 'Likes',
                          'bookmarks': 'Bookmarks',
                          'album': 'Album',
                          'history': 'History',
                        },
                  selected: selected,
                  onSelected: (_) {},
                  trailing: AppChoiceMenuButton<String>(
                    compact: true,
                    maxWidth: 164,
                    displayLabel: 'All posts (10)',
                    value: 'all',
                    options: const [
                      AppChoiceOption(value: 'all', label: 'All posts')
                    ],
                    onChanged: (_) {},
                  ),
                ))),
      ));
      await tester.pumpAndSettle();
    }

    final fade = find.byKey(const ValueKey('profile-tabs-edge-fade'));
    final history = find.text('History');
    await show('posts');
    expect(tester.widget<ShaderMask>(fade).blendMode, BlendMode.dstIn);
    expect(history.hitTestable(), findsNothing);
    await tester.drag(fade, const Offset(-800, 0));
    await tester.pumpAndSettle();
    expect(history.hitTestable(), findsOneWidget);
    expect(fade, findsOneWidget);
    await tester.drag(fade, const Offset(800, 0));
    await tester.pumpAndSettle();
    expect(history.hitTestable(), findsNothing);
    await show('history');
    expect(history.hitTestable(), findsOneWidget);
    expect(tester.getRect(history).right,
        lessThanOrEqualTo(tester.getRect(fade).right));
    expect(tester.getRect(fade).right, lessThanOrEqualTo(420));
    await show('posts', short: true);
    expect(fade, findsNothing);
  });

  group('HomeStyleTabs double-tap detection', () {
    testWidgets('fires onDoubleTapSelected on double-tap including null key',
        (tester) async {
      var selected = null as String?;
      var doubleTaps = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => HomeStyleTabs<String?>(
                id: 'unit',
                labels: const {null: 'Chats', 'mentions': 'Mentions'},
                selected: selected,
                onSelected: (tab) => setState(() => selected = tab),
                onDoubleTapSelected: () => doubleTaps++,
              ),
            ),
          ),
        ),
      );

      // Single tap on selected null tab does not trigger.
      await tester.tap(find.text('Chats'));
      await tester.pump(const Duration(milliseconds: 80));
      expect(doubleTaps, 0);

      // Second tap within kDoubleTapTimeout triggers once.
      await tester.tap(find.text('Chats'));
      await tester.pump();
      expect(doubleTaps, 1);

      // Third tap starts a fresh sequence, does not trigger again immediately.
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Chats'));
      await tester.pump();
      expect(doubleTaps, 1);

      // Taps spaced longer than kDoubleTapTimeout do not trigger.
      await tester.pump(kDoubleTapTimeout + const Duration(milliseconds: 50));
      await tester.tap(find.text('Chats'));
      await tester.pump();
      expect(doubleTaps, 1);

      // Switching tabs resets tap tracking and has zero latency.
      await tester.tap(find.text('Mentions'));
      await tester.pump();
      expect(selected, 'mentions');
      expect(doubleTaps, 1);

      // First tap on newly-selected Mentions records the baseline tap.
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Mentions'));
      await tester.pump();
      expect(doubleTaps, 1);

      // Second tap on Mentions inside timeout triggers double-tap.
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Mentions'));
      await tester.pump();
      expect(doubleTaps, 2);
    });

    testWidgets('external selection change resets pending tap', (tester) async {
      var selected = 'a';
      var doubleTaps = 0;
      late void Function(VoidCallback) outerSetState;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                outerSetState = setState;
                return HomeStyleTabs<String>(
                  id: 'unit-ext',
                  labels: const {'a': 'Tab A', 'b': 'Tab B'},
                  selected: selected,
                  onSelected: (tab) => setState(() => selected = tab),
                  onDoubleTapSelected: () => doubleTaps++,
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Tab A'));
      await tester.pump(const Duration(milliseconds: 50));
      outerSetState(() => selected = 'b');
      await tester.pump();
      outerSetState(() => selected = 'a');
      await tester.pump(const Duration(milliseconds: 50));

      // First tap on Tab A after returning externally must not misfire.
      await tester.tap(find.text('Tab A'));
      await tester.pump();
      expect(doubleTaps, 0);
    });

    testWidgets('respects TopTabDoubleTapSettings.enabled', (tester) async {
      await TopTabDoubleTapSettings.setEnabled(false);
      var doubleTaps = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeStyleTabs<String>(
              id: 'unit-disabled',
              labels: const {'a': 'Tab A', 'b': 'Tab B'},
              selected: 'a',
              onSelected: (_) {},
              onDoubleTapSelected: () => doubleTaps++,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Tab A'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Tab A'));
      await tester.pump();
      expect(doubleTaps, 0);
    });
  });

  group('Top tab double-tap scroll to top across pages', () {
    testWidgets(
        'ClientShell scrolls Home & Messages lists and Settings mode controls scrolling and refresh',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ScrollController? homeScroll;
      ScrollController? chatsScroll;
      ScrollController? mentionsScroll;

      final refreshes = <String>[];
      Widget list(ScrollController? scroll, String label) =>
          AppRefreshIndicator(
            onRefresh: () async => refreshes.add(label),
            child: ListView.builder(
              controller: scroll,
              itemCount: 40,
              itemExtent: 80,
              itemBuilder: (_, i) => ListTile(title: Text('$label $i')),
            ),
          );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: ClientShell(
            feedBuilder: (id, scroll) {
              homeScroll ??= scroll;
              return list(scroll, 'Home');
            },
            onFeedSelected: (_) {},
            accountStatus: 'Tester',
            authenticated: true,
            onLogin: () {},
            onSearch: (_, __) {},
            onProfile: () {},
            onClearSession: () async {},
            chatsBuilder: (_, scroll, __) {
              chatsScroll = scroll;
              return list(scroll, 'Chat');
            },
            notificationFeedBuilder: (_, kind, scroll, __) {
              if (kind == MessageKind.reposts) mentionsScroll = scroll;
              return list(scroll, kind.name);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      homeScroll!.jumpTo(600);
      await tester.pump();
      expect(homeScroll!.offset, greaterThan(400));

      // Single tap on selected Home tab does not scroll.
      final selectedHomeKey = tester
          .widget<HomeStyleTabs<String>>(find.byType(HomeStyleTabs<String>))
          .selected;
      final homeTab = find.byKey(ValueKey('home-tab-$selectedHomeKey'));
      await tester.tap(homeTab);
      await tester.pump(const Duration(milliseconds: 50));
      expect(homeScroll!.offset, greaterThan(400));
      expect(refreshes, isEmpty);

      // Second tap within double-tap timeout scrolls back to top.
      await tester.tap(homeTab);
      await tester.pumpAndSettle();
      expect(homeScroll!.offset, 0);
      expect(refreshes, ['Home']);

      // Switch to Messages (@我的 is active initially).
      await tester.tap(find.byTooltip('消息'));
      await tester.pumpAndSettle();
      mentionsScroll!.jumpTo(480);
      await tester.pump();
      expect(mentionsScroll!.offset, greaterThan(300));

      final mentionsTab =
          find.byKey(const ValueKey('messages-tab-MessageKind.reposts'));
      await tester.tap(mentionsTab);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(mentionsTab);
      await tester.pumpAndSettle();
      expect(mentionsScroll!.offset, 0);
      expect(refreshes, ['Home', MessageKind.reposts.name]);

      // Switch to Chats (null key) tab in Messages and verify double-tap scroll.
      final chatsTab = find.byKey(const ValueKey('messages-tab-null'));
      await tester.tap(chatsTab);
      await tester.pumpAndSettle();
      chatsScroll!.jumpTo(520);
      await tester.pump();
      expect(chatsScroll!.offset, greaterThan(300));

      await tester.tap(chatsTab);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(chatsTab);
      await tester.pumpAndSettle();
      expect(chatsScroll!.offset, 0);
      expect(refreshes, ['Home', MessageKind.reposts.name, 'Chat']);

      // Open Settings via Account tab and toggle off top tab double-tap.
      await tester.tap(find.byTooltip('我的'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();

      final searchField = find.byType(TextField);
      await tester.enterText(searchField, '双击');
      await tester.pumpAndSettle();
      expect(find.text('轻点当前底栏图标'), findsOneWidget);
      await tester.enterText(searchField, '顶部导航栏');
      await tester.pumpAndSettle();

      final toggleTitle = find.text('顶部导航栏双击');
      expect(toggleTitle, findsOneWidget);
      expect(find.text('回顶并刷新'), findsOneWidget);
      await tester.tap(toggleTitle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(TopTabDoubleTapSettings.mode.value, TopTabDoubleTapMode.off);
      expect(TopTabDoubleTapSettings.enabled.value, isFalse);

      // Close settings, return to Home, and confirm double-tap no longer scrolls.
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('首页'));
      await tester.pumpAndSettle();

      await tester.pump(AppRefreshController.manualCooldown);
      homeScroll!.jumpTo(550);
      await tester.pump();
      await tester.tap(homeTab);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(homeTab);
      await tester.pumpAndSettle();
      expect(homeScroll!.offset, 550);
      expect(refreshes, ['Home', MessageKind.reposts.name, 'Chat']);
    });

    testWidgets('SearchPage scope tab double-tap scrolls results back to top',
        (tester) async {
      final api = SearchApi(getJson: (uri) async {
        return {
          'ok': 1,
          'data': {
            'cards': [
              {
                'card_type': 9,
                'mblog': {
                  'idstr': '100',
                  'text': '测试搜索微博结果' * 20,
                  'created_at': '2026-12-01 12:00:00',
                  'user': {'idstr': '1', 'screen_name': '测试用户'},
                },
              },
              for (var i = 1; i < 15; i++)
                {
                  'card_type': 9,
                  'mblog': {
                    'idstr': '10$i',
                    'text': '第 $i 条搜索结果 内容填充用于滚动高度测试',
                    'created_at': '2026-12-01 12:00:00',
                    'user': {'idstr': '$i', 'screen_name': '用户$i'},
                  },
                },
            ],
          },
        };
      });

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: SearchPage(
            api: api,
            detailApi: PostDetailApi(getJson: (_) async => {}),
            initialQuery: '测试',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final list = find.byType(ListView).first;
      await tester.drag(list, const Offset(0, -600));
      await tester.pumpAndSettle();
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)),
      );
      expect(scrollable.position.pixels, greaterThan(100));

      final selectedTab =
          find.byKey(const ValueKey('search-tab-SearchKind.posts'));
      await tester.tap(selectedTab);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(selectedTab);
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, 0);
    });

    testWidgets(
        'ProfileTabStrip forwards onDoubleTapSelected without enabling Android pinned button',
        (tester) async {
      var doubleTaps = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: Scaffold(
            body: ProfileTabStrip(
              labels: const {'posts': '微博', 'album': '相册'},
              selected: 'posts',
              onSelected: (_) {},
              onDoubleTapSelected: () => doubleTaps++,
              pinnedProgress: ValueNotifier(1.0),
              canScroll: ValueNotifier(true),
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.vertical_align_top_rounded), findsNothing);
      final tab = find.byKey(const ValueKey('profile-tab-posts'));
      await tester.tap(tab);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(tab);
      await tester.pump();
      expect(doubleTaps, 1);
    });

    testWidgets('PostDetailPage top tab double-tap scrolls detail back to top',
        (tester) async {
      final api = PostDetailApi(getJson: (uri) async {
        if (uri.path == '/ajax/statuses/buildComments') {
          return {
            'ok': 1,
            'data': [
              for (var i = 0; i < 20; i++)
                {
                  'idstr': 'c$i',
                  'text': '第 $i 条测试评论内容用于滚动测试',
                  'user': {'idstr': 'u$i', 'screen_name': '评论者$i'},
                },
            ],
          };
        }
        return {'ok': 1, 'data': {}};
      });

      final post = WeiboPost(
        id: '999',
        author: '博主',
        text: '测试帖子正文\n' * 12,
        comments: 20,
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: PostDetailPage(initial: post, api: api),
        ),
      );
      await tester.pumpAndSettle();

      final scrollView = find.byType(CustomScrollView).first;
      await tester.drag(scrollView, const Offset(0, -600));
      await tester.pumpAndSettle();
      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(of: scrollView, matching: find.byType(Scrollable))
            .first,
      );
      expect(scrollable.position.pixels, greaterThan(100));

      final commentsTab =
          find.byKey(const ValueKey('detail-tab-DetailTab.comments'));
      await tester.tap(commentsTab);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(commentsTab);
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, 0);
    });
  });
}
