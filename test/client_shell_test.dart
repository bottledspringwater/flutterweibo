import 'package:flutterweibo/feed/feed_refresh_settings.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/feed/timeline_image_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/navigation/tab_swipe_settings.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:flutterweibo/messages/chat_pages.dart';
import 'package:flutterweibo/messages/messages_page.dart' show MessagesTopBar;
import 'package:flutterweibo/messages/unread_counts.dart';
import 'package:flutterweibo/messages/notifications/weibo_notification_preferences.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  Widget shell(
      {ValueChanged<int?>? changed,
      VoidCallback? onCompose,
      ValueChanged<int>? builtFeed,
      String? homeFeedOwner,
      VoidCallback? onPeople,
      VoidCallback? onFollowGroups,
      VoidCallback? onOfflineLibrary,
      VoidCallback? onSubscriptions,
      VoidCallback? onSwitchAccount,
      Widget Function(BuildContext, ScrollController, VoidCallback)?
          accountPage,
      ValueChanged<String>? search,
      ValueChanged<bool>? showHotSearch,
      String? name,
      UserProfile? profile,
      ValueNotifier<int>? timelinePageLimit,
      bool loggedIn = true,
      bool longFeed = false,
      ValueChanged<int>? onPostTap,
      TargetPlatform? platform,
      double bottomInset = 0,
      double topInset = 0,
      bool reduceMotion = false,
      ValueChanged<MessageKind>? onMessages,
      ChatApi? chatApi,
      Future<bool?> Function()? onMarkNotificationsRead,
      UnreadCounts unread = const UnreadCounts(),
      WeiboNotificationPreferences? notificationPreferences,
      Widget Function(MessageKind)? notificationFeed,
      Widget Function(MessageKind, ScrollController, int)? notificationList,
      Future<void> Function(int?)? refresh,
      VoidCallback? onLogin,
      Future<void> Function()? onClearSession,
      int homeNavigationRequest = 0,
      Map<int, HomeBoard> boards = homeBoards,
      bool rootTabs = false,
      int rootOwner = 1,
      Future<Map<String, dynamic>> Function(Uri)? rootGetJson}) {
    Future<Map<String, dynamic>> get(Uri uri) async => rootGetJson == null
        ? {
            'ok': 1,
            'data': {'cards': []}
          }
        : await rootGetJson(uri);
    final searchApi = SearchApi(getJson: get);
    return MaterialApp(
        restorationScopeId: 'test',
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: ThemeData(platform: platform),
        builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: EdgeInsets.only(top: topInset, bottom: bottomInset),
                viewPadding:
                    EdgeInsets.only(top: topInset, bottom: bottomInset),
                disableAnimations: reduceMotion,
              ),
              child: child!,
            ),
        home: ClientShell(
          feedBuilder: (id, scroll) {
            builtFeed?.call(id);
            return ListView(
              controller: scroll,
              key: ValueKey('test-feed-$id'),
              children: [
                const SizedBox(height: kToolbarHeight),
                Text('feed-$id'),
                if (longFeed)
                  for (var i = 0; i < 40; i++)
                    SizedBox(
                      height: 80,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onPostTap?.call(i),
                        child: Text('post $i'),
                      ),
                    ),
              ],
            );
          },
          homeFeedOwner: homeFeedOwner,
          searchBuilder: !rootTabs
              ? null
              : (_, controller, hot) => SearchPage(
                  key: ValueKey(('search', rootOwner)),
                  api: searchApi,
                  detailApi: PostDetailApi(getJson: get),
                  embedded: true,
                  tabController: controller,
                  showHotSearch: hot),
          onFeedSelected: changed ?? (_) {},
          onCompose: onCompose,
          onPeople: onPeople,
          onFollowGroups: onFollowGroups,
          onOfflineLibrary: onOfflineLibrary,
          onSubscriptions: onSubscriptions,
          onSwitchAccount: onSwitchAccount,
          accountPageBuilder: accountPage,
          onRefreshPage: refresh,
          accountStatus: '已登录',
          authenticated: loggedIn,
          homeNavigationRequest: homeNavigationRequest,
          boards: boards,
          accountName: name,
          accountProfile: profile,
          timelinePageLimit: timelinePageLimit,
          unread: unread,
          onMarkNotificationsRead: onMarkNotificationsRead,
          notificationPreferences: notificationPreferences,
          onMessages: onMessages,
          notificationFeedBuilder: notificationList != null
              ? (_, kind, scroll, category) =>
                  notificationList(kind, scroll, category)
              : notificationFeed == null
                  ? null
                  : (_, kind, __, ___) => notificationFeed(kind),
          chatsBuilder: chatApi == null
              ? null
              : (_, scroll, leadingItems) => ChatInbox(
                  api: chatApi, scroll: scroll, leadingItems: leadingItems),
          onLogin: onLogin ?? () {},
          onSearch: (query, hot) {
            search?.call(query);
            showHotSearch?.call(hot);
          },
          onProfile: () {},
          onClearSession: onClearSession ?? () async {},
        ));
  }

  Future<void> openBottomPage(WidgetTester tester, String title) async {
    await tester.tapAt(tester.getCenter(_bottomTab(title)));
    await tester.pumpAndSettle();
  }

  Widget Function(BuildContext, ScrollController, VoidCallback) mePage(
          List<String> calls,
          {int newFollowers = 0}) =>
      (context, scroll, openSettings) => ProfilePage(
            uid: '12',
            scrollController: scroll,
            newFollowers: newFollowers,
            getJson: (uri) async => uri.host == 'weibo.com'
                ? {'ok': 0}
                : {
                    'ok': 1,
                    'data': {
                      'userInfo': {
                        'id': 12,
                        'screen_name': '我自己',
                        'followers_count': 8,
                        'follow_count': 37,
                      },
                    },
                  },
            onSwitchAccount: () => calls.add('switch'),
            onOpenSettings: openSettings,
            onEditProfile: () => calls.add('edit'),
            onFollowGroups: () => calls.add('groups'),
            onOpenPeople: (kind) => calls.add(kind.name),
            selfTabs: [
              const ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
              for (final (id, label) in [
                ('comments', '评论'),
                ('likes', '赞'),
                ('favorites', '收藏'),
              ])
                ProfileSelfTab(
                    id: id,
                    label: label,
                    builder: (_, __) =>
                        ListView(children: [Text('$label-内容')])),
              const ProfileSelfTab(id: ProfileSelfTab.album, label: '相册'),
              ProfileSelfTab(
                  id: 'history',
                  label: '历史',
                  builder: (_, __) =>
                      ListView(children: const [Text('历史-内容')])),
            ],
          );

  testWidgets('chat unread alone lights the bottom notifications badge',
      (tester) async {
    for (final counts in const [
      UnreadCounts(direct: 1),
      UnreadCounts(groups: 1)
    ]) {
      await tester.pumpWidget(shell(unread: counts));
      final bar = tester
          .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation));
      final messages = bar.destinations[3];
      for (final icon in [messages.icon, messages.selectedIcon]) {
        expect((icon as AppUnreadBadge).isLabelVisible, isTrue);
      }
    }
  });

  testWidgets('Me renders the unified classic self profile', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(shell(
      unread: const UnreadCounts(followers: 3),
      onOfflineLibrary: () => calls.add('offline'),
      accountPage: mePage(calls, newFollowers: 3),
    ));
    await tester.pumpAndSettle();
    await openBottomPage(tester, '我的');
    expect(
        tester
            .widget<HomeStyleTabs<String>>(find.byType(HomeStyleTabs<String>))
            .labels
            .values,
        ['微博', '评论', '赞', '收藏', '相册', '历史']);
    expect(find.text('离线保存与历史'), findsNothing);
    expect(find.text('离线'), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('我自己'), findsOneWidget);
    expect(find.bySemanticsLabel('关注 37'), findsOneWidget);
    expect(find.bySemanticsLabel('粉丝 8, 新粉丝'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-new-followers-dot')),
        findsOneWidget);
    await tester.tap(find.text('切换账号'));
    await tester.tap(find.text('编辑资料'));
    await tester.tap(find.text('关注分组 ›'));
    await tester.tap(find.bySemanticsLabel('关注 37'));
    expect(calls, ['switch', 'edit', 'groups', 'following']);
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('收藏-内容'), findsOneWidget);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsWidgets);
    expect(find.byType(ProfilePage).hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('guest Me keeps the login prompt and settings gear',
      (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(shell(loggedIn: false, accountPage: mePage(calls)));
    await tester.pumpAndSettle();
    await openBottomPage(tester, '我的');
    expect(find.byType(ProfilePage), findsNothing);
    expect(find.text('登录微博'), findsOneWidget);
    expect(find.byTooltip('设置'), findsOneWidget);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('feed bottom edge on $platform clears the flush bottom bar',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues(
          {'weibo.appearance.show_bottom_bar': 'false'});
      final tappedPosts = <int>[];
      await tester.pumpWidget(shell(
        platform: platform,
        bottomInset: 34,
        longFeed: true,
        onPostTap: tappedPosts.add,
      ));
      await tester.pumpAndSettle();

      final feed = find.byKey(const ValueKey('test-feed-3'));
      final viewport = tester.getRect(feed);
      final screenBottom = tester.getRect(find.byType(Scaffold)).bottom;
      expect(viewport.bottom, screenBottom);
      final nav = tester.getRect(find.byType(GlassBottomNavigation));
      expect(nav.left, viewport.left);
      expect(nav.right, viewport.right);
      expect(nav.bottom, screenBottom);
      final expectedNavHeight = platform == TargetPlatform.iOS ? 60.0 : 84.0;
      expect(nav.height, closeTo(expectedNavHeight, 0.1));
      expect(find.byType(GlassTabBar), findsNothing);
      await tester.scrollUntilVisible(
        find.text('post 39'),
        400,
        scrollable:
            find.descendant(of: feed, matching: find.byType(Scrollable)),
      );
      await tester.pumpAndSettle();
      final controlsTop =
          tester.getTopLeft(find.byType(GlassBottomNavigation)).dy;
      expect(tester.getRect(find.text('post 39')).bottom,
          lessThanOrEqualTo(controlsTop));
      await tester.tap(find.text('post 39'));
      expect(tappedPosts, [39]);
      expect(find.byType(FloatingActionButton), findsNothing);
    });
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('all root lists extend behind the flush bar on $platform',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        'weibo.appearance.bottom_subscriptions': 'true',
      });
      await tester.pumpWidget(shell(
        platform: platform,
        bottomInset: 34,
        rootTabs: true,
        rootGetJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '1'}
            : {
                'ok': 1,
                'data': {
                  'cards': [],
                  'follows': {'users': []}
                }
              },
        notificationFeed: (_) => ListView(children: const [Text('notice')]),
      ));
      await tester.pumpAndSettle();
      final screenBottom = tester.getRect(find.byType(ClientShell)).bottom;
      final expectedNavHeight = platform == TargetPlatform.iOS ? 60.0 : 84.0;
      for (final title in ['搜索', '消息', '我的']) {
        await openBottomPage(tester, title);
        final lists = find.byType(ListView).hitTestable();
        expect(lists, findsAtLeastNWidgets(1), reason: title);
        final list = lists.last;
        expect(tester.getRect(list).bottom, screenBottom, reason: title);
        expect(MediaQuery.of(tester.element(list)).padding.bottom,
            greaterThanOrEqualTo(expectedNavHeight - 0.1),
            reason: title);
        expect(tester.getRect(find.byType(GlassBottomNavigation)).bottom,
            screenBottom);
        if (title == '搜索') {
          await tester.enterText(find.byType(TextField), '测试');
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();
          final results = find.byType(ListView).hitTestable().last;
          expect(tester.getRect(results).bottom, screenBottom);
          expect(
              tester
                  .widget<ListView>(results)
                  .padding!
                  .resolve(TextDirection.ltr)
                  .bottom,
              greaterThanOrEqualTo(expectedNavHeight - 0.1));
        }
        if (title == '我的') {
          final scrollable =
              find.descendant(of: list, matching: find.byType(Scrollable));
          final position = tester.state<ScrollableState>(scrollable).position;
          position.jumpTo(position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(
              tester.getRect(find.byType(AppSection).last).bottom,
              lessThanOrEqualTo(
                  tester.getTopLeft(find.byType(GlassBottomNavigation)).dy));
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('home scroll hides both bars only when enabled', (tester) async {
    final feed = find.byKey(const ValueKey('test-feed-3'));
    Future<void> scroll(double dy) async {
      await tester.drag(feed, Offset(0, dy));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(shell(longFeed: true, topInset: 24));
    await tester.pumpAndSettle();
    await scroll(-220);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(GlassBottomNavigation), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.hide_bars_on_scroll': 'true'});
    await tester.pumpWidget(shell(longFeed: true, topInset: 24));
    await tester.pumpAndSettle();
    await scroll(-220);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(AppBar).hitTestable(), findsNothing);
    final scrim = find.byType(StatusBarScrim);
    expect(tester.getTopLeft(scrim).dy, 0);
    expect(tester.getSize(scrim).height, 42);
    expect(find.byType(GlassBottomNavigation), findsOneWidget);
    expect(tester.getTopLeft(find.byType(GlassBottomNavigation)).dy,
        greaterThanOrEqualTo(600));
    await scroll(150);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byType(GlassBottomNavigation), findsOneWidget);
  });

  testWidgets('status bar scrim follows light, dark and AMOLED backgrounds',
      (tester) async {
    for (final (brightness, background, opacity) in [
      (Brightness.light, const Color(0xfffafafa), [0.85, 0.45, 0.0]),
      (Brightness.dark, const Color(0xff141414), [0.78, 0.38, 0.0]),
      (Brightness.dark, Colors.black, [0.78, 0.38, 0.0]),
    ]) {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(
            brightness: brightness, scaffoldBackgroundColor: background),
        home: const MediaQuery(
          data: MediaQueryData(padding: EdgeInsets.only(top: 30)),
          child: Align(
            alignment: Alignment.topCenter,
            child: StatusBarScrim(extraFade: 44),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final scrim = find.byType(StatusBarScrim);
      expect(tester.getSize(scrim).height, 74);
      final gradient = tester
          .widget<DecoratedBox>(
              find.descendant(of: scrim, matching: find.byType(DecoratedBox)))
          .decoration as BoxDecoration;
      expect((gradient.gradient! as LinearGradient).colors,
          opacity.map((alpha) => background.withValues(alpha: alpha)));
      final overlay = tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(find.descendant(
            of: scrim,
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          ))
          .value;
      expect(overlay.statusBarBrightness, brightness);
      expect(overlay.statusBarIconBrightness,
          brightness == Brightness.dark ? Brightness.light : Brightness.dark);
      expect(scrim.hitTestable(), findsNothing);
    }
  });

  testWidgets(
      'scroll chrome animates without replacing the bar or jumping the viewport',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.hide_bars_on_scroll': 'true'});
    await tester
        .pumpWidget(shell(longFeed: true, topInset: 54, bottomInset: 34));
    await tester.pumpAndSettle();
    final feed = find.byKey(const ValueKey('test-feed-3'));
    final bar = find.byType(GlassBottomNavigation);
    final barElement = tester.element(bar);
    final controller = tester.widget<ListView>(feed).controller!;
    final title = find.byKey(const ValueKey('home-feed-menu'));
    final initialTitleTop = tester.getTopLeft(title).dy;
    final initialTitleSize = tester.getSize(title);
    final initialTop = tester.getTopLeft(feed).dy;
    final initialBottom = tester.getBottomLeft(feed).dy;
    final initialBarTop = tester.getTopLeft(bar).dy;
    final gesture = await tester.startGesture(tester.getCenter(feed));
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -120));
    await tester.pump();
    expect(tester.element(bar), same(barElement));
    expect(tester.getTopLeft(feed).dy, closeTo(initialTop, 1));
    final offset = controller.offset;
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(feed).dy, initialTop);
    expect(controller.position.viewportDimension, initialBottom - initialTop);
    expect(tester.getTopLeft(title).dy, lessThan(initialTitleTop));
    expect(tester.getSize(title), initialTitleSize);
    expect(tester.getTopLeft(bar).dy, greaterThan(initialBarTop));
    expect(tester.getBottomLeft(feed).dy, initialBottom);
    expect(controller.offset, closeTo(offset, .1));
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.getTopLeft(feed).dy, initialTop);
    expect(tester.getTopLeft(bar).dy, greaterThanOrEqualTo(600));
    expect(tester.getBottomLeft(feed).dy, initialBottom);
    expect(tester.element(bar), same(barElement));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('small movement and reversals do not flicker scroll chrome',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.hide_bars_on_scroll': 'true'});
    await tester.pumpWidget(shell(longFeed: true));
    await tester.pumpAndSettle();
    final feed = find.byKey(const ValueKey('test-feed-3'));
    tester.widget<ListView>(feed).controller!.jumpTo(200);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(tester.getCenter(feed));
    await gesture.moveBy(const Offset(0, -24));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar).hitTestable(), findsOneWidget);
    await gesture.moveBy(const Offset(0, -50));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar).hitTestable(), findsNothing);
    await gesture.moveBy(const Offset(0, 8));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar).hitTestable(), findsNothing);
    await gesture.moveBy(const Offset(0, 28));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar).hitTestable(), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
      'ballistic reversal does not reveal bars and returning to top does',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.hide_bars_on_scroll': 'true'});
    await tester.pumpWidget(shell(longFeed: true));
    await tester.pumpAndSettle();
    final feed = find.byKey(const ValueKey('test-feed-3'));
    await tester.drag(feed, const Offset(0, -220));
    await tester.pumpAndSettle();
    final controller = tester.widget<ListView>(feed).controller!;
    ScrollUpdateNotification(
            metrics: controller.position,
            context: tester.element(feed),
            scrollDelta: -30)
        .dispatch(tester.element(feed));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar).hitTestable(), findsNothing);
    controller.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.byType(AppBar).hitTestable(), findsOneWidget);
    expect(find.byType(GlassBottomNavigation).hitTestable(), findsOneWidget);
  });

  testWidgets(
      'reduced motion hides chrome immediately and navigation reset restores it',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.hide_bars_on_scroll': 'true'});
    await tester.pumpWidget(shell(longFeed: true, reduceMotion: true));
    await tester.pumpAndSettle();
    final feed = find.byKey(const ValueKey('test-feed-3'));
    final gesture = await tester.startGesture(tester.getCenter(feed));
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -120));
    await tester.pump();
    expect(tester.getTopLeft(feed).dy, 0);
    expect(find.byType(AppBar).hitTestable(), findsNothing);
    await gesture.up();
    await tester.pumpWidget(
        shell(longFeed: true, reduceMotion: true, homeNavigationRequest: 1));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar).hitTestable(), findsOneWidget);
    expect(find.byType(GlassBottomNavigation).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mouse wheel keeps scroll chrome thresholds and reveal behavior',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.hide_bars_on_scroll': 'true'});
    await tester.pumpWidget(shell(longFeed: true));
    await tester.pumpAndSettle();
    final feed = find.byKey(const ValueKey('test-feed-3'));
    tester.widget<ListView>(feed).controller!.jumpTo(200);
    await tester.pumpAndSettle();
    Future<void> wheel(double delta) async {
      await tester.sendEventToBinding(PointerScrollEvent(
          position: tester.getCenter(feed), scrollDelta: Offset(0, delta)));
      await tester.pumpAndSettle();
    }

    await wheel(12);
    await wheel(12);
    expect(find.byType(AppBar).hitTestable(), findsOneWidget);
    await wheel(12);
    expect(find.byType(AppBar).hitTestable(), findsNothing);
    await wheel(-6);
    await wheel(-6);
    expect(find.byType(AppBar).hitTestable(), findsNothing);
    await wheel(-6);
    expect(find.byType(AppBar).hitTestable(), findsOneWidget);
  });

  testWidgets('reversing midway continues from the current chrome position',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.hide_bars_on_scroll': 'true'});
    await tester.pumpWidget(shell(longFeed: true));
    await tester.pumpAndSettle();
    final feed = find.byKey(const ValueKey('test-feed-3'));
    final bar = find.byType(GlassBottomNavigation);
    final header = find.byType(AppBar);
    final originalHeaderTop = tester.getTopLeft(header).dy;
    final viewport = tester.getRect(feed);
    final gesture = await tester.startGesture(tester.getCenter(feed));
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -120));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final middleTop = tester.getTopLeft(header).dy;
    final middleBarTop = tester.getTopLeft(bar).dy;
    expect(middleTop, inExclusiveRange(-56, originalHeaderTop));
    await gesture.moveBy(const Offset(0, 28));
    await tester.pump();
    expect(tester.getTopLeft(header).dy, closeTo(middleTop, .01));
    expect(tester.getTopLeft(bar).dy, closeTo(middleBarTop, .01));
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(header).dy, greaterThan(middleTop));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(header).dy, originalHeaderTop);
    expect(tester.getRect(feed), viewport);
    expect(bar.hitTestable(), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('notification feed switches to a persistent inline chat subpage',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.combined_messages': 'true'});
    final api = ChatApi(
      uid: '1',
      sendText: (_, __) async {},
      getJson: (_) async => {
        'ok': 1,
        'data': [
          {'scheme': '/message/chat?gid=3', 'title': '项目群'},
          for (var i = 0; i < 20; i++)
            {'scheme': '/message/chat?uid=${100 + i}', 'title': '会话$i'},
        ],
      },
    );
    Widget app() => shell(
        chatApi: api,
        notificationFeed: (kind) => Center(child: Text('feed-${kind.name}')));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await openBottomPage(tester, '消息');
    expect(find.text('feed-reposts'), findsOneWidget);
    await tester.tap(find.byTooltip('@我的微博'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('原创微博'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('原创微博'), findsOneWidget);
    await tester.tap(find.text('赞'));
    await tester.pumpAndSettle();
    expect(find.text('feed-likes'), findsOneWidget);
    expect(find.byType(ChatInbox), findsNothing);
    expect(find.byTooltip('打开私信与群聊'), findsNothing);
    await tester.ensureVisible(find.text('私信'));
    await tester.tap(find.text('私信'));
    await tester.pumpAndSettle();
    expect(find.text('项目群'), findsOneWidget);
    expect(find.text('陌生人私信'), findsOneWidget);
    expect(
        Navigator.of(tester.element(find.byType(ChatInbox))).canPop(), isFalse);
    final inboxState = tester.state(find.byType(ChatInbox));
    final chatScroll = tester.widget<ChatInbox>(find.byType(ChatInbox)).scroll!;
    chatScroll.jumpTo(120);
    await tester.pumpAndSettle();
    await tester.tap(find.text('赞'));
    await tester.pumpAndSettle();
    expect(find.text('feed-likes'), findsOneWidget);
    await tester.ensureVisible(find.text('私信'));
    await tester.tap(find.text('私信'));
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(ChatInbox)), same(inboxState));
    expect(tester.widget<ChatInbox>(find.byType(ChatInbox)).scroll,
        same(chatScroll));
    expect(chatScroll.offset, 120);
    await tester.tapAt(tester.getCenter(_bottomTab('消息')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(chatScroll.offset, 0);
    await openBottomPage(tester, '首页');
    await openBottomPage(tester, '消息');
    expect(find.text('项目群'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await openBottomPage(tester, '消息');
    expect(find.byTooltip('打开私信与群聊'), findsNothing);
    expect(find.text('私信'), findsOneWidget);
  });

  testWidgets('mark all read fits beside both filters and confirms the clear',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.message_layout': 'notifications'});
    final completion = Completer<bool>();
    var calls = 0;
    var unread =
        const UnreadCounts(comments: 2, likes: 3, mentions: 4, direct: 1);
    late StateSetter update;
    final chat = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {'ok': 1, 'data': []});
    await tester.pumpWidget(StatefulBuilder(builder: (_, setState) {
      update = setState;
      return shell(
        unread: unread,
        chatApi: chat,
        notificationFeed: (_) => const SizedBox.shrink(),
        onMarkNotificationsRead: () {
          calls++;
          update(() => unread = unread.withNotificationsRead());
          return completion.future;
        },
      );
    }));
    await openBottomPage(tester, '消息');
    final action = find.byTooltip('一键已读');
    for (final (tab, filter) in [('@我的', '@我的微博'), ('评论', '收到的评论')]) {
      await tester.tap(find.text(tab).hitTestable());
      await tester.pumpAndSettle();
      expect(action.hitTestable(), findsOneWidget);
      expect(find.byTooltip(filter).hitTestable(), findsOneWidget);
      expect(find.text('赞').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    bool badgeVisible(String tab) => tester
        .widget<Badge>(find
            .ancestor(of: find.text(tab), matching: find.byType(Badge))
            .first)
        .isLabelVisible;
    expect(badgeVisible('评论'), isTrue);
    expect(badgeVisible('私信'), isTrue);
    await tester.tap(action);
    await tester.pump();
    expect(calls, 1);
    expect(badgeVisible('评论'), isFalse);
    expect(badgeVisible('@我的'), isFalse);
    expect(badgeVisible('赞'), isFalse);
    expect(badgeVisible('私信'), isTrue);
    final button = find.widgetWithIcon(IconButton, Icons.done_all_rounded);
    expect(button, findsNothing);
    final busy = find.ancestor(
        of: find.byType(CircularProgressIndicator),
        matching: find.byType(IconButton));
    expect(tester.widget<IconButton>(busy).onPressed, isNull);
    expect(find.text('已全部标为已读'), findsNothing);
    completion.complete(true);
    await tester.pump();
    expect(find.text('已全部标为已读'), findsOneWidget);
  });

  testWidgets('notification tabs keep their width, filters and scroll offsets',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.message_layout': 'notifications'});
    final controllers = <MessageKind, ScrollController>{};
    final categories = <MessageKind, int>{};
    await tester.pumpWidget(shell(notificationList: (kind, scroll, category) {
      controllers[kind] = scroll;
      categories[kind] = category;
      return ListView.builder(
        controller: scroll,
        itemExtent: 60,
        itemCount: 40,
        itemBuilder: (_, index) => Text('${kind.name} $index'),
      );
    }));
    await tester.pumpAndSettle();
    await openBottomPage(tester, '消息');

    final labels = ['@我的', '评论', '赞'];
    final bounds =
        labels.map((label) => tester.getCenter(find.text(label)).dx).toList();
    expect(find.byTooltip('@我的微博'), findsOneWidget);
    expect(controllers.keys, [MessageKind.reposts]);
    controllers[MessageKind.reposts]!.jumpTo(150);
    await tester.tap(find.text('评论'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('收到的评论'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发出的评论'));
    await tester.pumpAndSettle();
    expect(categories[MessageKind.comments], CommentCategory.sent.index);
    controllers[MessageKind.comments]!.jumpTo(240);
    await tester.tap(find.text('赞'));
    await tester.pumpAndSettle();
    expect(find.text('发出的评论'), findsNothing);
    expect(controllers[MessageKind.likes]!.offset, 0);
    controllers[MessageKind.likes]!.jumpTo(310);

    for (final (index, kind) in MessageKind.values.indexed) {
      await tester.tap(find.text(labels[index]));
      await tester.pumpAndSettle();
      expect(controllers[kind]!.offset, [150, 240, 310][index]);
      expect(tester.getCenter(find.text(labels[index])).dx, bounds[index]);
      if (kind == MessageKind.comments) {
        expect(categories[kind], CommentCategory.sent.index);
        expect(find.byTooltip('发出的评论'), findsOneWidget);
      }
    }
  });

  testWidgets('chat tab uses official group badge display mode',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.message_layout': 'notifications'});
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {'ok': 1, 'data': []});
    for (final mode in [2, 1]) {
      await tester.pumpWidget(shell(
          chatApi: api,
          unread: const UnreadCounts(groups: 2),
          notificationPreferences: WeiboNotificationPreferences.fromJson(
              {'chat_group_notify': mode})));
      await tester.pumpAndSettle();
      await openBottomPage(tester, '消息');
      final badge = tester.widget<Badge>(find
          .ancestor(of: find.text('私信'), matching: find.byType(Badge))
          .first);
      expect(badge.isLabelVisible, isTrue);
      if (mode == 2) {
        expect((badge.label as Text).data, '2');
      } else {
        expect(badge.label, isNull);
      }
    }
  });

  testWidgets('system restoration keeps the messages destination',
      (tester) async {
    await tester.pumpWidget(shell());
    await openBottomPage(tester, '消息');
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(find.byType(MessagesTopBar), findsOneWidget);
  });

  testWidgets('bottom navigation replaces the title on the next frame',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final appBar = find.byType(AppBar);
    final feedMenu = find.byKey(const ValueKey('home-feed-menu'));
    expect(find.descendant(of: appBar, matching: feedMenu), findsOneWidget);

    await tester.tapAt(tester.getCenter(_bottomTab('消息')));
    await tester.pump();
    expect(find.byType(MessagesTopBar), findsOneWidget);
    expect(find.descendant(of: appBar, matching: feedMenu), findsNothing);
  });

  testWidgets('blank banner returns the selected feed to the top',
      (tester) async {
    await tester.pumpWidget(shell(longFeed: true));
    await tester.pumpAndSettle();
    final feed = find.byKey(const ValueKey('test-feed-3'));
    final position = tester
        .state<ScrollableState>(
            find.descendant(of: feed, matching: find.byType(Scrollable)))
        .position;
    position.jumpTo(500);
    await tester.pumpAndSettle();
    expect(position.pixels, 500);

    await tester.tapAt(tester.getCenter(find.byType(AppBar)));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
  });

  testWidgets(
      'iOS status bar returns the visible root to top without refreshing',
      (tester) async {
    final refreshes = <int?>[];
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.banner_tap_top': 'false',
      'weibo.appearance.bottom_tap_top': 'false'
    });
    await tester.pumpWidget(shell(
        platform: TargetPlatform.iOS,
        longFeed: true,
        refresh: (feed) async => refreshes.add(feed)));
    await tester.pumpAndSettle();
    final scroll = tester
        .widget<ListView>(find.byKey(const ValueKey('test-feed-3')))
        .controller!;
    scroll.jumpTo(500);
    await tester.pumpAndSettle();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/status_bar',
        const JSONMethodCodec()
            .encodeMethodCall(const MethodCall('handleScrollToTop')),
        (_) {});
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(refreshes, isEmpty);

    scroll.jumpTo(500);
    await openBottomPage(tester, '我的');
    final account =
        tester.widget<ListView>(find.byType(ListView).last).controller!;
    account.jumpTo(200);
    await tester.pumpAndSettle();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/status_bar',
        const JSONMethodCodec()
            .encodeMethodCall(const MethodCall('handleScrollToTop')),
        (_) {});
    await tester.pumpAndSettle();
    expect(account.offset, 0);
    expect(scroll.offset, 500);
    expect(refreshes, isEmpty);
  });

  testWidgets('iOS status tap ignores a covered route', (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.show_bottom_bar': 'false'});
    await tester
        .pumpWidget(shell(platform: TargetPlatform.iOS, longFeed: true));
    await tester.pumpAndSettle();
    final scroll = tester
        .widget<ListView>(find.byKey(const ValueKey('test-feed-3')))
        .controller!;
    Future<void> status() async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/status_bar',
          const JSONMethodCodec()
              .encodeMethodCall(const MethodCall('handleScrollToTop')),
          (_) {});
      await tester.pumpAndSettle();
    }

    scroll.jumpTo(500);
    await tester.pumpAndSettle();
    final navigator =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('covered'))));
    await tester.pumpAndSettle();
    await status();
    expect(scroll.offset, 500);
    navigator.pop();
    await tester.pumpAndSettle();
    await status();
    expect(scroll.offset, 0);
  });

  testWidgets('current bottom destination separates single and double taps',
      (tester) async {
    final refreshes = <int?>[];
    final haptics = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(
        shell(longFeed: true, refresh: (feed) async => refreshes.add(feed)));
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(find.descendant(
            of: find.byKey(const ValueKey('test-feed-3')),
            matching: find.byType(Scrollable)))
        .position;
    final home = _bottomTab('首页');

    position.jumpTo(500);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(home));
    await tester.pump(const Duration(milliseconds: 50));
    expect(position.pixels, 500);
    await tester.tapAt(tester.getCenter(home));
    await tester.pumpAndSettle();
    expect(refreshes, [3]);
    expect(position.pixels, 0);

    position.jumpTo(500);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(home));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(position.pixels, 0);
    expect(refreshes, [3]);

    position.jumpTo(500);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(home));
    await openBottomPage(tester, '消息');
    await tester.pump(const Duration(milliseconds: 350));
    await openBottomPage(tester, '首页');
    expect(position.pixels, 500);
    expect(refreshes, [3]);
    expect(haptics, List.filled(2, 'HapticFeedbackType.selectionClick'));
  });

  testWidgets(
      'settings show five ordered groups, preference sheets and a separate logout',
      (tester) async {
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final images = TimelineImageSettings();
    addTearDown(images.dispose);
    await tester
        .pumpWidget(TimelineImageScope(settings: images, child: shell()));
    await openBottomPage(tester, '我的');
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();

    final groups = {
      '账号': ['登录与账号'],
      '外观与显示': ['外观模式', '顶栏毛玻璃效果'],
      '浏览、媒体与交互': [
        '刷新后浏览位置',
        '信息流卡片与阅读偏好',
        '自动加载高清大图',
        '视频与实况播放偏好',
        '导航与防误触手势'
      ],
      '通知与隐私': ['后台提醒与通知偏好', '上传图片清除定位与拍摄信息', '后台多任务模糊', '屏蔽与黑名单', '官方隐私与水印'],
      '数据、支持与关于': ['问题反馈与诊断'],
      null: ['退出当前账号'],
    };
    final sections = tester.widgetList<AppSection>(find.byType(AppSection));
    expect(sections.map((section) => section.title), groups.keys.toList());
    for (final MapEntry(key: title, value: rows) in groups.entries) {
      final section = find.byWidgetPredicate(
        (widget) => widget is AppSection && widget.title == title,
      );
      for (final row in rows) {
        expect(find.descendant(of: section, matching: find.text(row)),
            findsOneWidget);
      }
    }
    for (final (title, row) in [
      ('信息流卡片与阅读偏好', '合并连续重复转发'),
      ('视频与实况播放偏好', '点进视频自动播放'),
      ('导航与防误触手势', '长按底栏加号发微博'),
    ]) {
      expect(find.text(row), findsNothing);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: find.byType(BottomSheet), matching: find.text(row)),
          findsOneWidget);
      Navigator.of(tester.element(find.text(row))).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('saved navigation gestures remain independent', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.banner_tap_top': 'false',
      'weibo.appearance.bottom_double_refresh': 'false',
    });
    final refreshes = <int?>[];
    await tester.pumpWidget(
        shell(longFeed: true, refresh: (feed) async => refreshes.add(feed)));
    await tester.pumpAndSettle();
    final position = tester
        .state<ScrollableState>(find.descendant(
          of: find.byKey(const ValueKey('test-feed-3')),
          matching: find.byType(Scrollable),
        ))
        .position;
    position.jumpTo(500);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(AppBar)));
    await tester.pumpAndSettle();
    expect(position.pixels, 500);
    await openBottomPage(tester, '首页');
    expect(position.pixels, 0);
    expect(refreshes, isEmpty);
  });

  testWidgets('guest opens hot feed and confirmed login selects latest',
      (tester) async {
    await tester.pumpWidget(shell(loggedIn: false));
    await tester.pumpAndSettle();
    expect(find.text('热点'), findsOneWidget);
    expect(find.text('feed-1'), findsOneWidget);

    await openBottomPage(tester, '我的');
    await tester.pumpWidget(shell(loggedIn: true, homeNavigationRequest: 1));
    await tester.pumpAndSettle();
    expect(find.text('最新微博'), findsOneWidget);
    expect(find.text('feed-3'), findsOneWidget);
  });

  testWidgets('my page uses API username only while logged in', (tester) async {
    await tester.pumpWidget(shell(name: '测试昵称'));
    await openBottomPage(tester, '我的');
    expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('测试昵称')),
        findsOneWidget);
    await tester.pumpWidget(shell(name: '测试昵称', loggedIn: false));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('我的')),
        findsOneWidget);
    expect(find.text('测试昵称'), findsNothing);
  });
  Finder homeTab(String key) => find.byKey(ValueKey('home-tab-$key'));
  Finder boardTile(String key) => find.byKey(ValueKey('home-board-$key'));
  Finder dragHandle(String key) => find.descendant(
      of: find.byKey(ValueKey('home-pin-$key')),
      matching: find.byType(ReorderableDragStartListener));
  Finder removePin(String key) => find.descendant(
      of: find.byKey(ValueKey('home-pin-$key')),
      matching: find.byIcon(Icons.close_rounded));
  Future<void> dragPin(WidgetTester tester, String from, String to) async {
    final handle = dragHandle(from);
    final start = tester.getCenter(handle);
    final target = tester.getRect(find.byKey(ValueKey('home-pin-$to')));
    final destination = Offset(
        start.dx, target.center.dy > start.dy ? target.bottom : target.top);
    final gesture = await tester.startGesture(start);
    for (var step = 1; step <= 16; step++) {
      await gesture.moveTo(Offset.lerp(start, destination, step / 16)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  final boardPanel = find.byKey(const ValueKey('home-board-panel'));
  final boardMenu = find.byKey(const ValueKey('home-feed-menu'));

  testWidgets('edits and reorders pinned boards inline across restarts',
      (tester) async {
    const preference = 'weibo.appearance.home_boards';
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(boardMenu);
    await tester.pumpAndSettle();

    expect(boardPanel, findsOneWidget);
    expect(find.text('内置板块'), findsOneWidget);
    expect(find.text('我的分组'), findsOneWidget);
    expect(boardTile('secret'), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(homeTab('hot'), findsNothing);

    final pinnedRow = ['latest', 'following', 'recommended']
        .map((key) => tester.getRect(boardTile(key)))
        .toList();
    expect(
        pinnedRow.map((tile) => tile.top), everyElement(pinnedRow.first.top));
    expect(pinnedRow.map((tile) => tile.width),
        everyElement(closeTo(pinnedRow.first.width, .01)));
    expect(pinnedRow[1].left, greaterThan(pinnedRow[0].right));
    expect(pinnedRow[2].left, greaterThan(pinnedRow[1].right));
    expect(tester.getRect(find.text('首页板块')).left, pinnedRow.first.left);
    expect(tester.getRect(find.widgetWithText(TextButton, '编辑')).right,
        closeTo(pinnedRow.last.right, .01));

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: boardTile('hot'), matching: find.byIcon(Icons.add_rounded)),
        findsOneWidget);
    await tester.tap(boardTile('hot'));
    await tester.pumpAndSettle();
    expect(homeTab('hot'), findsOneWidget);
    expect(
        jsonDecode((await const FlutterSecureStorage().read(key: preference))!),
        ['latest', 'following', 'recommended', 'hot']);

    final latest = find.byKey(const ValueKey('home-pin-latest'));
    final following = find.byKey(const ValueKey('home-pin-following'));
    expect(tester.getRect(latest).left, tester.getRect(following).left);
    await dragPin(tester, 'latest', 'following');
    expect(
        tester.getCenter(following).dy, lessThan(tester.getCenter(latest).dy));

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(boardPanel, findsOneWidget);
    await tester.tapAt(const Offset(400, 40));
    await tester.pumpAndSettle();
    expect(boardPanel, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    expect(homeTab('hot'), findsOneWidget);
    expect(tester.getCenter(homeTab('following')).dx,
        lessThan(tester.getCenter(homeTab('latest')).dx));
    expect(find.text('feed-3').hitTestable(), findsOneWidget);
  });

  testWidgets('subscriptions can be pinned, moved, starred and removed',
      (tester) async {
    final subscriptions = boardTile('subscriptions');
    final pin = find.byKey(const ValueKey('home-pin-subscriptions'));
    final star = find.byKey(const ValueKey('home-default-subscriptions'));
    const storage = FlutterSecureStorage();

    Future<void> open() async {
      await tester.pumpWidget(shell(homeFeedOwner: '42'));
      await tester.pumpAndSettle();
    }

    Future<void> edit() async {
      await tester.tap(boardMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(homeTab('subscriptions'), findsNothing);
    await edit();
    expect(find.descendant(of: subscriptions, matching: find.text('订阅')),
        findsOneWidget);
    await tester.tap(subscriptions);
    await tester.pumpAndSettle();
    expect(homeTab('subscriptions'), findsOneWidget);

    expect(pin, findsOneWidget);
    await dragPin(tester, 'subscriptions', 'latest');
    expect(
        jsonDecode(
            (await storage.read(key: 'weibo.appearance.home_board_order'))!),
        ['subscriptions', 'latest', 'following', 'recommended']);

    await tester.tap(star);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(star).isSelected, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await open();
    expect(find.text('feed-31').hitTestable(), findsOneWidget);
    await edit();
    await tester.tap(removePin('subscriptions'));
    await tester.pumpAndSettle();
    expect(homeTab('subscriptions'), findsNothing);
    expect(subscriptions, findsOneWidget);
    expect(find.text('feed-3'), findsOneWidget);
  });

  testWidgets('restores only valid pinned boards and keeps one available',
      (tester) async {
    const preference = 'weibo.appearance.home_boards';
    FlutterSecureStorage.setMockInitialValues({
      preference: jsonEncode(['rank-city', 'latest', 'desktop-channel:50']),
      'weibo.appearance.home_board_order':
          jsonEncode(['rank-city', 'unknown', 'latest', 'latest']),
    });
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    expect(homeTab('latest'), findsOneWidget);
    expect(homeTab('following'), findsNothing);
    await tester.tap(boardMenu);
    await tester.pumpAndSettle();
    expect(find.text('桌面同城'), findsNothing);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(removePin('latest'), findsNothing);
    await tester.pumpAndSettle();
    expect(homeTab('latest'), findsOneWidget);

    await tester.tap(boardTile('hot'));
    await tester.pumpAndSettle();
    await tester.tap(removePin('latest'));
    await tester.pumpAndSettle();
    expect(homeTab('latest'), findsNothing);
    expect(homeTab('hot'), findsOneWidget);
    expect(
        jsonDecode((await const FlutterSecureStorage().read(key: preference))!),
        ['hot']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(boardPanel, findsNothing);
    expect(find.text('feed-1').hitTestable(), findsOneWidget);
  });

  testWidgets('discovers saved custom pins and opens unpinned boards in place',
      (tester) async {
    const preference = 'weibo.appearance.home_boards';
    const photographer =
        HomeBoard('mobile-group:123', '摄影', HomeSource.mobileGroup, '123');
    FlutterSecureStorage.setMockInitialValues({
      preference: jsonEncode(['latest', photographer.key, 'mobile-tech']),
    });
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    expect(homeTab(photographer.key), findsNothing);
    await tester.pumpWidget(shell(boards: {...homeBoards, 100: photographer}));
    await tester.pumpAndSettle();
    expect(homeTab(photographer.key), findsOneWidget);

    await tester.tap(boardMenu);
    await tester.pumpAndSettle();
    expect(boardTile(photographer.key), findsOneWidget);
    await tester.tap(boardTile('hot'));
    await tester.pumpAndSettle();
    expect(boardPanel, findsNothing);
    expect(homeTab('hot'), findsOneWidget);
    expect(find.text('feed-1').hitTestable(), findsOneWidget);
    expect(
        jsonDecode((await const FlutterSecureStorage().read(key: preference))!),
        isNot(contains('hot')));
  });

  testWidgets('home boards build lazily and swipe keeps each reading position',
      (tester) async {
    final selected = <int?>[];
    final built = <int>{};
    var searched = false;
    var composed = false;
    await tester.pumpWidget(shell(
        changed: selected.add,
        builtFeed: built.add,
        longFeed: true,
        platform: TargetPlatform.iOS,
        onCompose: () => composed = true,
        search: (query) => searched = query.isEmpty));
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byType(GlassBottomNavigation), findsOneWidget);
    expect(built, {3});
    expect(selected.last, 3);
    await openBottomPage(tester, '新微博');
    expect(composed, isTrue);

    ScrollPosition positionFor(int id) {
      final feed = find.byKey(ValueKey('test-feed-$id'));
      return tester
          .state<ScrollableState>(
              find.descendant(of: feed, matching: find.byType(Scrollable)))
          .position;
    }

    final first = positionFor(3)..jumpTo(510);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(PageView), const Offset(-650, 0));
    await tester.pumpAndSettle();
    expect(selected.last, 2);
    expect(built, {3, 2});
    expect(find.byKey(const ValueKey('home-active-following')), findsOneWidget);
    final following = positionFor(2)..jumpTo(780);
    await tester.pumpAndSettle();

    await tester.tap(homeTab('recommended'));
    await tester.pumpAndSettle();
    expect(selected.last, 0);
    expect(built, {3, 2, 0});
    expect(positionFor(0).pixels, 0);

    await tester.tap(homeTab('latest'));
    await tester.pumpAndSettle();
    expect(positionFor(3), same(first));
    expect(first.pixels, 510);
    await tester.tap(homeTab('following'));
    await tester.pumpAndSettle();
    expect(positionFor(2), same(following));
    expect(following.pixels, 780);

    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/status_bar',
        const JSONMethodCodec()
            .encodeMethodCall(const MethodCall('handleScrollToTop')),
        (_) {});
    await tester.pumpAndSettle();
    expect(following.pixels, 0);
    expect(first.pixels, 510);

    following.jumpTo(600);
    await tester.pumpAndSettle();
    await openBottomPage(tester, '首页');
    expect(following.pixels, 0);
    expect(first.pixels, 510);
    await openBottomPage(tester, '消息');
    expect(selected.last, isNull);
    await openBottomPage(tester, '首页');
    expect(selected.last, 2);
    expect(positionFor(2), same(following));
    await openBottomPage(tester, '搜索');
    expect(searched, true);
    expect(find.byType(TextField), findsNothing);
  });
  testWidgets(
      'changing account discards mounted board states and scroll offsets',
      (tester) async {
    await tester.pumpWidget(shell(homeFeedOwner: 'first', longFeed: true));
    await tester.pumpAndSettle();
    final latest = find.byKey(const ValueKey('test-feed-3'));
    final scroll = tester.widget<ListView>(latest).controller!;
    scroll.jumpTo(510);
    await tester.pumpAndSettle();
    await tester.tap(homeTab('following'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(shell(homeFeedOwner: 'second', longFeed: true));
    await tester.pumpAndSettle();
    expect(latest.hitTestable(), findsOneWidget);
    expect(scroll.offset, 0);
  });

  testWidgets('obsolete bottom bar preferences are ignored', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.show_bottom_bar': 'false',
      'weibo.appearance.bottom_supertopics': 'true',
      'weibo.appearance.bottom_subscriptions': 'true',
    });
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final bar = tester
        .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation));
    expect(bar.destinations.map((destination) => destination.label),
        ['首页', '搜索', '新微博', '消息', '我的']);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).drawer, isNull);
  });
  testWidgets('my identity uses the verified nickname and cached avatar widget',
      (tester) async {
    const name = '阿青';
    const url = 'https://tvax1.sinaimg.cn/avatar.jpg';
    const profile = UserProfile(
      uid: '1',
      name: name,
      avatar: url,
      description: '',
      containerId: null,
      identity: UserIdentity(verification: Verification.organization),
    );
    await tester.pumpWidget(shell(profile: profile));
    await openBottomPage(tester, '我的');
    final avatar = tester.widget<CachedAvatar>(find.byType(CachedAvatar));
    expect(avatar.url, url);
    expect((avatar.child as Text).data, '阿');
    expect(find.text(name), findsWidgets);
    expect(find.text('V'), findsOneWidget);
    await tester.pumpWidget(shell(name: name));
    await tester.pumpAndSettle();
    expect(tester.widget<CachedAvatar>(find.byType(CachedAvatar)).url, isNull);
    expect(find.text('阿'), findsOneWidget);
    expect(find.text('V'), findsNothing);
  });

  testWidgets('timeline refresh limit is selected in a shared sheet',
      (tester) async {
    final limit = ValueNotifier(3);
    addTearDown(limit.dispose);
    await tester.pumpWidget(shell(timelinePageLimit: limit));
    await openBottomPage(tester, '我的');
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    final row = find.widgetWithText(AppRow, '每次刷新加载页数');
    await tester.scrollUntilVisible(row, 120,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(row), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget);
    await tester.tap(find.descendant(of: sheet, matching: find.text('5')));
    await tester.pumpAndSettle();
    expect(limit.value, 5);
    expect(tester.widget<AppRow>(row).value, '5');
  });

  testWidgets('opening account settings preserves the current session',
      (tester) async {
    var logins = 0;
    var logouts = 0;
    await tester.pumpWidget(shell(
        onLogin: () => logins++,
        onClearSession: () async {
          logouts++;
        }));
    await openBottomPage(tester, '我的');
    expect(find.text('登录与账号'), findsNothing);
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('登录与账号'), 150,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('登录与账号'));
    await tester.tap(find.text('登录与账号'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(logins, 0);
    expect(logouts, 0);
    await tester.tap(find.text('退出登录'));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    expect(find.text('退出会清除本机登录信息和离线消息，下次需重新登录。'), findsOneWidget);
    expect(logouts, 0);
    await tester.tap(find.descendant(of: dialog, matching: find.text('退出登录')));
    await tester.pumpAndSettle();
    expect(logouts, 1);
    await tester.tap(find.text('登录与账号'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重新登录'));
    await tester.pumpAndSettle();
    expect(logins, 1);
    expect(logouts, 1);
  });

  group('settings search', () {
    Future<void> openSettings(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 6000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      await openBottomPage(tester, '我的');
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
    }

    testWidgets('Timeline order is searchable and defaults to newest first',
        (tester) async {
      addTearDown(FeedRefreshSettings.resetForTest);
      await openSettings(tester);
      await tester.enterText(find.byType(TextField), '逆序');
      await tester.pumpAndSettle();
      expect(find.text('从新到旧'), findsOneWidget);
      await tester.tap(find.text('刷新后浏览位置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从旧到新'));
      await tester.pumpAndSettle();
      expect(
          FeedRefreshSettings.refreshOrder.value, FeedRefreshOrder.oldestFirst);
      expect(find.text('从旧到新'), findsOneWidget);
    });

    testWidgets('keyword filters rows and hides other sections',
        (tester) async {
      await openSettings(tester);
      expect(find.text('搜索设置'), findsOneWidget);
      expect(find.text('浏览、媒体与交互'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  IP ');
      await tester.pumpAndSettle();
      expect(find.text('显示 IP 属地'), findsOneWidget);
      expect(find.text('浏览、媒体与交互'), findsOneWidget);
      expect(find.text('外观与显示'), findsNothing);
      await tester.enterText(find.byType(TextField), '属地');
      await tester.pumpAndSettle();
      expect(find.text('显示 IP 属地'), findsOneWidget);
      expect(find.text('通知与隐私'), findsNothing);
      await tester.enterText(find.byType(TextField), '触感');
      await tester.pumpAndSettle();
      expect(find.text('触感反馈'), findsWidgets);
      expect(find.text('数据、支持与关于'), findsNothing);
      expect(find.text('浏览、媒体与交互'), findsOneWidget);
      expect(find.text('通知与隐私'), findsNothing);
    });

    testWidgets('feed action switch appears for all search keywords',
        (tester) async {
      await openSettings(tester);
      final row = find.widgetWithText(AppSwitchRow, '信息流显示转评赞按钮');
      for (final keyword in ['转评赞', '转发', '评论', '点赞', 'actions', 'buttons']) {
        await tester.enterText(find.byType(TextField), keyword);
        await tester.pumpAndSettle();
        expect(find.text('浏览、媒体与交互'), findsOneWidget);
        expect(row, findsOneWidget);
      }
      expect(tester.widget<AppSwitchRow>(row).value, isTrue);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.widget<AppSwitchRow>(row).value, isFalse);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.widget<AppSwitchRow>(row).value, isTrue);
    });

    testWidgets('filtered AMOLED switch stays disabled without a handler',
        (tester) async {
      await openSettings(tester);
      await tester.enterText(find.byType(TextField), '纯黑');
      await tester.pumpAndSettle();
      expect(find.text('通知与隐私'), findsNothing);
      final row = find.widgetWithText(AppSwitchRow, 'AMOLED 纯黑暗色');
      expect(row, findsOneWidget);
      expect(tester.widget<AppSwitchRow>(row).onChanged, isNull);
    });

    testWidgets('unmatched query shows empty state and clear restores',
        (tester) async {
      await openSettings(tester);
      await tester.enterText(find.byType(TextField), 'zzzz不存在');
      await tester.pumpAndSettle();
      expect(find.text('没有找到相关设置'), findsOneWidget);
      expect(find.text('外观与显示'), findsNothing);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('没有找到相关设置'), findsNothing);
      expect(find.text('外观与显示'), findsOneWidget);
      expect(find.text('浏览、媒体与交互'), findsOneWidget);
    });

    testWidgets(
        'shared tab swipe switch defaults on and matches profile search',
        (tester) async {
      addTearDown(() => TabSwipeSettings.setEnabled(true));
      await openSettings(tester);
      await tester.enterText(find.byType(TextField), '个人主页');
      await tester.pumpAndSettle();
      final row = find.widgetWithText(AppSwitchRow, '标签页左右滑动切换');
      expect(row, findsOneWidget);
      expect(tester.widget<AppSwitchRow>(row).value, isTrue);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.widget<AppSwitchRow>(row).value, isFalse);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.widget<AppSwitchRow>(row).value, isTrue);
    });
  });

  testWidgets('hot search preference reaches the search route after restart',
      (tester) async {
    final states = <bool>[];
    Widget app() => shell(showHotSearch: states.add);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await openBottomPage(tester, '搜索');
    await openBottomPage(tester, '我的');
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '热搜');
    await tester.pumpAndSettle();
    final toggle = find.widgetWithText(AppSwitchRow, '搜索页显示热搜');
    await tester.scrollUntilVisible(toggle, 120,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(toggle), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await openBottomPage(tester, '搜索');
    expect(states, [true, false]);
  });

  testWidgets('Me omits topics, subscriptions and account login',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.bottom_supertopics': 'true',
      'weibo.appearance.bottom_subscriptions': 'true',
    });
    var subscriptions = 0;
    await tester.pumpWidget(shell(onSubscriptions: () => subscriptions++));
    await tester.pumpAndSettle();
    expect(_bottomTab('超话'), findsNothing);
    expect(_bottomTab('订阅'), findsNothing);
    await openBottomPage(tester, '我的');
    expect(find.text('订阅'), findsNothing);
    expect(find.text('登录与账号'), findsNothing);
    expect(find.text('超话社区'), findsNothing);
    expect(subscriptions, 0);
  });

  testWidgets('search is selected as a bottom destination', (tester) async {
    await tester.pumpWidget(shell(rootTabs: true));
    await tester.pumpAndSettle();
    await openBottomPage(tester, '搜索');
    expect(
        tester
            .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation))
            .selectedIndex,
        1);
  });

  testWidgets('root search retains input when switching destinations',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.search_hot_feed': 'false'});
    await tester.pumpWidget(shell(rootTabs: true));
    await tester.pumpAndSettle();
    await openBottomPage(tester, '搜索');
    await tester.enterText(find.byType(TextField), '保留搜索词');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(
        Navigator.of(tester.element(find.byType(SearchPage))).canPop(), false);
    await openBottomPage(tester, '消息');
    await openBottomPage(tester, '搜索');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '保留搜索词');
  });

  testWidgets('root destination restores and a changed owner clears old input',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues(
        {'weibo.appearance.search_hot_feed': 'false'});
    await tester.pumpWidget(shell(rootTabs: true));
    await tester.pumpAndSettle();
    await openBottomPage(tester, '搜索');
    await tester.enterText(find.byType(TextField), '旧账号输入');
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
    expect(
        tester
            .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation))
            .selectedIndex,
        1);
    await tester.enterText(find.byType(TextField), '旧账号输入');
    await tester.pumpWidget(shell(rootTabs: true, rootOwner: 2));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compose opens the editor callback', (tester) async {
    var opened = false;
    await tester.pumpWidget(shell(onCompose: () => opened = true));
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(
        find.descendant(
            of: find.byType(AppBar), matching: find.byIcon(Icons.add)),
        findsNothing);
    await openBottomPage(tester, '新微博');
    expect(opened, isTrue);
    expect(
        tester
            .widget<GlassBottomNavigation>(find.byType(GlassBottomNavigation))
            .selectedIndex,
        0);
  });

  testWidgets(
      'embedded Me profile defers hidden cold-start fetch, auto-refreshes on stale revisit, throttles fresh revisits, and honors refreshRevision',
      (tester) async {
    var profileFetches = 0;
    var postVersion = 1;
    final refreshRevision = ValueNotifier<int>(0);
    final interval = ValueNotifier<Duration>(const Duration(minutes: 5));
    addTearDown(refreshRevision.dispose);
    addTearDown(interval.dispose);

    Widget buildHost() => ValueListenableBuilder<int>(
          valueListenable: refreshRevision,
          builder: (context, rev, _) => ValueListenableBuilder<Duration>(
            valueListenable: interval,
            builder: (context, maxAge, _) => shell(
              accountPage: (context, scroll, openSettings) => ProfilePage(
                uid: '12',
                scrollController: scroll,
                refreshRevision: rev,
                revisitRefreshInterval: maxAge,
                getJson: (uri) async {
                  if (uri.host == 'weibo.com') return {'ok': 0};
                  if (!uri.queryParameters.containsKey('containerid')) {
                    profileFetches++;
                    return {
                      'ok': 1,
                      'data': {
                        'userInfo': {
                          'id': 12,
                          'screen_name': '我自己',
                          'followers_count': 8,
                          'follow_count': 37,
                        },
                        'tabsInfo': {
                          'tabs': [
                            {'tab_type': 'weibo', 'containerid': 'posts'},
                          ],
                        },
                      },
                    };
                  }
                  return {
                    'ok': 1,
                    'data': {
                      'statuses': [
                        {'idstr': '$postVersion', 'text': '我的微博第$postVersion版'},
                      ],
                    },
                  };
                },
                onOpenSettings: openSettings,
                selfTabs: const [
                  ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
                ],
              ),
            ),
          ),
        );

    await tester.pumpWidget(buildHost());
    await tester.pumpAndSettle();
    expect(profileFetches, 0);

    await openBottomPage(tester, '我的');
    await tester.pumpAndSettle();
    expect(profileFetches, 1);
    expect(find.text('我的微博第1版'), findsOneWidget);

    // Rapid switch away and back within revisitRefreshInterval skips duplicate refresh.
    await openBottomPage(tester, '首页');
    await openBottomPage(tester, '我的');
    await tester.pumpAndSettle();
    expect(profileFetches, 1);

    // Explicit refreshRevision (e.g. after publishing a post) forces refresh even when not stale.
    postVersion = 2;
    refreshRevision.value++;
    await tester.pumpAndSettle();
    expect(profileFetches, 2);
    expect(find.text('我的微博第2版'), findsOneWidget);

    // Stale revisit (interval == 0) automatically refreshes when returning to Me.
    interval.value = Duration.zero;
    await openBottomPage(tester, '首页');
    postVersion = 3;
    await openBottomPage(tester, '我的');
    await tester.pumpAndSettle();
    expect(profileFetches, 3);
    expect(find.text('我的微博第3版'), findsOneWidget);
  });
}

// The glass renderer paints two label layers but exposes one semantic tab.
Finder _bottomTab(String label) => find.descendant(
    of: find.byType(GlassBottomNavigation),
    matching: find.bySemanticsLabel(label));
