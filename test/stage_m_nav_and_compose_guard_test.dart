import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/feed/feed_actions_settings.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/navigation/home_top_bar_glass_settings.dart';
import 'package:flutterweibo/navigation/tab_swipe_settings.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/notification_category_selector.dart';
import 'package:flutterweibo/reading/reading_position.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/ui/app_ui.dart';

const _guardKey = 'weibo.appearance.long_press_to_compose';
const _hint = '误点了发微博？可开启“长按底栏加号发微博”';
const _messagesLayout = {'weibo.appearance.message_layout': 'notifications'};
const _homePages = ValueKey('home-board-pages');
const _messagePages = ValueKey('messages-tab-pages');

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final (brightness, black) in [
    (Brightness.light, false),
    (Brightness.dark, false),
    (Brightness.dark, true),
  ]) {
    testWidgets('native bottom tab contrast in $brightness / $black',
        (tester) async {
      final theme = buildAppTheme(brightness, pureBlack: black);
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          bottomNavigationBar: GlassBottomNavigation(
            selectedIndex: 0,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: 'Home',
              ),
              NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
            ],
            onDestinationSelected: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final colors = theme.colorScheme;
      expect(find.byType(GlassTabBar), findsNothing);
      expect(find.text('Home'), findsNothing);
      expect(find.text('Search'), findsNothing);
      Color iconColor(IconData icon) =>
          IconTheme.of(tester.element(find.byIcon(icon))).color!;
      expect(iconColor(Icons.home), colors.primary);
      expect(iconColor(Icons.search), colors.onSurface.withValues(alpha: .56));
      final decoration = tester
          .widget<DecoratedBox>(find
              .descendant(
                  of: find.byType(GlassBottomNavigation),
                  matching: find.byType(DecoratedBox))
              .first)
          .decoration as BoxDecoration;
      expect(
          decoration.color,
          theme.scaffoldBackgroundColor
              .withValues(alpha: black ? .86 : .82));
      expect(find.byIcon(Icons.home), findsOneWidget);
    });
  }

  testWidgets('home, search and messages use the same glass tab strip',
      (tester) async {
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({..._messagesLayout});
    await _pumpShell(tester);

    final homeTabs = find.byType(HomeStyleTabs<String>);
    final homeLabel =
        find.descendant(of: homeTabs, matching: find.byType(Text)).first;
    final homeStyle = tester.widget<Text>(homeLabel).style;
    expect(tester.getSize(homeTabs).height,
        TopBarMetrics.of(tester.element(homeTabs)).innerToolbarHeight);
    expect(find.byType(AppGlassBar), findsOneWidget);

    await tester.tap(_bottomTab('搜索'));
    await tester.pumpAndSettle();
    final searchTabs = find.byType(HomeStyleTabs<SearchKind>);
    expect(tester.getSize(searchTabs).height,
        TopBarMetrics.of(tester.element(searchTabs)).scopeStripHeight);
    expect(tester.widget<Text>(find.text('综合')).style, homeStyle);
    expect(find.byType(AppGlassBar), findsOneWidget);
    expect(tester.getBottomLeft(find.byType(TextField)).dy,
        lessThan(tester.getTopLeft(searchTabs).dy));
    await tester.tap(find.text('用户'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-active-SearchKind.users')),
        findsOneWidget);

    await tester.tap(_bottomTab('消息'));
    await tester.pumpAndSettle();
    final messagesTabs = find.byType(HomeStyleTabs<MessageKind?>);
    expect(tester.getSize(messagesTabs).height,
        TopBarMetrics.of(tester.element(messagesTabs)).innerToolbarHeight);
    expect(tester.widget<Text>(find.text('@我的')).style, homeStyle);
    expect(find.byType(AppGlassBar), findsOneWidget);
    final filter = find.byType(NotificationCategorySelector);
    expect(tester.getRect(filter).left,
        greaterThanOrEqualTo(tester.getRect(messagesTabs).right));
    expect(tester.getCenter(filter).dy, tester.getCenter(messagesTabs).dy);
    await tester.tap(find.text('评论'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('收到的评论'), findsOneWidget);
    await tester.tap(find.text('私信'));
    await tester.pumpAndSettle();
    expect(filter, findsNothing);

    await HomeTopBarGlassSettings.setEnabled(false);
    addTearDown(() => HomeTopBarGlassSettings.setEnabled(true));
    await tester.pumpAndSettle();
    expect(find.byType(AppGlassBar), findsNothing);
    await tester.tap(_bottomTab('搜索'));
    await tester.pumpAndSettle();
    expect(find.byType(AppGlassBar), findsNothing);
    expect(find.byKey(const ValueKey('search-active-SearchKind.users')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home swipe keeps the highlight moving until the board settles',
      (tester) async {
    final builtFeeds = <int>{};
    await _pumpShell(tester, feedBuilder: (id, _) {
      builtFeeds.add(id);
      return const SizedBox.expand();
    });

    final tabs = find.byType(HomeStyleTabs<String>);
    final latest = find.descendant(of: tabs, matching: find.text('最新微博'));
    final following = find.descendant(of: tabs, matching: find.text('全部关注'));
    final sliding = find.byKey(const ValueKey('home-active-sliding'));
    final page = find.byKey(_homePages);
    final view = tester.widget<PageView>(page);
    expect(view.physics, isA<SnappyPageScrollPhysics>());
    expect(builtFeeds, {3});
    Color? labelColor(Finder label) => tester.widget<Text>(label).style!.color;
    final activeColor = labelColor(latest);
    final inactiveColor = labelColor(following);

    final rect = tester.getRect(page);
    final gesture = await tester.startGesture(
      Offset(rect.left + rect.width * .85, rect.center.dy),
    );
    await gesture.moveBy(const Offset(-24, 0));
    await gesture.moveBy(Offset(-rect.width * .35, 0));
    await tester.pump();
    expect(sliding, findsOneWidget);
    final firstCenter = tester.getCenter(sliding).dx;
    expect(firstCenter, greaterThan(tester.getCenter(latest).dx));

    await gesture.moveBy(Offset(-rect.width * .4, 0));
    await tester.pump();
    expect(view.controller!.page, greaterThan(.5));
    expect(sliding, findsOneWidget);
    expect(tester.getCenter(sliding).dx, greaterThan(firstCenter));
    expect(
        tester.getCenter(sliding).dx, lessThan(tester.getCenter(following).dx));
    expect(labelColor(latest), isNot(isIn([activeColor, inactiveColor])));
    expect(labelColor(following), isNot(isIn([activeColor, inactiveColor])));
    expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'latest');
    expect(builtFeeds, {3});

    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'following');
    expect(sliding, findsNothing);
    expect(find.byKey(const ValueKey('home-active-following')), findsOneWidget);
    expect(builtFeeds, {3, 2});
  });

  testWidgets('message swipes settle on the matching tab and filter',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({..._messagesLayout});
    final opened = <MessageKind?>{};
    await _pumpShell(tester, onMessagePageBuilt: opened.add);
    await tester.tap(_bottomTab('消息'));
    await tester.pumpAndSettle();
    _expectMessageTab(tester, MessageKind.reposts, filter: '@我的微博');

    await _swipePage(tester, _messagePages, next: false);
    _expectMessageTab(tester, null);
    expect(opened, {MessageKind.reposts, null});

    // A nonadjacent tap opens only its destination.
    await tester.tap(find.text('赞').hitTestable());
    await tester.pumpAndSettle();
    _expectMessageTab(tester, MessageKind.likes);
    expect(opened, {MessageKind.reposts, null, MessageKind.likes});

    await _swipePage(tester, _messagePages, next: false);
    _expectMessageTab(tester, MessageKind.comments, filter: '收到的评论');
    await _swipePage(tester, _messagePages, next: false);
    _expectMessageTab(tester, MessageKind.reposts, filter: '@我的微博');
    await _swipePage(tester, _messagePages, next: true);
    _expectMessageTab(tester, MessageKind.comments, filter: '收到的评论');
    await _swipePage(tester, _messagePages, next: true);
    _expectMessageTab(tester, MessageKind.likes);
  });

  testWidgets(
      'message swipe smoothly interpolates top bar highlight and indicator during drag',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({..._messagesLayout});
    final opened = <MessageKind?>{};
    await _pumpShell(tester, onMessagePageBuilt: opened.add);
    await tester.tap(_bottomTab('消息'));
    await tester.pumpAndSettle();
    _expectMessageTab(tester, MessageKind.reposts, filter: '@我的微博');

    final theme =
        Theme.of(tester.element(find.byType(HomeStyleTabs<MessageKind?>)));
    final onSurface = theme.colorScheme.onSurface;
    final onSurfaceVariant = theme.colorScheme.onSurfaceVariant;

    Color labelColor(String label) => tester
        .widget<Text>(find.descendant(
          of: find.byType(HomeStyleTabs<MessageKind?>),
          matching: find.text(label),
        ))
        .style!
        .color!;

    final page = _messagePager();
    final width = tester.getSize(page).width;
    final gesture = await tester.startGesture(tester.getCenter(page));
    await gesture.moveBy(Offset(-width * 0.45, 0));
    await tester.pump();

    expect(opened.contains(MessageKind.comments), isFalse);
    final atColor = labelColor('@我的');
    final cmtColor = labelColor('评论');
    expect(atColor, isNot(equals(onSurface)));
    expect(atColor, isNot(equals(onSurfaceVariant)));
    expect(cmtColor, isNot(equals(onSurface)));
    expect(cmtColor, isNot(equals(onSurfaceVariant)));

    final sliding = find.byKey(const ValueKey('messages-active-sliding'));
    expect(sliding, findsOneWidget);
    final atCenter = tester.getCenter(find.text('@我的')).dx;
    final cmtCenter = tester.getCenter(find.text('评论')).dx;
    final slidingCenter = tester.getCenter(sliding).dx;
    expect(slidingCenter, greaterThan(atCenter));
    expect(slidingCenter, lessThan(cmtCenter));

    await gesture.moveBy(Offset(-width * 0.25, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    _expectMessageTab(tester, MessageKind.comments, filter: '收到的评论');
    expect(sliding, findsNothing);
    expect(opened, contains(MessageKind.comments));
  });

  testWidgets('consecutive message swipes keep the second drag in progress',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({..._messagesLayout});
    await _pumpShell(tester);
    await tester.tap(_bottomTab('消息'));
    await tester.pumpAndSettle();
    _expectMessageTab(tester, MessageKind.reposts, filter: '@我的微博');

    final page = _messagePager();
    final view = tester.widget<PageView>(page);
    expect(view.physics, isA<SnappyPageScrollPhysics>());
    final controller = view.controller!;
    final rect = tester.getRect(page);
    final start = Offset(rect.left + rect.width * .85, rect.center.dy);
    final first = await tester.startGesture(start);
    await first.moveBy(const Offset(-24, 0));
    await first.moveBy(Offset(-rect.width * .25, 0));
    // End exactly on Comments so the next drag can start before its rebuild.
    await first.moveBy(Offset(controller.offset - rect.width * 2, 0));
    expect(controller.page, 2);
    await first.up();

    final second = await tester.startGesture(start);
    await second.moveBy(const Offset(-24, 0));
    await second.moveBy(Offset(-rect.width * .35, 0));
    await tester.pump();
    final tabs = find.byType(HomeStyleTabs<MessageKind?>);
    expect(tester.widget<HomeStyleTabs<MessageKind?>>(tabs).selected,
        MessageKind.comments);
    expect(controller.page, greaterThan(2));
    expect(controller.page, lessThan(3));
    expect(
        find.byKey(const ValueKey('messages-active-sliding')), findsOneWidget);

    await second.moveBy(Offset(-rect.width * .4, 0));
    await second.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    _expectMessageTab(tester, MessageKind.likes);
    expect(controller.page, 3);
  });

  testWidgets('tab swipe switch disables both pagers, keeps taps and persists',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({..._messagesLayout});
    addTearDown(() => TabSwipeSettings.setEnabled(true));
    await _pumpShell(tester);
    await tester.tap(_bottomTab('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '标签页');
    await tester.pumpAndSettle();
    final title = find.text('标签页左右滑动切换');
    await tester.scrollUntilVisible(title, 120,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(title), alignment: .5);
    await tester.pumpAndSettle();
    final row = find.ancestor(of: title, matching: find.byType(AppSwitchRow));
    expect(tester.widget<AppSwitchRow>(row).value, isTrue);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(tester.widget<AppSwitchRow>(row).value, isFalse);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    for (final remount in [false, true]) {
      if (remount) {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpShell(tester);
      }
      if (!remount) await tester.tapAt(tester.getCenter(_bottomTab('首页')));
      await tester.pumpAndSettle();
      final homeTabs = find.byType(HomeStyleTabs<String>);
      final initialBoard = remount ? 'following' : 'latest';
      final tapLabel = remount ? '最新微博' : '全部关注';
      final targetBoard = remount ? 'latest' : 'following';
      expect(tester.widget<HomeStyleTabs<String>>(homeTabs).selected,
          initialBoard);
      await _swipePage(tester, _homePages, next: !remount);
      expect(tester.widget<HomeStyleTabs<String>>(homeTabs).selected,
          initialBoard);
      await tester.tap(find.text(tapLabel).hitTestable());
      await tester.pumpAndSettle();
      expect(
          tester.widget<HomeStyleTabs<String>>(homeTabs).selected, targetBoard);

      await tester.tap(_bottomTab('消息'));
      await tester.pumpAndSettle();
      final initialMsgKind = remount ? MessageKind.comments : MessageKind.reposts;
      final initialMsgFilter = remount ? '收到的评论' : '@我的微博';
      final msgTapLabel = remount ? '@我的' : '评论';
      final targetMsgKind = remount ? MessageKind.reposts : MessageKind.comments;
      final targetMsgFilter = remount ? '@我的微博' : '收到的评论';
      final targetMsgPage = remount ? 1 : 2;
      _expectMessageTab(tester, initialMsgKind, filter: initialMsgFilter);
      await _swipePage(tester, _messagePages, next: !remount);
      _expectMessageTab(tester, initialMsgKind, filter: initialMsgFilter);
      await tester.tap(find.text(msgTapLabel).hitTestable());
      await tester.pumpAndSettle();
      _expectMessageTab(tester, targetMsgKind, filter: targetMsgFilter);
      expect(
        tester.widget<PageView>(_messagePager()).controller!.page,
        targetMsgPage,
      );
    }
  });

  testWidgets('settings can turn off a saved long-press guard', (tester) async {
    FlutterSecureStorage.setMockInitialValues({_guardKey: 'true'});
    await _pumpShell(tester);
    await tester.tap(_compose);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);

    final hold = await tester.startGesture(tester.getCenter(_compose));
    await hold.moveBy(const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(ActionComposer), findsNothing);
    await hold.cancel();
    await tester.pumpAndSettle();

    await tester.tap(_bottomTab('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '长按底栏');
    await tester.pumpAndSettle();
    final label = find.text('长按底栏加号发微博');
    await tester.scrollUntilVisible(label, 180,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(label);
    await tester.pumpAndSettle();
    final row = find.ancestor(of: label, matching: find.byType(AppSwitchRow));
    expect(tester.widget<AppSwitchRow>(row).value, isTrue);
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(await _savedGuard(tester), 'false');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(_compose);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
  });

  testWidgets('quick empty exit offers to enable the persisted guard',
      (tester) async {
    await _pumpShell(tester);
    await tester.tap(_compose);
    await tester.pumpAndSettle();
    await _leaveComposer(tester);
    expect(find.text(_hint), findsOneWidget);
    await tester.tap(find.text('开启'));
    await tester.pumpAndSettle();
    expect(find.text('已开启'), findsOneWidget);
    expect(await _savedGuard(tester), 'true');

    await tester.tap(_compose);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsNothing);

    final feedback = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate')
          feedback.add(call.arguments);
        return null;
      },
    );
    await tester.longPress(_compose);
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    expect(feedback, contains('HapticFeedbackType.mediumImpact'));
    await _leaveComposer(tester);
    expect(find.text(_hint), findsNothing);
  });

  testWidgets('quick exit with an attached photo stays quiet', (tester) async {
    final image = File('assets/weibo_emoji/'
        '4cac4bd975c4899ce585577a2c87e6b04b89a4d96cdd5e376be6916ddc74660d.png');
    await _pumpShell(tester, draft: OriginalPostDraft(photos: [image]));
    await tester.tap(_compose);
    await tester.pumpAndSettle();
    await _leaveComposer(tester);
    expect(find.text(_hint), findsNothing);
  });

  testWidgets(
      'slow and nonempty exits stay quiet, and the hint is once per session',
      (tester) async {
    await _pumpShell(tester);
    await tester.tap(_compose);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await _leaveComposer(tester);
    expect(find.text(_hint), findsNothing);

    await tester.tap(_compose);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.tap(find.descendant(
        of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(find.text(_hint), findsNothing);

    await tester.tap(_compose);
    await tester.pumpAndSettle();
    await _leaveComposer(tester);
    expect(find.text(_hint), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(_hint), findsNothing);

    await tester.tap(_compose);
    await tester.pumpAndSettle();
    await _leaveComposer(tester);
    expect(find.text(_hint), findsNothing);
  });

  testWidgets(
      'single-tap bottom scroll-to-top followed by return pill prompts double-tap-only switch',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await _pumpShell(
      tester,
      feedBuilder: (boardId, scroll) => boardId == 3
          ? Builder(
              builder: (context) => ListView(
                controller: scroll,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 160),
                    child: ElevatedButton(
                      onPressed: BottomTabTapGuardScope.maybeOf(context),
                      child: const Text('回到刚才触发'),
                    ),
                  ),
                  const SizedBox(height: 1600),
                ],
              ),
            )
          : const SizedBox.shrink(),
    );

    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.controller!.offset, greaterThanOrEqualTo(120));

    await tester.tap(_bottomTab('首页'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(list.controller!.offset, list.controller!.position.minScrollExtent);
    await tester.tap(find.text('回到刚才触发'));
    await tester.pumpAndSettle();

    const prompt = '误触底栏回顶了吗？可设为“仅双击回顶”';
    expect(find.text(prompt), findsOneWidget);
    await tester.tap(find.text('切换为仅双击回顶'));
    await tester.pumpAndSettle();

    final saved = await tester.runAsync<String?>(
      () => const FlutterSecureStorage(
        aOptions: AndroidOptions(storageNamespace: 'weibo_ui'),
      ).read(key: 'weibo.appearance.bottom_double_tap_top_only'),
    );
    expect(saved, 'true');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'settings interaction gestures expose unified long-press actions and comment reply button only',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await FeedActionsSettings.load();
    addTearDown(() async {
      FlutterSecureStorage.setMockInitialValues({});
      await FeedActionsSettings.load();
    });
    final actions = PostActionsApi(
      getJson: (_) async => {'ok': 1},
      postForm: (_, __) async => {'ok': 1},
    );
    await _pumpShell(tester, actions: actions);

    await tester.tap(_bottomTab('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();

    expect(find.text('信息流长按点赞'), findsNothing);

    await tester.enterText(find.byType(TextField), '转评赞');
    await tester.pumpAndSettle();
    final actionsTitle = find.text('长按才触发转评赞');
    await tester.scrollUntilVisible(actionsTitle, 180,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(actionsTitle), alignment: .5);
    await tester.pumpAndSettle();
    expect(FeedActionsSettings.longPressActions.value, isFalse);
    await tester.tap(actionsTitle);
    await tester.pumpAndSettle();
    expect(FeedActionsSettings.longPressActions.value, isTrue);

    expect(find.text('仅点回复按钮才回复评论'), findsNothing);
  });
}

Finder _bottomTab(String label) => find.descendant(
    of: find.byType(GlassBottomNavigation),
    matching: find.bySemanticsLabel(label));

Finder get _compose => _bottomTab('新微博');

Finder _messagePager() => find.descendant(
    of: find.byKey(_messagePages), matching: find.byType(PageView));

Future<void> _swipePage(WidgetTester tester, Key key,
    {required bool next}) async {
  final page = key == _messagePages ? _messagePager() : find.byKey(key);
  final width = tester.getSize(page).width;
  await tester.drag(page, Offset(width * (next ? -.65 : .65), 0));
  await tester.pumpAndSettle();
}

void _expectMessageTab(WidgetTester tester, MessageKind? kind,
    {String? filter}) {
  final tabs = tester.widget<HomeStyleTabs<MessageKind?>>(
      find.byType(HomeStyleTabs<MessageKind?>));
  expect(tabs.selected, kind);
  expect(find.byKey(ValueKey('messages-active-$kind')).hitTestable(),
      findsOneWidget);
  if (filter == null) {
    expect(find.byType(NotificationCategorySelector), findsNothing);
  } else {
    expect(find.byTooltip(filter), findsOneWidget);
  }
}

Future<void> _pumpShell(WidgetTester tester,
    {OriginalPostDraft? draft,
    ValueChanged<MessageKind?>? onMessagePageBuilt,
    Widget Function(int, ScrollController)? feedBuilder,
    PostActionsApi? actions}) async {
  await TabSwipeSettings.load();
  Future<Map<String, dynamic>> get(Uri _) async => {'ok': 0};
  final shell = Builder(
      builder: (context) => ClientShell(
            feedBuilder: feedBuilder ?? (_, __) => const SizedBox.shrink(),
            onFeedSelected: (_) {},
            accountStatus: '',
            authenticated: true,
            onLogin: () {},
            onSearch: (_, __) {},
            onProfile: () {},
            onClearSession: () async {},
            searchBuilder: (_, controller, __) => SearchPage(
              api: SearchApi(getJson: get, readHistory: () async => []),
              detailApi: PostDetailApi(getJson: get),
              embedded: true,
              tabController: controller,
            ),
            chatsBuilder: (_, __, ___) {
              onMessagePageBuilt?.call(null);
              return const SizedBox.shrink();
            },
            notificationFeedBuilder: (_, kind, __, ___) {
              onMessagePageBuilt?.call(kind);
              return const SizedBox.shrink();
            },
            onNewPost: () async {
              var empty = false;
              await Navigator.of(context).push<bool>(MaterialPageRoute(
                fullscreenDialog: true,
                builder: (_) => ActionComposer(
                  title: Copy.newPost,
                  original: draft,
                  send: (_) async {},
                  onEmptyExit: () => empty = true,
                ),
              ));
              return empty;
            },
          ));
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: actions == null ? shell : PostActions(api: actions, child: shell),
  ));
  await tester.pumpAndSettle();
}

Future<void> _leaveComposer(WidgetTester tester) async {
  expect(find.byType(ActionComposer), findsOneWidget);
  await tester.tap(find.descendant(
      of: find.byType(AppBar), matching: find.byIcon(Icons.close)));
  await tester.pumpAndSettle();
  expect(find.byType(ActionComposer), findsNothing);
}

Future<String?> _savedGuard(WidgetTester tester) async =>
    await tester.runAsync<String?>(
      () => const FlutterSecureStorage(
        aOptions: AndroidOptions(storageNamespace: 'weibo_ui'),
      ).read(key: _guardKey),
    );
