import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/account_library_api.dart';
import 'package:flutterweibo/feed/account_library_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/navigation/tab_swipe_settings.dart';
import 'package:flutterweibo/profile/profile_chrome.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/profile/profile_people_page.dart';
import 'package:flutterweibo/reading/offline_library_page.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/settings/app_preferences_store.dart';
import 'package:flutterweibo/supertopics/super_topics_page.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';
import 'package:flutterweibo/ui/app_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    AppPreferencesStore.instance.resetForTest();
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() => TabSwipeSettings.setEnabled(true));

  test('tab swipe defaults on and persists across settings reloads', () async {
    await TabSwipeSettings.load();
    expect(TabSwipeSettings.enabled.value, isTrue);

    await TabSwipeSettings.setEnabled(false);
    const key = 'weibo.navigation.tab_horizontal_swipe';
    expect(await const FlutterSecureStorage().read(key: key), 'false');
    await TabSwipeSettings.setEnabled(true);
    FlutterSecureStorage.setMockInitialValues({key: 'false'});
    await TabSwipeSettings.load();
    expect(TabSwipeSettings.enabled.value, isFalse);
  });

  for (final (key, enabled) in [
    ('weibo.navigation.home_horizontal_swipe', false),
    ('weibo.appearance.messages_horizontal_swipe', false),
    ('weibo.appearance.profile_horizontal_swipe', true),
  ]) {
    test('legacy $key resolves to $enabled', () async {
      FlutterSecureStorage.setMockInitialValues({key: 'false'});
      await TabSwipeSettings.load();
      expect(TabSwipeSettings.enabled.value, enabled);
    });
  }

  test('tab swipe uses the shared critically damped spring', () {
    final spring = SnappyPageScrollPhysics.defaultSpring;
    expect(spring.stiffness, 620.0);
    expect(spring.mass, 0.5);
    expect(spring.damping * spring.damping, closeTo(4 * .5 * 620, 1e-9));
    expect(const SnappyPageScrollPhysics().spring, same(spring));
  });

  testWidgets('the single shell switch disables swipes across tabbed surfaces',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'weibo.appearance.message_layout': 'notifications',
    });
    await TabSwipeSettings.load();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(
      ClientShell(
        feedBuilder: (_, __) => const SizedBox.expand(),
        onFeedSelected: (_) {},
        accountStatus: '',
        authenticated: true,
        onLogin: () {},
        onSearch: (_, __) {},
        onProfile: () {},
        onClearSession: () async {},
        notificationFeedBuilder: (_, __, ___, ____) => const SizedBox.expand(),
      ),
      navigator: navigator,
    ));
    await tester.pumpAndSettle();
    await tester.tap(_destination('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '标签页');
    await tester.pumpAndSettle();
    final title = find
        .text(lookupAppLocalizations(const Locale('zh')).tabHorizontalSwipe);
    await tester.scrollUntilVisible(title, 120,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(title), alignment: .5);
    await tester.pumpAndSettle();
    final toggle =
        find.ancestor(of: title, matching: find.byType(AppSwitchRow));
    expect(toggle, findsOneWidget);
    expect(tester.widget<AppSwitchRow>(toggle).value, isTrue);
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(TabSwipeSettings.enabled.value, isFalse);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    await tester.tap(_destination('首页'));
    await tester.pumpAndSettle();
    final home = find.byKey(const ValueKey('home-board-pages'));
    final homeController = tester.widget<PageView>(home).controller!;
    final startPage = homeController.page;
    await _drag(tester, home, next: startPage == 0);
    expect(homeController.page, startPage);

    await tester.tap(_destination('消息'));
    await tester.pumpAndSettle();
    final messages = find.descendant(
      of: find.byKey(const ValueKey('messages-tab-pages')),
      matching: find.byType(PageView),
    );
    final messageTabs = find.byType(HomeStyleTabs<MessageKind?>);
    final before =
        tester.widget<HomeStyleTabs<MessageKind?>>(messageTabs).selected;
    await _drag(tester, messages, next: before != MessageKind.values.last);
    expect(tester.widget<HomeStyleTabs<MessageKind?>>(messageTabs).selected,
        before);

    for (final surface in _Surface.values) {
      final requests = <Uri>[];
      Future<void> run() async {
        final page = _buildSurface(surface, requests);
        navigator.currentState!
            .push(MaterialPageRoute<void>(builder: (_) => page));
        await _pumpSurface(tester, surface);
        final body = _bodyFor(surface);
        final selected = _selection(tester, surface);
        final beforeDrag = requests.toList();
        await _drag(tester, body, settle: () => _pumpSurface(tester, surface));
        expect(_selection(tester, surface), selected, reason: surface.name);
        expect(requests, beforeDrag, reason: surface.name);
        navigator.currentState!.pop();
        await _pumpSurface(tester, surface);
      }

      if (surface == _Surface.offline) {
        await tester.runAsync(run);
      } else {
        await run();
      }
    }
  });

  for (final surface in _Surface.values.where((s) => s != _Surface.profile)) {
    testWidgets('${surface.name} selects and loads a tab only after a swipe',
        (tester) async {
      await TabSwipeSettings.load();
      final requests = <Uri>[];
      Future<void> run() async {
        await tester.pumpWidget(_app(_buildSurface(surface, requests)));
        await _pumpSurface(tester, surface);
        final before = requests.toList();
        final body = _bodyFor(surface);
        final initial = _selection(tester, surface);
        final rect = tester.getRect(body);
        final gesture = await tester
            .startGesture(Offset(rect.left + rect.width * .8, rect.center.dy));
        await gesture.moveBy(const Offset(-24, 0));
        await gesture.moveBy(Offset(-rect.width * .6, 0));
        await tester.pump();
        expect(_selection(tester, surface), initial);
        expect(requests, before);
        await gesture.up();
        await _pumpSurface(tester, surface);
        expect(_selection(tester, surface), isNot(initial));
        if (surface != _Surface.offline) {
          expect(requests.length, greaterThan(before.length));
          final after = requests.toList();
          await _drag(tester, body,
              next: false, settle: () => _pumpSurface(tester, surface));
          expect(_selection(tester, surface), initial);
          expect(requests, after);
        }
        expect(tester.takeException(), isNull);
        if (surface == _Surface.offline) {
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }

      if (surface == _Surface.offline) {
        await tester.runAsync(run);
      } else {
        await run();
      }
    });
  }

  for (final embedded in [false, true]) {
    testWidgets(
        'profile drag translates the body and preserves edges (Me=$embedded)',
        (tester) async {
      await TabSwipeSettings.load();
      await tester.pumpWidget(_app(_profile(embedded: embedded)));
      await tester.pumpAndSettle();

      final scroll = find.byType(CustomScrollView).first;
      final rect = tester.getRect(scroll);
      final group = find
          .descendant(
            of: find.byType(SliverHorizontalSlide),
            matching: find.byType(SliverMainAxisGroup),
          )
          .first;
      double bodyX() => tester
          .renderObject<RenderSliver>(group)
          .getTransformTo(null)
          .getTranslation()
          .x;
      String selected() => tester
          .widget<ProfileTabSwipeDetector>(find.byType(ProfileTabSwipeDetector))
          .selected;
      final initial = selected();
      final x = bodyX();
      final y = rect.top + rect.height * .72;

      await tester.dragFrom(
          Offset(rect.right - 26, y), Offset(-rect.width * .6, 0));
      await tester.pumpAndSettle();
      expect(selected(), initial);
      expect(bodyX(), x);

      final gesture =
          await tester.startGesture(Offset(rect.left + rect.width * .8, y));
      await gesture.moveBy(const Offset(-86, 0));
      await tester.pump();
      expect(selected(), initial);
      expect(bodyX(), closeTo(x - 86, .5));
      await gesture.moveBy(const Offset(-180, 0));
      await tester.pump();
      expect(bodyX(), closeTo(x - 266, .5));
      await gesture.up();
      await tester.pumpAndSettle();
      final target = embedded ? 'comments' : 'album';
      expect(selected(), target);
      expect(bodyX(), x);

      await tester.dragFrom(
          Offset(rect.left + 26, y), Offset(rect.width * .6, 0));
      await tester.pumpAndSettle();
      expect(selected(), target);
      expect(bodyX(), x);

      final tab = find.byKey(ValueKey('profile-tab-$initial')).hitTestable();
      await tester.tap(tab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(selected(), initial);
      expect(bodyX(), lessThan(x));
      await tester.pumpAndSettle();
      expect(bodyX(), x);
    });
  }
}

enum _Surface {
  profile,
  search,
  detail,
  accountLibrary,
  people,
  offline,
  topics
}

Widget _app(Widget page, {GlobalKey<NavigatorState>? navigator}) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      navigatorKey: navigator,
      home: page,
    );

