import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/profile/profile_reading.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:flutterweibo/reading/reading_position.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';

Future<void> settleProfile(WidgetTester tester) async {
  // SQLite uses real isolate I/O; pump both its replies and the widget fake zone.
  for (var frame = 0; frame < 300; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    if (frame > 3 &&
        find
            .byType(LinearProgressIndicator, skipOffstage: false)
            .evaluate()
            .isEmpty &&
        find
            .byType(CircularProgressIndicator, skipOffstage: false)
            .evaluate()
            .isEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

Future<Map<String, dynamic>> flushProfile(
    WidgetTester tester, ReadingStore store) async {
  Map<String, dynamic>? saved;
  store
      .loadSharedSnapshot('1', 'profile:2:reading-positions')
      .then((v) => saved = v);
  // Drive the widget clock while the serialized snapshot writes finish in
  // SQLite, including on a loaded host.
  final timeout = Stopwatch()..start();
  while (saved == null && timeout.elapsed < const Duration(seconds: 20)) {
    await tester.pump();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
  }
  expect(saved, isNotNull);
  return saved!;
}

Future<void> waitReadingReady(WidgetTester tester) async {
  final menu = find.byKey(const ValueKey('profile-actions')).first;
  for (var i = 0; i < 50; i++) {
    final buttons = menu.evaluate();
    if (buttons.isNotEmpty &&
        tester.widget<GlassTopAction>(menu).onPressed != null) {
      await tester.tap(menu);
      await settleProfile(tester);
      final ready = find.text('记录浏览位置').evaluate().isNotEmpty;
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settleProfile(tester);
      if (ready) return;
    }
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
  fail('Profile reading preferences did not finish loading');
}

void main() {
  test('legacy liked snapshots cannot resume in the main profile feed', () {
    final snapshot = ProfileReadingEntry(
        scope: 'feed',
        section: 'feed',
        originalOnly: false,
        position: const ReadingPosition(id: 'post:1', leading: 0, pixels: 200),
        page: const ProfileSectionPage(
            posts: [WeiboPost(id: '1', author: '作者', text: '正文')])).toJson();
    expect(ProfileReadingEntry.fromJson(snapshot), isNotNull);
    expect(ProfileReadingEntry.fromJson({...snapshot, 'postFilter': 'liked'}),
        isNull);
  });

  // Each fixture uses the same viewer and author with different server data.
  tearDown(ProfileMemoryCache.clear);

  for (final wheel in [false, true])
    testWidgets(
        'profile ${wheel ? 'mouse' : 'touch'} reopens at top and explicitly resumes an older cached row precisely',
        (tester) async {
      final dir = (await tester
          .runAsync(() => Directory.systemTemp.createTemp('profile-resume-')))!;
      final store = ReadingStore(directory: () async => dir)..owner.value = '1';
      final navigator = GlobalKey<NavigatorState>();
      var reopened = false;
      final desktop = Completer<Map<String, dynamic>>();
      Future<Map<String, dynamic>> get(Uri uri) async {
        if (uri.host == 'weibo.com') {
          if (reopened && uri.path == '/ajax/profile/info')
            return desktop.future;
          return {'ok': 0};
        }
        if (!uri.queryParameters.containsKey('containerid'))
          return {
            'ok': 1,
            'data': {
              'userInfo': {'id': 2, 'screen_name': '作者'},
              'tabsInfo': {
                'tabs': [
                  {'tab_type': 'weibo', 'containerid': 'posts'}
                ]
              }
            }
          };
        return {
          'ok': 1,
          'data': {
            'statuses': [
              for (var id = reopened ? 110 : 80;
                  id >= (reopened ? 81 : 1);
                  id--)
                {
                  'idstr': '$id',
                  'text': 'Post $id\nOne\nTwo\nThree',
                  'user': {'id': 2, 'screen_name': '作者'}
                }
            ]
          }
        };
      }

      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigator,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: ReadingScope(
            store: store,
            child: Builder(
                builder: (context) => Scaffold(
                    body: TextButton(
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => ReadingScope(
                                    store: store,
                                    child:
                                        ProfilePage(uid: '2', getJson: get)))),
                        child: const Text('打开主页'))))),
      ));
      await tester.tap(find.text('打开主页'));
      await settleProfile(tester);
      await waitReadingReady(tester);
      final target =
          find.byWidgetPredicate((w) => w is PostCard && w.post.id == '30');
      if (wheel) {
        for (var i = 0; i < 60 && target.evaluate().isEmpty; i++) {
          await tester.sendEventToBinding(PointerScrollEvent(
              position: tester.getCenter(find.byType(CustomScrollView)),
              scrollDelta: const Offset(0, 400)));
          await tester.pumpAndSettle();
        }
      } else {
        await tester.scrollUntilVisible(target, 400,
            scrollable: find.byType(Scrollable).last);
      }
      if (wheel) {
        await tester.sendEventToBinding(PointerScrollEvent(
            position: tester.getCenter(find.byType(CustomScrollView)),
            scrollDelta: const Offset(0, 45)));
      } else {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -45));
      }
      await settleProfile(tester);
      final oldY = tester.getTopLeft(target).dy;
      navigator.currentState!.pop();
      await settleProfile(tester);
      expect((await flushProfile(tester, store))['entries'], isNotEmpty);
      reopened = true;
      await tester.tap(find.text('打开主页'));
      await settleProfile(tester);
      await waitReadingReady(tester);
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      expect(scroll.offset, 0);
      expect(target, findsNothing);
      for (var i = 0; i < 200 && find.text('继续浏览').evaluate().isEmpty; i++) {
        await tester.pump();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
      }
      expect(find.text('继续浏览'), findsOneWidget);
      await tester.tap(find.text('继续浏览'));
      await settleProfile(tester);
      expect(tester.getTopLeft(target).dy, closeTo(oldY, 1));
      desktop.complete({
        'ok': 1,
        'data': {
          'user': {'id': 2},
          'tabList': [
            {'name': 'feed', 'tabName': '微博'},
            {'name': 'audio', 'tabName': '音频'}
          ]
        }
      });
      await settleProfile(tester);
      for (var i = 0;
          i < 200 &&
              find
                  .byType(HomeStyleTabs<String>, skipOffstage: false)
                  .evaluate()
                  .isEmpty;
          i++) {
        await tester.pump();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
      }
      expect(
          tester
              .widget<HomeStyleTabs<String>>(
                  find.byType(HomeStyleTabs<String>, skipOffstage: false))
              .labels,
          hasLength(2));
      expect(tester.getTopLeft(target).dy, closeTo(oldY, 1));
      await tester.pumpWidget(const SizedBox.shrink());
      await flushProfile(tester, store);
      await tester.runAsync(() async {
        store.dispose();
        await dir.delete(recursive: true);
      });
    });

  testWidgets(
      'other-profile menu offers independent record and display controls',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('profile-options-')))!;
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates
          ],
          home: ReadingScope(
              store: store,
              child: ProfilePage(uid: '2', getJson: (_) async => {'ok': 0}))));
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await settleProfile(tester);
    await waitReadingReady(tester);
    await tester.tap(find.byKey(const ValueKey('profile-actions')).first);
    await settleProfile(tester);
    expect(find.text('记录浏览位置'), findsOneWidget);
    expect(find.text('显示续读入口'), findsOneWidget);
    final label = find.text('显示续读入口');
    Finder action(Finder label) => find
        .ancestor(
            of: label,
            matching: find.byWidgetPredicate((widget) =>
                widget is Semantics && widget.properties.button == true))
        .first;
    expect(tester.widget<Semantics>(action(label)).properties.selected, isTrue);
    await tester.tap(label);
    await settleProfile(tester);
    await tester.tap(find.byKey(const ValueKey('profile-actions')).first);
    await settleProfile(tester);
    expect(
        tester.widget<Semantics>(action(label)).properties.selected, isFalse);
    final record = find.text('记录浏览位置');
    expect(
        tester.widget<Semantics>(action(record)).properties.selected, isTrue);
    await tester.tap(record);
    await settleProfile(tester);
    Map<String, dynamic>? options;
    store
        .loadSharedSnapshot('1', 'profile:2:reading-options')
        .then((v) => options = v);
    for (var i = 0; i < 500 && options == null; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(options, {'record': false, 'show': false});
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: ReadingScope(
            store: store,
            child: ProfilePage(
                key: const ValueKey('self'),
                uid: '1',
                getJson: (_) async => {'ok': 0}))));
    await settleProfile(tester);
    await tester.tap(find.byKey(const ValueKey('profile-actions')).first);
    await settleProfile(tester);
    expect(find.text('记录浏览位置'), findsNothing);
    expect(find.text('显示续读入口'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await flushProfile(tester, store);
    await tester.runAsync(() async {
      store.dispose();
      await dir.delete(recursive: true);
    });
  });
  testWidgets('continue is only offered for posts tab, ignoring saved non-post section entries',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('profile-tab-')))!;
    late ReadingStore store;
    await tester.runAsync(() async {
      store = ReadingStore(directory: () async => dir)..owner.value = '1';
      final saved = ProfileReading(store, '1', '2');
      await saved.load();
      await saved.remember(ProfileReadingEntry(
          scope: jsonEncode({
            'section': 'audio',
            'filter': null,
            'source': 'audio|null|audio',
            'original': false
          }),
          section: 'audio',
          originalOnly: false,
          position:
              const ReadingPosition(id: 'post:1', leading: 0, pixels: 200),
          page: const ProfileSectionPage(
              posts: [WeiboPost(id: '1', author: '作者', text: '已存音频')])));
      saved.dispose();
    });
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.host == 'weibo.com')
        return {
          'ok': 1,
          'data': {
            'user': {'id': 2},
            'tabList': [
              {'name': 'feed', 'tabName': '微博'},
              {'name': 'audio', 'tabName': '音频'}
            ]
          }
        };
      if (uri.queryParameters.containsKey('containerid'))
        return {
          'ok': 1,
          'data': {'statuses': []}
        };
      return {
        'ok': 1,
        'data': {
          'userInfo': {'id': 2, 'screen_name': '作者'},
          'tabsInfo': {
            'tabs': [
              {'title': '微博', 'tab_type': 'weibo', 'containerid': 'posts'}
            ]
          }
        }
      };
    }

    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: ReadingScope(
            store: store, child: ProfilePage(uid: '2', getJson: get))));
    await settleProfile(tester);
    await waitReadingReady(tester);
    expect(find.text('继续浏览'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await flushProfile(tester, store);
    await tester.runAsync(() async {
      store.dispose();
      await dir.delete(recursive: true);
    });
  });

  testWidgets(
      'switching to video or album with saved feed reading does not duplicate cards, corrupt posts, or crash on continue reading',
      (tester) async {
    final dir = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('profile-section-')))!;
    late ReadingStore store;
    await tester.runAsync(() async {
      store = ReadingStore(directory: () async => dir)..owner.value = '1';
      final saved = ProfileReading(store, '1', '2');
      await saved.load();
      await saved.remember(ProfileReadingEntry(
        scope: jsonEncode({
          'section': 'feed',
          'filter': null,
          'source': null,
          'original': false,
        }),
        section: 'feed',
        originalOnly: false,
        position: const ReadingPosition(id: 'post:15', leading: 8, pixels: 400),
        page: ProfileSectionPage(
          posts: [
            for (var id = 20; id >= 1; id--)
              WeiboPost(
                id: '$id',
                author: '目标博主',
                authorUid: '2',
                text: '主页原微博 #$id 正文内容',
              ),
          ],
        ),
      ));
      saved.dispose();
    });

    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/profile/info') {
        return {
          'ok': 1,
          'data': {
            'user': {'id': 2},
            'tabList': [
              {'name': 'feed', 'tabName': '微博'},
              {'name': 'newVideo', 'tabName': '视频'},
              {'name': 'album', 'tabName': '相册'},
            ],
          },
        };
      }
      if (uri.path == '/ajax/profile/getWaterFallContent') {
        return {
          'ok': 1,
          'data': {
            'list': [
              for (var id = 18; id >= 15; id--)
                {
                  'idstr': '$id',
                  'text_raw': '视频专栏内容 #$id',
                  'user': {'id': 2, 'screen_name': '目标博主'},
                },
            ],
          },
        };
      }
      if (uri.path == '/ajax/profile/getImageWall') {
        return {
          'ok': 1,
          'data': {
            'album_list': [
              {
                'pic_title': '精选相册A',
                'containerid': 'album_a',
                'pic': 'https://wx1.sinaimg.cn/orj360/cover_a.jpg',
              },
              {
                'pic_title': '精选相册B',
                'containerid': 'album_b',
                'pic': 'https://wx1.sinaimg.cn/orj360/cover_b.jpg',
              },
            ],
            'list': [
              for (var i = 1; i <= 6; i++)
                {
                  'pid': 'pic_$i',
                  'pic_middle': 'https://wx1.sinaimg.cn/orj360/pic_$i.jpg',
                  'pic_big': 'https://wx1.sinaimg.cn/large/pic_$i.jpg',
                },
            ],
          },
        };
      }
      if (uri.queryParameters['containerid'] == 'posts') {
        return {
          'ok': 1,
          'data': {
            'statuses': [
              for (var id = 20; id >= 18; id--)
                {
                  'idstr': '$id',
                  'text_raw': '主页原微博 #$id 正文内容',
                  'user': {'id': 2, 'screen_name': '目标博主'},
                },
            ],
          },
        };
      }
      return {
        'ok': 1,
        'data': {
          'userInfo': {'id': 2, 'screen_name': '目标博主'},
          'tabsInfo': {
            'tabs': [
              {'title': '微博', 'tab_type': 'weibo', 'containerid': 'posts'},
            ],
          },
        },
      };
    }

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: ReadingScope(
        store: store,
        child: ProfilePage(uid: '2', getJson: get),
      ),
    ));
    Future<void> pumpRealAsync([int steps = 25]) async {
      for (var i = 0; i < steps; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
      }
      await settleProfile(tester);
    }

    await pumpRealAsync();

    // Switch to 视频: 继续浏览 hides because non-post tabs do not use reading resume;
    // switching back to 微博 shows 继续浏览 again and restores cleanly.
    final tabs = find.byType(HomeStyleTabs<String>);
    expect(find.text('继续浏览'), findsOneWidget);
    await tester.tap(find.descendant(of: tabs, matching: find.text('视频')));
    await pumpRealAsync();
    expect(find.textContaining('视频专栏内容 #18'), findsOneWidget);
    expect(find.text('继续浏览'), findsNothing);

    await tester.tap(find.descendant(of: tabs, matching: find.text('微博')));
    await pumpRealAsync();
    expect(find.text('继续浏览'), findsOneWidget);

    await tester.tap(find.text('继续浏览'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(find.text('继续浏览'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(find.text('主页原微博 #15 正文内容'), findsOneWidget);
    expect(
      find.text('主页原微博 #20 正文内容', skipOffstage: false).evaluate().length,
      lessThanOrEqualTo(1),
    );

    // Scroll back to top, switch to 相册 (which has horizontal sub-album links +
    // grid images), scroll on 相册, and verify non-post scroll does NOT save a
    // non-feed reading position.
    expect(find.byKey(const ValueKey('profile-back-to-top-pill')), findsNothing);
    for (var i = 0;
        i < 6 &&
            find.descendant(of: tabs, matching: find.text('相册')).evaluate().isEmpty;
        i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
      await pumpRealAsync();
    }
    await tester.tap(find.descendant(of: tabs, matching: find.text('相册')));
    await pumpRealAsync();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('profile-subalbum-menu')), findsOneWidget);
    expect(find.text('继续浏览'), findsNothing);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
    await pumpRealAsync();

    // Switching back to 微博 after browsing 相册 still behaves cleanly without crash.
    await tester.tap(find.descendant(of: tabs, matching: find.text('微博')));
    await pumpRealAsync();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    final snapshot = await flushProfile(tester, store);
    final entries = (snapshot['entries'] as List).cast<Map<String, dynamic>>();
    expect(entries.every((e) => e['section'] == 'feed'), isTrue);
    await tester.runAsync(() async {
      store.dispose();
      await dir.delete(recursive: true);
    });
  });
}
