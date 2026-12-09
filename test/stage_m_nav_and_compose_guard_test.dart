import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/navigation/home_top_bar_glass_settings.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/messages/notification_category_selector.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/ui/app_glass.dart';
import 'package:flutterweibo/ui/app_ui.dart';

const _guardKey = 'weibo.appearance.long_press_to_compose';
const _hint = '误点了新微博？可开启“长按才打开新微博”';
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
      expect(decoration.color, theme.scaffoldBackgroundColor);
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
    expect(tester.getSize(homeTabs).height, kToolbarHeight);
    expect(find.byType(AppGlassBar), findsOneWidget);

    await tester.tap(_bottomTab('搜索'));
    await tester.pumpAndSettle();
    final searchTabs = find.byType(HomeStyleTabs<SearchKind>);
    expect(tester.getSize(searchTabs).height, kToolbarHeight);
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
    expect(tester.getSize(messagesTabs).height, kToolbarHeight);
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

  testWidgets('swipe switches disable gestures, keep taps and persist',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({..._messagesLayout});
    await _pumpShell(tester);
    await tester.tap(_bottomTab('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    for (final label in ['首页左右滑动切换', '消息页左右滑动切换']) {
      final title = find.text(label);
      await tester.scrollUntilVisible(title, 120,
          scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(tester.element(title), alignment: .5);
      await tester.pumpAndSettle();
      final row = find.ancestor(of: title, matching: find.byType(AppSwitchRow));
      expect(tester.widget<AppSwitchRow>(row).value, isTrue);
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(tester.widget<AppSwitchRow>(row).value, isFalse);
    }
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
      expect(tester.widget<HomeStyleTabs<String>>(homeTabs).selected,
          targetBoard);

      await tester.tap(_bottomTab('消息'));
      await tester.pumpAndSettle();
      _expectMessageTab(tester, MessageKind.reposts, filter: '@我的微博');
      await _swipePage(tester, _messagePages, next: true);
      _expectMessageTab(tester, MessageKind.reposts, filter: '@我的微博');
      await tester.tap(find.text('评论').hitTestable());
      await tester.pumpAndSettle();
      _expectMessageTab(tester, MessageKind.comments, filter: '收到的评论');
      expect(
        tester.widget<PageView>(find.byKey(_messagePages)).controller!.page,
        2,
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
    final label = find.text('长按才打开新微博');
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
}

Finder _bottomTab(String label) => find.descendant(
    of: find.byType(GlassBottomNavigation),
    matching: find.bySemanticsLabel(label));

Finder get _compose => _bottomTab('新微博');

Future<void> _swipePage(WidgetTester tester, Key key,
    {required bool next}) async {
  final page = find.byKey(key);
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
    ValueChanged<MessageKind?>? onMessagePageBuilt}) async {
  Future<Map<String, dynamic>> get(Uri _) async => {'ok': 0};
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: Builder(
        builder: (context) => ClientShell(
              feedBuilder: (_, __) => const SizedBox.shrink(),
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
            )),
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