Finder _destination(String label) => find.descendant(
    of: find.byType(GlassBottomNavigation),
    matching: find.bySemanticsLabel(label));

Finder _bodyFor(_Surface surface) => switch (surface) {
      _Surface.profile ||
      _Surface.detail =>
        find.byType(CustomScrollView).first,
      _ => find.byType(PageView).hitTestable(),
    };

Object? _selection(WidgetTester tester, _Surface surface) => switch (surface) {
      _Surface.profile => tester
          .widget<ProfileTabSwipeDetector>(find.byType(ProfileTabSwipeDetector))
          .selected,
      _Surface.search => tester
          .widget<HomeStyleTabs<SearchKind>>(
              find.byType(HomeStyleTabs<SearchKind>))
          .selected,
      _Surface.detail => tester
          .widget<HomeStyleTabs<DetailTab>>(
              find.byType(HomeStyleTabs<DetailTab>))
          .selected,
      _Surface.accountLibrary => tester
          .widget<HomeStyleTabs<AccountLibraryTab>>(
              find.byType(HomeStyleTabs<AccountLibraryTab>))
          .selected
          .index,
      _Surface.people => tester
          .widget<AppSegmentedControl<ProfilePeopleKind>>(
              find.byType(AppSegmentedControl<ProfilePeopleKind>))
          .value,
      _Surface.offline =>
        find.byType(ReadingHistoryPage).evaluate().isNotEmpty &&
            tester
                    .widget<PageView>(_bodyFor(_Surface.offline))
                    .controller
                    ?.page
                    ?.round() ==
                1,
      _Surface.topics => tester
          .widget<AppSegmentedControl<bool>>(
              find.byType(AppSegmentedControl<bool>))
          .value,
    };

