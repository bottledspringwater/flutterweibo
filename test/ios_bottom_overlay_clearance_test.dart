import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/client_shell.dart';
import 'package:flutterweibo/navigation/glass_bottom_navigation.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/profile/profile_reading.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_position.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';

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

void _configureViewport(
  WidgetTester tester, {
  required double width,
  required double height,
  required double topInset,
  required double bottomInset,
}) {
  const dpr = 3.0;
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = Size(width * dpr, height * dpr);
  tester.view.viewPadding =
      FakeViewPadding(top: topInset * dpr, bottom: bottomInset * dpr);
  tester.view.padding =
      FakeViewPadding(top: topInset * dpr, bottom: bottomInset * dpr);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetViewPadding();
    tester.view.resetPadding();
  });
}

void main() {
  for (final scenario in [
    (
      name: 'iOS Face ID (34pt home indicator)',
      platform: TargetPlatform.iOS,
      top: 59.0,
      bottom: 34.0,
      expectedHeight: 60.0,
    ),
    (
      name: 'Android gesture bar (16pt)',
      platform: TargetPlatform.android,
      top: 32.0,
      bottom: 16.0,
      expectedHeight: 55.8,
    ),
    (
      name: 'Android 3-button nav (0pt)',
      platform: TargetPlatform.android,
      top: 24.0,
      bottom: 0.0,
      expectedHeight: 50.0,
    ),
  ]) {
    testWidgets(
      'Home return-to-reading pill clears bottom navigation on ${scenario.name}',
      (tester) async {
        FlutterSecureStorage.setMockInitialValues({});
        _configureViewport(
          tester,
          width: 393,
          height: 852,
          topInset: scenario.top,
          bottomInset: scenario.bottom,
        );

        final posts = [
          for (var id = 40; id >= 1; id--)
            WeiboPost(
              id: '$id',
              author: 'Author $id',
              text: 'Post body $id\nLine 2\nLine 3',
            ),
        ];
        final store = _MemoryReadingStore(posts);
        final controller = FeedController(
          readingStore: store,
          load: (_) async => FeedPage(posts: posts),
        );
        addTearDown(store.dispose);
        addTearDown(controller.dispose);
        await controller.restoreTimeline('1');

        double? resolvedBottomInset;
        late ScrollController feedScroll;
        await tester.pumpWidget(
          wrapWithAppLiquidGlass(
            MaterialApp(
              theme: ThemeData(platform: scenario.platform),
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: ClientShell(
                accountStatus: 'logged in',
                authenticated: true,
                onLogin: () {},
                onSearch: (_, __) {},
                onProfile: () {},
                onClearSession: () async {},
                onFeedSelected: (_) {},
                feedBuilder: (index, scroll) => Builder(
                  builder: (feedContext) {
                    feedScroll = scroll;
                    resolvedBottomInset =
                        ClientShell.homeFeedBottomInsetOf(feedContext);
                    return FeedList(
                      topContentInset:
                          ClientShell.homeFeedTopInsetOf(feedContext),
                      bottomOverlayClearance: resolvedBottomInset,
                      scrollController: scroll,
                      controller: controller,
                      storageKey: 'clearance-$index',
                      hasSession: true,
                      onOpenSession: () {},
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final showNewer = find.widgetWithText(ReadingFeedButton, '查看新微博');
        expect(showNewer, findsNothing);
        scrollControllerToTop(feedScroll);
        await tester.pumpAndSettle();

        final returnBtn = find.widgetWithText(ReadingFeedButton, '回到刚才');
        expect(returnBtn, findsOneWidget);

        final navRect = tester.getRect(find.byType(GlassBottomNavigation));
        final btnRect = tester.getRect(returnBtn);
        expect(navRect.height, closeTo(scenario.expectedHeight, 0.1));
        expect(resolvedBottomInset, closeTo(navRect.height, 0.1));
        expect(btnRect.bottom, closeTo(navRect.top - 12, 0.5));
        expect(btnRect.bottom, lessThan(navRect.top));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'Embedded profile resume pill clears bottom navigation on iOS',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      _configureViewport(
        tester,
        width: 393,
        height: 852,
        topInset: 59,
        bottomInset: 34,
      );

      final dir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('ios-profile-clearance-')))!;
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      addTearDown(() async {
        store.dispose();
        await dir.delete(recursive: true);
      });

      final posts = [
        for (var id = 40; id >= 1; id--)
          WeiboPost(
            id: '$id',
            author: '测试用户',
            text: 'Profile post $id\nLine 2\nLine 3',
          ),
      ];
      final entry = ProfileReadingEntry(
        scope: 'feed:all',
        section: 'feed',
        originalOnly: false,
        position: const ReadingPosition(id: 'post:15', leading: 0, pixels: 600),
        page: ProfileSectionPage(posts: posts),
      );
      await tester.runAsync(() async {
        await store.saveSharedSnapshot(
          '1',
          'profile:2:reading-options',
          {'record': true, 'show': true},
          protect: true,
        );
        await store.saveSharedSnapshot(
          '1',
          'profile:2:reading-positions',
          {
            'last': entry.scope,
            'entries': [entry.toJson()],
          },
        );
      });

      Future<Map<String, dynamic>> getJson(Uri uri) async {
        if (uri.host == 'weibo.com') return {'ok': 0};
        if (!uri.queryParameters.containsKey('containerid')) {
          return {
            'ok': 1,
            'data': {
              'userInfo': {'id': 2, 'screen_name': '测试用户'},
              'tabsInfo': {
                'tabs': [
                  {'tab_type': 'weibo', 'title': '微博', 'containerid': 'posts'}
                ]
              }
            }
          };
        }
        return {
          'ok': 1,
          'data': {
            'statuses': [
              for (var id = 40; id >= 1; id--)
                {
                  'idstr': '$id',
                  'text': 'Profile post $id\nLine 2\nLine 3',
                  'user': {'id': 2, 'screen_name': '测试用户'},
                }
            ]
          }
        };
      }

      await tester.pumpWidget(
        wrapWithAppLiquidGlass(
          ReadingScope(
            store: store,
            child: MaterialApp(
              theme: ThemeData(platform: TargetPlatform.iOS),
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: ClientShell(
                accountStatus: 'logged in',
                authenticated: true,
                onLogin: () {},
                onSearch: (_, __) {},
                onProfile: () {},
                onClearSession: () async {},
                onFeedSelected: (_) {},
                feedBuilder: (index, scroll) => ListView(
                  controller: scroll,
                  children: const [SizedBox(height: 1200)],
                ),
                accountPageBuilder: (context, scroll, openSettings) =>
                    ProfilePage(
                  uid: '2',
                  scrollController: scroll,
                  onOpenSettings: openSettings,
                  selfTabs: [
                    ProfileSelfTab(
                      id: 'history',
                      label: '历史',
                      builder: (_, __) => const SizedBox.shrink(),
                    ),
                  ],
                  getJson: getJson,
                ),
              ),
            ),
          ),
        ),
      );
      // Let SQLite-backed ReadingStore and ProfilePage finish initial load.
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
      }

      // Switch to 「我的」 tab.
      await tester.tap(find.descendant(
        of: find.byType(GlassBottomNavigation),
        matching: find.byIcon(Icons.person_outline),
      ));
      for (var i = 0; i < 120 && find.text('继续浏览').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
      }
      await tester.pump(const Duration(milliseconds: 100));

      final resumeBtn = find.widgetWithText(ReadingFeedButton, '继续浏览');
      expect(resumeBtn, findsOneWidget);

      final navRect = tester.getRect(find.byType(GlassBottomNavigation));
      final btnRect = tester.getRect(resumeBtn);
      expect(navRect.height, closeTo(GlassBottomNavigation.overlayClearance + 10, 0.1));
      expect(btnRect.bottom, closeTo(navRect.top - 12, 0.5));
      expect(btnRect.bottom, lessThan(navRect.top));
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 50));
      expect(resumeBtn, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    },
  );
}