Future<void> _pumpSurface(WidgetTester tester, _Surface surface) async {
  if (surface != _Surface.offline) {
    await tester.pumpAndSettle();
    return;
  }
  await tester.pump();
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 30));
  }
}

Future<void> _drag(WidgetTester tester, Finder body,
    {bool next = true, Future<void> Function()? settle}) async {
  final rect = tester.getRect(body);
  final x = rect.left + rect.width * (next ? .82 : .18);
  await tester.dragFrom(Offset(x, rect.top + rect.height * .72),
      Offset(rect.width * (next ? -.65 : .65), 0));
  await (settle?.call() ?? tester.pumpAndSettle());
}

Widget _buildSurface(_Surface surface, List<Uri> requests) {
  Future<Map<String, dynamic>> get(Uri uri) async {
    requests.add(uri);
    return switch (uri.path) {
      '/ajax/statuses/config' => {'ok': 1, 'data': 2},
      '/ajax/favorites/all_fav' => {
          'ok': 1,
          'total_page': 1,
          'data': {'status': []},
        },
      '/ajax/statuses/likelist' || '/ajax/profile/topicContent' => {
          'ok': 1,
          'total_page': 1,
          'data': {'list': []},
        },
      '/ajax/friendships/friends' => {'ok': 1, 'users': []},
      '/ajax/stopic/cates' => {
          'data': [
            {'id': 1}
          ]
        },
      '/ajax/stopic/list' => {'data': []},
      '/statuses/show' => {'ok': 0},
      '/comments/hotflow' || '/api/attitudes/show' => {
          'ok': 1,
          'data': {'data': [], 'max': 0},
        },
      _ => {
          'ok': 1,
          'data': {'cards': []}
        },
    };
  }

  final detailApi = PostDetailApi(getJson: get);
  return switch (surface) {
    _Surface.profile => _profile(),
    _Surface.search => SearchPage(
        api: SearchApi(getJson: get),
        detailApi: detailApi,
        initialQuery: 'test'),
    _Surface.detail => PostDetailPage(
        initial: const WeiboPost(id: '11', author: 'Author', text: 'Post'),
        api: detailApi),
    _Surface.accountLibrary => AccountLibraryPage(
        uid: '2',
        api: AccountLibraryApi(getJson: get),
        detailApi: detailApi,
        onLogin: () {}),
    _Surface.people => ProfilePeoplePage(
        uid: '2', getJson: get, initialKind: ProfilePeopleKind.following),
    _Surface.offline => _offline(detailApi),
    _Surface.topics => SuperTopicsPage(api: SuperTopicApi(getJson: get)),
  };
}

Widget _offline(PostDetailApi api) {
  final dir = Directory.systemTemp.createTempSync('unified-tab-swipe-');
  final store = ReadingStore(directory: () async => dir)..owner.value = '2';
  addTearDown(() async {
    await store.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return OfflineLibraryPage(
      store: store, uid: '2', api: api, includeHistory: true);
}

Widget _profile({bool embedded = false}) => ProfilePage(
      uid: '2',
      getJson: _profileJson,
      selfTabs: [
        if (embedded) ...[
          const ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
          ProfileSelfTab(
            id: 'comments',
            label: '评论',
            builder: (_, __) => ListView(
              children: const [Text('Me comments')],
            ),
          ),
        ],
      ],
    );

Future<Map<String, dynamic>> _profileJson(Uri uri) async {
  if (uri.path == '/ajax/profile/info') {
    return {
      'ok': 1,
      'data': {
        'user': {'id': 2, 'screen_name': 'Profile'},
        'tabList': [
          {'name': 'feed', 'tabName': '微博'},
          {'name': 'album', 'tabName': '相册'},
        ],
      },
    };
  }
  if (!uri.queryParameters.containsKey('containerid') &&
      uri.host == 'm.weibo.cn') {
    return {
      'ok': 1,
      'data': {
        'userInfo': {'id': 2, 'screen_name': 'Profile'},
        'tabsInfo': {
          'tabs': [
            {'tab_type': 'weibo', 'containerid': 'posts'}
          ],
        },
      },
    };
  }
  return {
    'ok': 1,
    'data': {
      'list': [],
      'statuses': [
        for (var index = 1; index < 10; index++)
          {'idstr': '$index', 'text': 'Profile post $index'},
      ],
    },
  };
}
