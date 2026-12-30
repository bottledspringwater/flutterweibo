import 'dart:async';
import 'dart:io';

import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/profile/profile_liked_posts_page.dart';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/profile/profile_chrome.dart';
import 'package:flutterweibo/profile/follow_groups.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/profile/profile_people_page.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/navigation/tab_swipe_settings.dart';
import 'package:flutterweibo/navigation/top_tab_double_tap_settings.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';

void main() {
  _selfProfileTests();
  _profileRevisitTests();
  testWidgets('scrolling the profile loads the next page only once',
      (tester) async {
    final cursors = <String?>[];
    final nextPage = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(MaterialApp(
      home: ProfilePage(
        uid: '12',
        getJson: (uri) async {
          if (uri.host == 'weibo.com') return {'ok': 0};
          if (!uri.queryParameters.containsKey('containerid')) {
            return {
              'ok': 1,
              'data': {
                'userInfo': {'id': 12, 'screen_name': '作者'},
                'tabsInfo': {
                  'tabs': [
                    {'tab_type': 'weibo', 'containerid': 'posts'},
                  ],
                },
              },
            };
          }
          final cursor = uri.queryParameters['since_id'];
          cursors.add(cursor);
          if (cursor != null) return nextPage.future;
          return {
            'ok': 1,
            'data': {
              'cardlistInfo': {'since_id': 'cursor-2'},
              'statuses': [
                for (var index = 1; index <= 8; index++)
                  {'idstr': '$index', 'text': '首屏微博 $index'},
              ],
            },
          };
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(cursors, [null]);

    final scroll = find.byType(CustomScrollView);
    for (var attempt = 0; attempt < 3; attempt++) {
      await tester.drag(scroll, const Offset(0, -560));
      await tester.pump();
    }
    expect(cursors, [null, 'cursor-2']);
    nextPage.complete({
      'ok': 1,
      'data': {
        'statuses': [
          {'idstr': '9', 'text': '下一页微博'},
        ],
      },
    });
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('下一页微博'), 150);
    expect(find.text('下一页微博'), findsOneWidget);
    expect(cursors, [null, 'cursor-2']);
  });

  testWidgets(
      'late enrichment cannot overwrite refreshed totals or update disposed page',
      (tester) async {
    final replies = <Completer<Map<String, dynamic>>>[];
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ProfilePage(
            uid: '12',
            getJson: (uri) async {
              if (uri.host == 'weibo.com') {
                final reply = Completer<Map<String, dynamic>>();
                replies.add(reply);
                return reply.future;
              }
              return {
                'ok': 1,
                'data': {
                  'userInfo': {
                    'id': 12,
                    'screen_name': '作者',
                    'followers_count': 8
                  }
                }
              };
            })));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('粉丝 8'), findsOneWidget);
    await tester
        .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
        .onRefresh();
    replies[1].complete({
      'ok': 1,
      'data': {
        'user': {
          'id': 12,
          'status_total_counter': {'total_cnt': 0}
        }
      }
    });
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('转评赞 0'), findsOneWidget);
    replies[0].complete({
      'ok': 1,
      'data': {
        'user': {
          'id': 12,
          'status_total_counter': {'total_cnt': 99}
        }
      }
    });
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('转评赞 0'), findsOneWidget);
    await tester
        .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
        .onRefresh();
    await tester.pumpWidget(const SizedBox.shrink());
    replies[2].complete({
      'ok': 1,
      'data': {
        'user': {
          'id': 12,
          'status_total_counter': {'total_cnt': 1}
        }
      }
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed desktop enrichment preserves mobile profile',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ProfilePage(
            uid: '12',
            getJson: (uri) async {
              if (uri.host == 'weibo.com')
                throw Exception('desktop unavailable');
              return {
                'ok': 1,
                'data': {
                  'userInfo': {
                    'id': 12,
                    'screen_name': '作者',
                    'followers_count': 8
                  }
                }
              };
            })));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('粉丝 8'), findsOneWidget);
    expect(find.textContaining('转评赞'), findsNothing);
    expect(find.text('个人资料加载失败，请重试。'), findsNothing);
  });

  testWidgets(
      'desktop counter enriches profile and preserves formatted followers',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ProfilePage(
            uid: '12',
            getJson: (uri) async {
              if (uri.host == 'weibo.com') {
                return {
                  'ok': 1,
                  'data': {
                    'user': {
                      'id': 12,
                      'status_total_counter': {'total_cnt': '42'}
                    }
                  }
                };
              }
              return {
                'ok': 1,
                'data': {
                  'userInfo': {
                    'id': 12,
                    'screen_name': '作者',
                    'followers_count': '1.2万'
                  }
                }
              };
            })));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('转评赞 42'), findsOneWidget);
    expect(find.bySemanticsLabel('粉丝 1.2万'), findsOneWidget);
  });

  testWidgets('profile metrics preserve zero and mark unavailable totals',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ProfilePage(
            uid: '12',
            getJson: (_) async => {
                  'ok': 1,
                  'data': {
                    'userInfo': {
                      'id': '12',
                      'screen_name': '作者',
                      'followers_count': 0,
                      'follow_count': 37,
                      'statuses_count': 91,
                      // A likes-only value is not a lifetime engagement total.
                      'attitudes_count': 18,
                    }
                  }
                })));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('粉丝 0'), findsOneWidget);
    expect(find.bySemanticsLabel('关注 37'), findsOneWidget);
    expect(find.textContaining('转评赞'), findsNothing);
    expect(find.text('全部微博 (91)'), findsOneWidget);
  });

  testWidgets('missing follower and following counts remain visible as unknown',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ProfilePage(
            uid: '12',
            getJson: (_) async => {
                  'ok': 1,
                  'data': {
                    'userInfo': {'id': '12', 'screen_name': '作者'}
                  }
                })));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('粉丝 —'), findsOneWidget);
    expect(find.bySemanticsLabel('关注 —'), findsOneWidget);
    expect(find.textContaining('转评赞'), findsNothing);
  });

  testWidgets('refresh without a timeline removes stale posts and pagination',
      (tester) async {
    var hasTimeline = true;
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ProfilePage(
            uid: '12',
            getJson: (uri) async {
              if (uri.queryParameters['containerid'] == null)
                return {
                  'ok': 1,
                  'data': {
                    'userInfo': {'id': '12', 'screen_name': '作者'},
                    'tabsInfo': {
                      'tabs': [
                        if (hasTimeline)
                          {'tab_type': 'weibo', 'containerid': 'timeline'}
                      ]
                    }
                  }
                };
              return {
                'ok': 1,
                'data': {
                  'cards': [
                    {
                      'mblog': {'id': '1', 'text': '旧微博'}
                    }
                  ],
                  'cardlistInfo': {'since_id': 'next'}
                }
              };
            })));
    await tester.pumpAndSettle();
    expect(find.text('旧微博'), findsOneWidget);
    hasTimeline = false;
    await tester
        .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
        .onRefresh();
    await tester.pumpAndSettle();
    expect(find.text('旧微博'), findsNothing);
    expect(find.text('加载更多'), findsNothing);
    expect(find.text('暂无法查看此用户的微博'), findsOneWidget);
  });
  testWidgets(
      'avatar opens author profile rather than post and back preserves source',
      (tester) async {
    var openedPost = false;
    final requests = <Uri>[];
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
            body: PostCard(
          post: const WeiboPost(
              id: '1', authorUid: '12', author: '作者', text: '原帖'),
          onOpen: () => openedPost = true,
          getJson: (uri) async {
            requests.add(uri);
            if (uri.queryParameters['containerid'] == null) {
              return {
                'ok': 1,
                'data': {
                  'userInfo': {
                    'id': '12',
                    'screen_name': '作者',
                    'description': '个人简介',
                    'follow_count': 2,
                    'followers_count': 3
                  },
                  'tabsInfo': {
                    'tabs': [
                      {'tab_type': 'weibo', 'containerid': 'real-container'}
                    ]
                  }
                }
              };
            }
            return {
              'ok': 1,
              'data': {
                'cards': [
                  {
                    'mblog': {
                      'id': '2',
                      'text': '主页微博',
                      'user': {'id': '12', 'screen_name': '作者'}
                    }
                  }
                ]
              }
            };
          },
        ))));
    final avatar = find.descendant(
        of: find.byType(PostCard), matching: find.byType(CachedAvatar));
    expect(tester.getSize(avatar), const Size.square(42));
    expect(
        find.descendant(of: avatar, matching: find.text('作')), findsOneWidget);
    await tester.tap(avatar);
    await tester.pumpAndSettle();
    expect(openedPost, false);
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(find.text('个人简介'), findsOneWidget);
    expect(find.text('主页微博'), findsOneWidget);
    expect(requests.last.queryParameters['containerid'], 'real-container');
    await tester.tap(find.byType(GlassCircleButton));
    await tester.pumpAndSettle();
    expect(find.text('原帖'), findsOneWidget);
  });
}

void _profileRevisitTests() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
        'profile tab swipes respect both edges and reversal on $platform',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await TabSwipeSettings.setEnabled(true);
      addTearDown(() => TabSwipeSettings.setEnabled(true));
      final scroll = ScrollController();
      final progress = ValueNotifier<double?>(1);
      addTearDown(scroll.dispose);
      addTearDown(progress.dispose);
      final selected = <String>[];
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: platform),
        home: Scaffold(
          body: ProfileTabSwipeDetector(
            tabIds: const ['first', 'middle', 'last'],
            selected: 'middle',
            onSelect: selected.add,
            pageProgress: progress,
            child: ListView.builder(
              controller: scroll,
              itemExtent: 80,
              itemCount: 30,
              itemBuilder: (_, index) => Text('Post $index'),
            ),
          ),
        ),
      ));
      scroll.jumpTo(500);
      await tester.pumpAndSettle();
      final viewport = tester.getRect(find.byType(ListView));
      final y = viewport.center.dy;

      await tester.dragFrom(
          Offset(viewport.left + 26, y), const Offset(180, 0));
      await tester.dragFrom(
          Offset(viewport.right - 26, y), const Offset(-180, 0));
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
      expect(progress.value, 1);
      expect(scroll.offset, 500);

      final gesture = await tester.startGesture(viewport.center);
      await gesture.moveBy(const Offset(-200, 0),
          timeStamp: const Duration(milliseconds: 20));
      expect(progress.value, greaterThan(1));
      // Leave a long net swipe, but end with samples moving the other way.
      for (var sample = 1; sample <= 4; sample++) {
        await gesture.moveBy(const Offset(20, 0),
            timeStamp: Duration(milliseconds: 100 + 10 * sample));
      }
      await gesture.up(timeStamp: const Duration(milliseconds: 145));
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
      expect(progress.value, 1);
      expect(scroll.offset, 500);
    });
  }

  Future<double> scrollThroughPages(
    WidgetTester tester,
    ScrollController scroll,
    _ProfileRevisitFixture fixture,
  ) async {
    for (var page = 1; page <= 2; page++) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(fixture.cursors,
          [null, for (var next = 2; next <= page + 1; next++) '$next']);
    }
    scroll.jumpTo(scroll.position.maxScrollExtent - 150);
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(120));
    return scroll.offset;
  }

  testWidgets(
      'pushed profile preserves paginated scroll on a cancelled pop and stale revisit',
      (tester) async {
    final fixture = _ProfileRevisitFixture();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      theme: ThemeData(platform: TargetPlatform.iOS),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(),
    ));
    final navigator = navigatorKey.currentState!;
    navigator.push<void>(CupertinoPageRoute<void>(
      builder: (_) => fixture.profile(scroll),
    ));
    await tester.pumpAndSettle();
    final offset = await scrollThroughPages(tester, scroll, fixture);
    final coveringRoute = CupertinoPageRoute<void>(
      builder: (_) =>
          const Scaffold(body: Center(child: Text('Covering route'))),
    );
    navigator.push(coveringRoute);
    await tester.pumpAndSettle();

    final screen = tester.getRect(find.ancestor(
      of: find.text('Covering route'),
      matching: find.byType(Scaffold),
    ));
    final back =
        await tester.startGesture(Offset(screen.left + 1, screen.center.dy));
    await back.moveBy(Offset(screen.width * .08, 0));
    await back.moveBy(Offset(screen.width * .40, 0));
    await tester.pump();
    expect(navigator.userGestureInProgress, isTrue);
    expect(coveringRoute.animation!.value, inInclusiveRange(.5, .7));
    expect(fixture.profileFetches, 1);
    expect(fixture.cursors, [null, '2', '3']);
    expect(scroll.offset, closeTo(offset, .01));

    await back.cancel();
    await tester.pumpAndSettle();
    expect(navigator.userGestureInProgress, isFalse);
    expect(coveringRoute.isCurrent, isTrue);
    expect(fixture.profileFetches, 1);
    expect(fixture.cursors, [null, '2', '3']);
    expect(scroll.offset, closeTo(offset, .01));

    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(fixture.profileFetches, 1);
    expect(fixture.cursors, [null, '2', '3']);
    expect(scroll.offset, closeTo(offset, .01));
  });

  testWidgets(
      'embedded Me keeps paginated scroll on a stale revisit deep in the feed',
      (tester) async {
    final fixture = _ProfileRevisitFixture();
    final scroll = ScrollController();
    final visible = ValueNotifier(true);
    addTearDown(scroll.dispose);
    addTearDown(visible.dispose);
    await tester.pumpWidget(_localized(ValueListenableBuilder<bool>(
      valueListenable: visible,
      child: fixture.profile(scroll, embedded: true),
      builder: (_, active, child) => Offstage(
        offstage: !active,
        child: TickerMode(enabled: active, child: child!),
      ),
    )));
    await tester.pumpAndSettle();
    final offset = await scrollThroughPages(tester, scroll, fixture);
    visible.value = false;
    await tester.pumpAndSettle();
    visible.value = true;
    await tester.pumpAndSettle();
    expect(fixture.profileFetches, 1);
    expect(fixture.cursors, [null, '2', '3']);
    expect(scroll.offset, closeTo(offset, .01));
  });
}

class _ProfileRevisitFixture {
  int profileFetches = 0;
  final cursors = <String?>[];

  Widget profile(ScrollController scroll, {bool embedded = false}) =>
      ProfilePage(
        uid: '12',
        getJson: getJson,
        scrollController: scroll,
        // A zero interval makes revisits stale without relying on wall time.
        revisitRefreshInterval: Duration.zero,
        selfTabs: embedded
            ? const [ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博')]
            : const [],
      );

  Future<Map<String, dynamic>> getJson(Uri uri) async {
    if (uri.host == 'weibo.com') return {'ok': 0};
    if (!uri.queryParameters.containsKey('containerid')) {
      profileFetches++;
      return _selfJson(uri);
    }
    final cursor = uri.queryParameters['since_id'];
    cursors.add(cursor);
    final page = int.parse(cursor ?? '1');
    return {
      'ok': 1,
      'data': {
        'cardlistInfo': {if (page < 3) 'since_id': '${page + 1}'},
        'statuses': [
          for (var index = 1; index <= 10; index++)
            {'idstr': '${page * 100 + index}', 'text': '第$page页微博 $index'},
        ],
      },
    };
  }
}

Widget _localized(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

Future<Map<String, dynamic>> _swipeProfileJson(Uri uri) async {
  if (uri.host == 'weibo.com') {
    if (uri.path == '/ajax/profile/info') {
      return {
        'ok': 1,
        'data': {
          'user': {'id': 2},
          'tabList': [
            {'name': 'feed', 'tabName': '微博'},
            {'name': 'album', 'tabName': '相册'},
            {'name': 'newVideo', 'tabName': '视频'},
          ],
        },
      };
    }
    if (uri.path == '/ajax/profile/getImageWall') {
      return {
        'ok': 1,
        'data': {
          'album_list': [
            for (var i = 1; i <= 8; i++)
              {
                'pic_title': '横向分类相册_$i',
                'containerid': 'album_$i',
              },
          ],
          'list': [],
        },
      };
    }
    return {
      'ok': 1,
      'data': {'list': []}
    };
  }
  if (!uri.queryParameters.containsKey('containerid')) {
    return {
      'ok': 1,
      'data': {
        'userInfo': {'id': 2, 'screen_name': '他人'},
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
        for (var i = 1; i <= 10; i++) {'idstr': '$i', 'text': '他人动态 #$i'},
      ],
    },
  };
}

Future<Map<String, dynamic>> _selfJson(Uri uri) async {
  if (uri.host == 'weibo.com') return {'ok': 0};
  if (!uri.queryParameters.containsKey('containerid')) {
    return {
      'ok': 1,
      'data': {
        'userInfo': {
          'id': 12,
          'screen_name': '我自己',
          'description': '经典简介',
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
        {'idstr': '1', 'text': '我的微博'},
      ],
    },
  };
}

void _selfProfileTests() {
  testWidgets('self profile is the unified classic Me page', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(_localized(ProfilePage(
      uid: '12',
      getJson: _selfJson,
      newFollowers: 3,
      onSwitchAccount: () => calls.add('switch'),
      onOpenSettings: () => calls.add('settings'),
      onEditProfile: () => calls.add('edit'),
      onFollowGroups: () => calls.add('groups'),
      onOpenPeople: (kind) => calls.add(kind.name),
      selfTabs: [
        const ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
        ProfileSelfTab(
            id: 'comments',
            label: '评论',
            builder: (_, __) => ListView(children: const [Text('我的评论')])),
        ProfileSelfTab(
            id: 'likes',
            label: '赞',
            builder: (_, active) => ListView(children: [Text('我的赞 $active')])),
        ProfileSelfTab(
            id: 'favorites',
            label: '收藏',
            builder: (_, __) => ListView(children: const [Text('我的收藏')])),
        const ProfileSelfTab(id: ProfileSelfTab.album, label: '相册'),
        ProfileSelfTab(
            id: 'history',
            label: '历史',
            builder: (_, __) => ListView(children: const [Text('浏览记录')])),
      ],
    )));
    await tester.pumpAndSettle();

    final tabs = find.byType(HomeStyleTabs<String>);
    expect(tester.widget<HomeStyleTabs<String>>(tabs).labels.values,
        ['微博', '评论', '赞', '收藏', '相册', '历史']);
    expect(find.text('离线'), findsNothing);
    expect(find.byType(GlassCircleButton), findsNothing);
    expect(find.byKey(const ValueKey('profile-actions')), findsNothing);
    expect(find.text('我自己'), findsOneWidget);
    expect(find.text('经典简介'), findsOneWidget);
    expect(find.text('我的微博'), findsOneWidget);
    expect(find.bySemanticsLabel('关注 37'), findsOneWidget);
    expect(find.bySemanticsLabel('粉丝 8, 新粉丝'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-new-followers-dot')),
        findsOneWidget);

    expect(find.byKey(const ValueKey('profile-search')), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);
    await tester.tap(find.text('切换账号'));
    await tester.tap(find.byTooltip('设置'));
    await tester.tap(find.text('编辑资料'));
    await tester.tap(find.text('关注分组 ›'));
    await tester.tap(find.bySemanticsLabel('粉丝 8, 新粉丝'));
    await tester.tap(find.bySemanticsLabel('关注 37'));
    expect(calls,
        ['switch', 'settings', 'edit', 'groups', 'newFollowers', 'following']);

    final filter = find.byKey(const ValueKey('profile-post-filter'));
    expect(
      find.descendant(
          of: find.byKey(const ValueKey('profile-tabs')), matching: filter),
      findsOneWidget,
    );

    await tester.tap(find.descendant(of: tabs, matching: find.text('赞')));
    await tester.pumpAndSettle();
    expect(find.text('我的赞 true'), findsOneWidget);
    expect(find.text('我的微博'), findsNothing);
    expect(filter, findsNothing);
    expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'likes');

    await tester.tap(find.text('微博'));
    await tester.pumpAndSettle();
    expect(find.text('我的微博'), findsOneWidget);
    expect(filter, findsOneWidget);
    expect(find.text('我的赞 false', skipOffstage: false), findsOneWidget);

    await tester.tap(find.text('相册'));
    await tester.pumpAndSettle();
    expect(filter, findsNothing);
    expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'album');
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile post filter uses anchored choice menu and reloads feed',
      (tester) async {
    final uris = <Uri>[];
    await tester.pumpWidget(_localized(ProfilePage(
      uid: '12',
      getJson: (uri) async {
        uris.add(uri);
        if (uri.queryParameters.containsKey('containerid') &&
            uri.toString().contains('107603')) {
          return {
            'ok': 1,
            'data': {
              'cards': [
                {
                  'mblog': {'idstr': 'ori-1', 'text': '原创内容'},
                },
              ],
            },
          };
        }
        return _selfJson(uri);
      },
      newFollowers: 0,
    )));
    await tester.pumpAndSettle();

    final filter = find.byKey(const ValueKey('profile-post-filter'));
    expect(filter, findsOneWidget);
    expect(find.descendant(of: filter, matching: find.text('全部微博')),
        findsOneWidget);

    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(find.text('原创微博'), findsOneWidget);

    final beforeCount = uris.length;
    await tester.tap(find.text('原创微博'));
    await tester.pumpAndSettle();
    expect(uris.length, greaterThan(beforeCount));
    expect(find.descendant(of: filter, matching: find.text('原创微博')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('other profiles keep back, search and no self-only controls',
      (tester) async {
    await tester.pumpWidget(_localized(const ProfilePage(
      uid: '12',
      getJson: _selfJson,
      newFollowers: 3,
    )));
    await tester.pumpAndSettle();
    expect(find.byType(GlassCircleButton), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-actions')), findsOneWidget);
    for (final text in ['切换账号', '编辑资料', '关注分组 ›']) {
      expect(find.text(text), findsNothing, reason: text);
    }
    final tabs = find.byType(HomeStyleTabs<String>);
    for (final label in ['评论', '收藏', '历史']) {
      expect(
          find.descendant(of: tabs, matching: find.text(label)), findsNothing,
          reason: label);
    }
    expect(
        find.byKey(const ValueKey('profile-new-followers-dot')), findsNothing);
    expect(find.bySemanticsLabel('粉丝 8'), findsOneWidget);
    final avatar = tester.getSize(find.byKey(const ValueKey('profile-avatar')));
    expect(avatar.width, 70);
  });

  testWidgets('compact profile header fits the follow button and stats badge',
      (tester) async {
    const topPadding = 44.0;
    tester.view.padding =
        FakeViewPadding(top: topPadding * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetPadding);

    Future<Map<String, dynamic>> getJson(Uri uri) async {
      if (uri.path == '/api/config') {
        return {
          'ok': 1,
          'data': {'uid': '7', 'login': true, 'st': 't'},
        };
      }
      if (uri.host == 'weibo.com' ||
          uri.queryParameters.containsKey('containerid')) {
        return _selfJson(uri);
      }
      return {
        'ok': 1,
        'data': {
          'userInfo': {
            'id': 12,
            'screen_name': '作者',
            'following': false,
            'follow_me': true,
            'follow_count': 37,
            'followers_count': 8,
          },
        },
      };
    }

    await tester.pumpWidget(PostActions(
      api: PostActionsApi(
        getJson: getJson,
        postForm: (_, __) async => throw StateError('unexpected write'),
      ),
      child: _localized(ProfilePage(uid: '12', getJson: getJson)),
    ));
    await tester.pumpAndSettle();

    final banner = find.byKey(const ValueKey('profile-banner'));
    final avatar = find.byKey(const ValueKey('profile-avatar'));
    final follow = find.byKey(const ValueKey('profile-follow'));
    final badge = find.byKey(const ValueKey('profile-follows-you'));
    final headerStack = find.ancestor(of: banner, matching: find.byType(Stack));
    final statsRow = find.ancestor(of: badge, matching: find.byType(Row));

    final bannerRect = tester.getRect(banner);
    final headerRect = tester.getRect(headerStack.first);
    final followRect = tester.getRect(follow);
    final followSurface =
        find.descendant(of: follow, matching: find.byType(Material));
    final paintedRect = tester.getRect(followSurface);
    final statsRect = tester.getRect(statsRow.first);
    final badgeRect = tester.getRect(badge);

    expect(bannerRect.height, 100.0 + topPadding);
    expect(tester.getSize(avatar), const Size.square(70));
    expect(followRect.top, bannerRect.bottom - 4);
    expect(followRect.height, 48.0);
    expect(paintedRect.height, 36.0);
    expect(paintedRect.top, bannerRect.bottom + 2);
    expect(followRect.bottom, lessThanOrEqualTo(headerRect.bottom));
    expect(follow.hitTestable(at: const Alignment(0, 0.98)), findsOneWidget);

    final followMaterial = tester.widget<Material>(followSurface);
    final colors = Theme.of(tester.element(follow)).colorScheme;
    expect(followMaterial.color, colors.onSurface);
    expect((followMaterial.shape as OutlinedBorder).side, BorderSide.none);

    final followers = find.bySemanticsLabel('粉丝 8');
    expect(tester.getRect(followers).right, lessThan(badgeRect.left));
    expect(badgeRect.right, headerRect.right - 16);
    expect(badgeRect.right, statsRect.right);
    expect(badgeRect.center.dy, statsRect.center.dy);
  });

  testWidgets('profile header action buttons use borderless solid tonal fills',
      (tester) async {
    Future<Map<String, dynamic>> otherProfile(Uri uri) async {
      if (uri.path == '/api/config') {
        return {
          'ok': 1,
          'data': {'uid': '7', 'login': true, 'st': 't'},
        };
      }
      if (uri.host == 'weibo.com' ||
          uri.queryParameters.containsKey('containerid')) {
        return _selfJson(uri);
      }
      return {
        'ok': 1,
        'data': {
          'userInfo': {
            'id': 12,
            'screen_name': '作者',
            'following': true,
            'follow_me': true,
            'follow_count': 37,
            'followers_count': 8,
          },
        },
      };
    }

    Material buttonSurface(Key key) => tester.widget<Material>(
          find.descendant(
            of: find.byKey(key),
            matching: find.byType(Material),
          ),
        );

    final followGroups = FollowGroups(
      owner: () => ('7', 1, 1),
      hasDesktopCredential: () => true,
      getJson: otherProfile,
      guardedPostJson: (_, __, ___) async => {'ok': 1},
    );
    addTearDown(followGroups.dispose);
    await tester.pumpWidget(PostActions(
      api: PostActionsApi(
        getJson: otherProfile,
        postForm: (_, __) async => throw StateError('unexpected write'),
      ),
      child: FollowGroupsScope.value(
        groups: followGroups,
        child: ProfileDirectMessageScope(
          onOpen: (_, __, ___, ____) async {},
          child: _localized(ProfilePage(uid: '12', getJson: otherProfile)),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final colors =
        Theme.of(tester.element(find.byKey(const ValueKey('profile-follow'))))
            .colorScheme;
    for (final key in const [
      ValueKey('profile-message'),
      ValueKey('profile-set-group'),
      ValueKey('profile-follow'),
    ]) {
      final surface = buttonSurface(key);
      expect(surface.color, colors.surfaceContainerHigh);
      expect((surface.shape as OutlinedBorder).side, BorderSide.none);
      expect(
        tester
            .getSize(
              find.descendant(
                of: find.byKey(key),
                matching: find.byType(Material),
              ),
            )
            .height,
        36.0,
      );
    }

    await tester.pumpWidget(_localized(ProfilePage(
      uid: '7',
      getJson: _selfJson,
      onEditProfile: () {},
      selfTabs: const [ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博')],
    )));
    await tester.pumpAndSettle();

    final editSurface = buttonSurface(const ValueKey('profile-edit'));
    final selfColors =
        Theme.of(tester.element(find.byKey(const ValueKey('profile-edit'))))
            .colorScheme;
    expect(editSurface.color, selfColors.surfaceContainerHigh);
    expect((editSurface.shape as OutlinedBorder).side, BorderSide.none);
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byKey(const ValueKey('profile-edit')),
              matching: find.byType(Material),
            ),
          )
          .height,
      36.0,
    );
  });

  testWidgets(
      'Android non-embedded profile puts back-to-top to the left of search; iOS omits it',
      (tester) async {
    Future<Map<String, dynamic>> longProfile(Uri uri) async {
      if (uri.host == 'weibo.com') return {'ok': 0};
      if (!uri.queryParameters.containsKey('containerid')) {
        return {
          'ok': 1,
          'data': {
            'userInfo': {'id': 12, 'screen_name': '作者'},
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
            for (var i = 1; i <= 25; i++)
              {'idstr': '$i', 'text': '列表微博 $i\n用于填充滚动高度内容'},
          ],
        },
      };
    }

    Widget buildForPlatform(TargetPlatform platform) => MaterialApp(
          theme: ThemeData(platform: platform),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: ProfilePage(uid: '12', getJson: longProfile),
        );

    // Android: shows back-to-top left of search, disabled at top, enabled on scroll, jumps to 0.
    await tester.pumpWidget(buildForPlatform(TargetPlatform.android));
    await tester.pumpAndSettle();

    final topBtn = find.byKey(const ValueKey('profile-scroll-to-top'));
    final searchBtn = find.byKey(const ValueKey('profile-search'));
    expect(topBtn, findsOneWidget);
    expect(searchBtn, findsOneWidget);
    expect(tester.getRect(topBtn).right,
        lessThanOrEqualTo(tester.getRect(searchBtn).left));
    expect(tester.widget<GlassTopAction>(topBtn).onPressed, isNull);

    final scroll = find.byType(CustomScrollView);
    final scrollable =
        find.descendant(of: scroll, matching: find.byType(Scrollable));
    await tester.drag(scroll, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(scrollable).position.pixels,
        greaterThan(200));
    expect(tester.widget<GlassTopAction>(topBtn).onPressed, isNotNull);

    await tester.tap(topBtn);
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
    expect(tester.widget<GlassTopAction>(topBtn).onPressed, isNull);

    // iOS: omits top-right back-to-top button.
    await tester.pumpWidget(buildForPlatform(TargetPlatform.iOS));
    await tester.pumpAndSettle();
    expect(topBtn, findsNothing);
    expect(searchBtn, findsOneWidget);
  });

  testWidgets(
      'Me page keeps tab strip pinned below status bar when scrolling and switching tabs including short album',
      (tester) async {
    Future<Map<String, dynamic>> meJson(Uri uri) async {
      if (uri.host == 'weibo.com') return {'ok': 0};
      if (!uri.queryParameters.containsKey('containerid')) {
        return {
          'ok': 1,
          'data': {
            'userInfo': {
              'id': 12,
              'screen_name': '我自己',
              'description': '经典简介',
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
            for (var i = 1; i <= 25; i++)
              {'idstr': '$i', 'text': '我的微博 $i\n多行内容撑开列表高度'},
          ],
        },
      };
    }

    final outerScroll = ScrollController();
    addTearDown(outerScroll.dispose);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(400, 800),
          padding: EdgeInsets.only(top: 44, bottom: 24),
        ),
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: ProfilePage(
            uid: '12',
            getJson: meJson,
            scrollController: outerScroll,
            onSwitchAccount: () {},
            onOpenSettings: () {},
            onEditProfile: () {},
            onFollowGroups: () {},
            selfTabs: [
              const ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
              ProfileSelfTab(
                id: 'likes',
                label: '赞',
                builder: (_, __) => ListView.builder(
                  itemCount: 30,
                  itemBuilder: (_, i) => ListTile(title: Text('赞的微博 #$i')),
                ),
              ),
              ProfileSelfTab(
                id: 'favorites',
                label: '收藏',
                builder: (_, __) => ListView.builder(
                  itemCount: 30,
                  itemBuilder: (_, i) => ListTile(title: Text('收藏微博 #$i')),
                ),
              ),
              const ProfileSelfTab(id: ProfileSelfTab.album, label: '相册'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tabsFinder = find.byKey(const ValueKey('profile-tabs'));
    final tabsWidgetFinder = find.byType(HomeStyleTabs<String>);
    final initialTabsTop = tester.getRect(tabsFinder).top;
    expect(initialTabsTop, greaterThan(150));

    // Drag down past the profile header -> tabs pin cleanly below status bar (44.0).
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(find.text('我自己').hitTestable(), findsNothing);

    // Switch through embedded tabs and empty/short Album -> tabs remain pinned at top 44.0 without re-showing ID header.
    await tester
        .tap(find.descendant(of: tabsWidgetFinder, matching: find.text('赞')));
    await tester.pumpAndSettle();
    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(find.text('我自己').hitTestable(), findsNothing);
    expect(find.text('赞的微博 #0'), findsOneWidget);

    await tester
        .tap(find.descendant(of: tabsWidgetFinder, matching: find.text('收藏')));
    await tester.pumpAndSettle();
    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(find.text('我自己').hitTestable(), findsNothing);
    expect(find.text('收藏微博 #0'), findsOneWidget);

    await tester
        .tap(find.descendant(of: tabsWidgetFinder, matching: find.text('相册')));
    await tester.pumpAndSettle();
    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(find.text('我自己').hitTestable(), findsNothing);

    await tester
        .tap(find.descendant(of: tabsWidgetFinder, matching: find.text('微博')));
    await tester.pumpAndSettle();
    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(find.text('我自己').hitTestable(), findsNothing);

    // Return to top, switch to Likes, drag inside Likes list -> collapses header & stays pinned when switching to Album.
    outerScroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.getRect(tabsFinder).top, closeTo(initialTabsTop, 0.5));

    await tester
        .tap(find.descendant(of: tabsWidgetFinder, matching: find.text('赞')));
    await tester.pumpAndSettle();
    await tester.drag(find.text('赞的微博 #1'), const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));

    await tester
        .tap(find.descendant(of: tabsWidgetFinder, matching: find.text('相册')));
    await tester.pumpAndSettle();
    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(tester.takeException(), isNull);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
        '${platform.name} Me expands the pinned header on a new pull and back opens Posts',
        (tester) async {
      final albumCursors = <String?>[];
      Future<Map<String, dynamic>> meJson(Uri uri) async {
        if (uri.path == '/ajax/profile/getImageWall') {
          final cursor = uri.queryParameters['sinceid'];
          albumCursors.add(cursor);
          return {
            'ok': 1,
            'data': {
              'album_list': [
                {
                  'pic_title': cursor == '0' ? '相册首页' : '相册续页',
                  'containerid': 'album_$cursor',
                },
              ],
              'list': [],
              'since_id': cursor == '0' ? 'album-next' : '0',
            },
          };
        }
        if (uri.host == 'weibo.com') return {'ok': 0};
        if (!uri.queryParameters.containsKey('containerid')) {
          return {
            'ok': 1,
            'data': {
              'userInfo': {'id': 12, 'screen_name': '我自己'},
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
              for (var i = 1; i <= 25; i++)
                {'idstr': '$i', 'text': '我的第 $i 条微博'},
            ],
          },
        };
      }

      final outer = ScrollController();
      addTearDown(outer.dispose);
      await tester.pumpWidget(MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 800),
          padding: const EdgeInsets.only(top: 44, bottom: 24),
          disableAnimations: platform == TargetPlatform.android,
        ),
        child: MaterialApp(
          theme: ThemeData(platform: platform),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: ProfilePage(
            uid: '12',
            getJson: meJson,
            scrollController: outer,
            selfTabs: [
              const ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
              ProfileSelfTab(
                id: 'likes',
                label: '赞',
                builder: (_, __) => ListView.builder(
                  itemCount: 40,
                  itemBuilder: (_, i) => ListTile(title: Text('赞的微博 #$i')),
                ),
              ),
              const ProfileSelfTab(id: ProfileSelfTab.album, label: '相册'),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final tabs = find.byType(HomeStyleTabs<String>);
      final strip = find.byKey(const ValueKey('profile-tabs'));
      final header = find.text('我自己').hitTestable();
      final expandedTop = find.byKey(const ValueKey('profile-scroll-to-top'));
      final back = find.byKey(const ValueKey('profile-pinned-back'));
      final initialStripTop = tester.getTopLeft(strip).dy;
      final likesList = find.byType(ListView);

      Future<void> select(String label) async {
        await tester.tap(find.descendant(of: tabs, matching: find.text(label)));
        await tester.pumpAndSettle();
        expect(outer.offset, 0);
        expect(tester.getTopLeft(strip).dy, initialStripTop);
        expect(header, findsOneWidget);
        expect(back, findsNothing);
      }

      void expectPinned() {
        expect(outer.offset, greaterThan(100));
        expect(tester.getTopLeft(strip).dy, closeTo(44, 0.5));
        expect(header, findsNothing);
        expect(back, findsOneWidget);
      }

      Future<void> expectPullExpandsHeader(
          Offset pullFrom, ScrollPosition inner) async {
        expect(inner.pixels, inner.minScrollExtent);
        final pinnedOffset = outer.offset;
        final pull = await tester.startGesture(pullFrom);
        await pull.moveBy(const Offset(0, 36));
        await tester.pump();
        final afterDragStart = outer.offset;
        await pull.moveBy(const Offset(0, 36));
        await tester.pump();
        final expandedOffset = outer.offset;
        expect(expandedOffset, lessThan(pinnedOffset));
        expect(expandedOffset, closeTo(afterDragStart - 36, 0.01));
        expect(inner.pixels, inner.minScrollExtent);
        await pull.up();
        await tester.pumpAndSettle();
        expect(outer.offset, expandedOffset);
        expect(inner.pixels, inner.minScrollExtent);
      }

      Future<void> expectPinnedBackOpensPosts() async {
        expectPinned();
        expect(tester.getTopLeft(back).dx, tester.getTopLeft(strip).dx);
        expect(tester.getTopRight(back).dx,
            lessThanOrEqualTo(tester.getTopLeft(tabs).dx));
        expect(find.byKey(const ValueKey('profile-pinned-scroll-to-top')),
            findsNothing);

        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(outer.offset, 0);
        expect(tester.widget<HomeStyleTabs<String>>(tabs).selected,
            ProfileSelfTab.posts);
        expect(find.text('我的第 1 条微博'), findsOneWidget);
        expect(tester.getTopLeft(strip).dy, initialStripTop);
        expect(header, findsOneWidget);
        expect(back, findsNothing);
      }

      if (platform == TargetPlatform.android) {
        expect(expandedTop, findsOneWidget);
        expect(tester.widget<GlassTopAction>(expandedTop).onPressed, isNull);
      } else {
        expect(expandedTop, findsNothing);
      }

      await select('赞');
      await tester.drag(find.text('赞的微博 #1'), const Offset(0, -300));
      await tester.pumpAndSettle();
      expectPinned();
      final likesPosition = tester
          .state<ScrollableState>(
              find.descendant(of: likesList, matching: find.byType(Scrollable)))
          .position;
      final pinnedOffset = outer.offset;
      expect(likesPosition.pixels, greaterThan(likesPosition.minScrollExtent));

      // Cross the inner top while keeping the same pointer down.
      final returnDrag = await tester
          .startGesture(tester.getTopLeft(likesList) + const Offset(100, 24));
      await returnDrag.moveBy(const Offset(0, 40));
      await tester.pump();
      expect(likesPosition.pixels, greaterThan(likesPosition.minScrollExtent));
      await returnDrag.moveBy(
          Offset(0, likesPosition.pixels - likesPosition.minScrollExtent + 72));
      await tester.pump();
      expect(likesPosition.pixels,
          lessThanOrEqualTo(likesPosition.minScrollExtent));
      expect(outer.offset, pinnedOffset);
      expectPinned();
      await returnDrag.up();
      await tester.pumpAndSettle();
      expect(
          likesPosition.pixels, closeTo(likesPosition.minScrollExtent, 0.01));
      expect(outer.offset, pinnedOffset);
      expectPinned();

      await expectPullExpandsHeader(tester.getCenter(likesList), likesPosition);
      await tester.drag(likesList, Offset(0, outer.offset + 40));
      await tester.pumpAndSettle();
      expect(outer.offset, 0);
      expect(tester.getTopLeft(strip).dy, initialStripTop);
      expect(header, findsOneWidget);
      expect(back, findsNothing);
      expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'likes');
      await tester.drag(find.text('赞的微博 #1'), const Offset(0, -300));
      await tester.pumpAndSettle();
      await expectPinnedBackOpensPosts();

      await select('相册');
      expect(albumCursors, ['0', 'album-next']);
      expect(find.text('相册续页'), findsOneWidget);
      final albumList = find.descendant(
          of: find.byKey(const ValueKey('profile-self-body')),
          matching: find.byType(CustomScrollView));
      expect(albumList, findsOneWidget);
      await tester.drag(albumList, const Offset(0, -500));
      await tester.pumpAndSettle();
      expectPinned();
      final albumPosition = tester
          .state<ScrollableState>(find
              .descendant(of: albumList, matching: find.byType(Scrollable))
              .first)
          .position;
      expect(albumPosition.maxScrollExtent, albumPosition.minScrollExtent);
      await expectPullExpandsHeader(tester.getCenter(albumList), albumPosition);
      await tester.drag(albumList, const Offset(0, -300));
      await tester.pumpAndSettle();
      await expectPinnedBackOpensPosts();
      expect(albumCursors, ['0', 'album-next']);
    });
  }

  testWidgets('non-embedded other-user profile tabs scroll with the page',
      (tester) async {
    Future<Map<String, dynamic>> otherJson(Uri uri) async {
      if (uri.host == 'weibo.com') {
        if (uri.path == '/ajax/profile/info') {
          return {
            'ok': 1,
            'data': {
              'user': {'id': 2},
              'tabList': [
                {'name': 'feed', 'tabName': '微博'},
                {'name': 'newVideo', 'tabName': '视频'},
              ],
            },
          };
        }
        return {'ok': 0};
      }
      if (!uri.queryParameters.containsKey('containerid')) {
        return {
          'ok': 1,
          'data': {
            'userInfo': {'id': 2, 'screen_name': '他人'},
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
            for (var i = 1; i <= 30; i++)
              {'idstr': '$i', 'text': '他人微博 #$i 正文内容'},
          ],
        },
      };
    }

    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(
        size: Size(400, 800),
        padding: EdgeInsets.only(top: 44, bottom: 24),
      ),
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ProfilePage(uid: '2', getJson: otherJson),
      ),
    ));
    await tester.pumpAndSettle();

    final tabsFinder = find.byKey(const ValueKey('profile-tabs'));
    expect(tabsFinder, findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -650));
    await tester.pumpAndSettle();
    expect(tabsFinder, findsNothing);
  });

  testWidgets(
      'disabled profile swipes and nested album drags keep the selected tab',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await TabSwipeSettings.load();
    expect(TabSwipeSettings.enabled.value, isTrue);
    await TabSwipeSettings.setEnabled(false);
    addTearDown(() => TabSwipeSettings.setEnabled(true));

    await tester.pumpWidget(
        _localized(ProfilePage(uid: '2', getJson: _swipeProfileJson)));
    await tester.pumpAndSettle();

    final tabs = find.byType(HomeStyleTabs<String>);
    expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'feed');

    await tester.drag(find.byType(CustomScrollView), const Offset(-280, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'feed');

    await TabSwipeSettings.setEnabled(true);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(-280, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'album');

    await tester.drag(
      find.descendant(
        of: find.byKey(const ValueKey('profile-subalbum-menu')),
        matching: find.byType(ListView),
      ),
      const Offset(-220, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'album');

    await tester.dragFrom(const Offset(400, 500), const Offset(-220, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<HomeStyleTabs<String>>(tabs).selected, 'newVideo');
  });

  testWidgets('profile swipe tracks the drag and yields to a nested list',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await TabSwipeSettings.setEnabled(true);
    addTearDown(() => TabSwipeSettings.setEnabled(true));
    await tester.pumpWidget(
      _localized(ProfilePage(uid: '2', getJson: _swipeProfileJson)),
    );
    await tester.pumpAndSettle();

    final tabs = find.byType(HomeStyleTabs<String>);
    final sliding = find.byKey(const ValueKey('profile-active-sliding'));
    final feedTab = find.byKey(const ValueKey('profile-tab-feed'));
    final albumTab = find.byKey(const ValueKey('profile-tab-album'));
    String selectedTab() => tester.widget<HomeStyleTabs<String>>(tabs).selected;

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(CustomScrollView)),
    );
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    expect(selectedTab(), 'feed');
    expect(sliding, findsOneWidget);
    final firstCenter = tester.getCenter(sliding).dx;
    expect(firstCenter, greaterThan(tester.getCenter(feedTab).dx));
    expect(firstCenter, lessThan(tester.getCenter(albumTab).dx));

    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    expect(tester.getCenter(sliding).dx, greaterThan(firstCenter));
    await gesture.moveBy(const Offset(-120, 0));
    await gesture.up();
    await tester.pump();
    expect(selectedTab(), 'album');
    expect(sliding, findsOneWidget);
    await tester.pumpAndSettle();
    expect(sliding, findsNothing);
    expect(find.byKey(const ValueKey('profile-active-album')), findsOneWidget);
    await tester.pumpAndSettle();

    final subalbums = find.descendant(
      of: find.byKey(const ValueKey('profile-subalbum-menu')),
      matching: find.byType(ListView),
    );
    final nestedScrollable = find.descendant(
      of: subalbums,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(nestedScrollable).position;
    await tester.drag(subalbums, const Offset(-220, 0));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    expect(selectedTab(), 'album');
    expect(sliding, findsNothing);
  });

  testWidgets(
      'profile shows followed-by summary row for other users and opens 共同关注 tab',
      (tester) async {
    Future<Map<String, dynamic>> json(Uri uri) async {
      if (uri.path == '/ajax/profile/info') {
        return {
          'ok': 1,
          'data': {
            'user': {'id': 2, 'following': false, 'follow_me': true},
            'tabList': <Object>[],
          },
        };
      }
      if (uri.path == '/ajax/profile/detail') {
        return {
          'ok': 1,
          'data': {
            'followers': {
              'total_number': 6,
              'users': [
                {'idstr': '101', 'screen_name': '张三'},
                {'idstr': '102', 'screen_name': '李四'},
              ],
            },
          },
        };
      }
      if (uri.path == '/api/container/getIndex') {
        final cid = uri.queryParameters['containerid'];
        if (cid == null) {
          return {
            'ok': 1,
            'data': {
              'userInfo': {
                'id': 2,
                'screen_name': '对方账号',
                'follow_count': 8,
                'followers_count': 9,
              },
              'tabsInfo': {
                'tabs': [
                  {'tab_type': 'weibo', 'containerid': 'posts'},
                ],
              },
            },
          };
        }
        if (cid == '231051_-_followers_-_2') {
          return {
            'ok': 1,
            'data': {
              'cards': [
                {
                  'card_type': 11,
                  'title': '共同关注(1)',
                  'card_group': [
                    {
                      'card_type': 10,
                      'user': {'idstr': '201', 'screen_name': '共同关注博主'},
                    },
                  ],
                },
              ],
            },
          };
        }
        if (cid == '231051_-_fans_-_2') {
          return {
            'ok': 1,
            'data': {'cards': <Object>[]}
          };
        }
      }
      return {
        'ok': 1,
        'data': {'cards': <Object>[]}
      };
    }

    await tester.pumpWidget(_localized(ProfilePage(uid: '2', getJson: json)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('profile-follows-you')), findsOneWidget);
    expect(find.text('关注了你'), findsOneWidget);
    final summary = find.byKey(const ValueKey('profile-common-follows'));
    expect(summary, findsOneWidget);
    expect(find.text('我关注的 @张三、@李四 等 6 人也关注了TA'), findsOneWidget);

    await tester.tap(summary);
    await tester.pumpAndSettle();

    expect(find.byType(ProfilePeoplePage), findsOneWidget);
    expect(find.text('共同关注'), findsOneWidget);
    expect(find.text('我和TA共同关注的人 (1)'), findsOneWidget);
    expect(find.text('共同关注博主'), findsOneWidget);
    expect(find.text('我关注的人也关注了TA (6)'), findsOneWidget);
    expect(find.text('张三'), findsOneWidget);
    expect(find.text('李四'), findsOneWidget);
  });

  testWidgets(
      'common follows streams seeded desktop followers without blocking spinner and hides LinearProgressIndicator once profile loads',
      (tester) async {
    ProfileRelationCache.clear();
    addTearDown(ProfileRelationCache.clear);
    final pendingMobileMutual = Completer<Map<String, dynamic>>();
    final pendingDesktopInfo = Completer<Map<String, dynamic>>();

    await tester.pumpWidget(_localized(ProfilePeoplePage(
      uid: '2',
      initialKind: ProfilePeopleKind.common,
      showCommon: true,
      cacheOwner: '7',
      initialRelation: const ProfileDetailRelation(
        followedByFollowing: ProfileRelationGroup(
          users: [ProfileRelationUser(uid: '101', name: '预加载关注者')],
          total: 2,
        ),
      ),
      getJson: (uri) async {
        if (uri.queryParameters['containerid'] == '231051_-_followers_-_2') {
          return pendingMobileMutual.future;
        }
        return {
          'ok': 1,
          'data': {'cards': <Object>[]}
        };
      },
    )));
    await tester.pump();

    // Seeded desktop followers appear immediately without any loading spinner.
    expect(find.text('我关注的人也关注了TA (2)'), findsOneWidget);
    expect(find.text('预加载关注者'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    pendingMobileMutual.complete({
      'ok': 1,
      'data': {
        'cards': [
          {
            'card_type': 11,
            'title': '共同关注(1)',
            'card_group': [
              {
                'card_type': 10,
                'user': {'idstr': '201', 'screen_name': '流式共同关注'},
              },
            ],
          },
        ],
      },
    });
    await tester.pumpAndSettle();

    expect(find.text('我和TA共同关注的人 (1)'), findsOneWidget);
    expect(find.text('流式共同关注'), findsOneWidget);

    // ProfilePage hides LinearProgressIndicator as soon as main profile loads,
    // even while desktop info is still in flight.
    await tester.pumpWidget(_localized(ProfilePage(
      uid: '2',
      getJson: (uri) async {
        if (uri.path == '/ajax/profile/info') {
          return pendingDesktopInfo.future;
        }
        if (uri.path == '/api/container/getIndex' &&
            uri.queryParameters['containerid'] == null) {
          return {
            'ok': 1,
            'data': {
              'userInfo': {'id': 2, 'screen_name': '秒开主页'},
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
          'data': {'cards': <Object>[]}
        };
      },
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('秒开主页'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    pendingDesktopInfo.complete({
      'ok': 1,
      'data': {
        'user': {'id': 2},
        'tabList': <Object>[],
      },
    });
    await tester.pumpAndSettle();
  });

  testWidgets('profile posts prefer desktop mymblog and paginate on desktop',
      (tester) async {
    final paths = <String>[];
    await tester.pumpWidget(_localized(ProfilePage(
      uid: '12',
      getJson: (uri) async {
        paths.add(uri.path);
        if (uri.path == '/ajax/profile/info') {
          return {
            'ok': 1,
            'data': {
              'user': {'id': 12},
              'tabList': [
                {'name': 'feed', 'tabName': '微博'},
              ],
            },
          };
        }
        if (uri.path == '/api/container/getIndex') {
          if (uri.queryParameters['containerid'] == 'posts') {
            throw const FeedException(
              Copy.weiboServerErrorTryAgainLater,
              kind: FeedErrorKind.serverError,
              httpStatus: 500,
              endpoint: '/api/container/getIndex',
              source: 'mobile',
            );
          }
          return {
            'ok': 1,
            'data': {
              'userInfo': {'id': 12, 'screen_name': '测试主页'},
              'tabsInfo': {
                'tabs': [
                  {'tab_type': 'weibo', 'containerid': 'posts'},
                ],
              },
            },
          };
        }
        if (uri.path == '/ajax/statuses/mymblog') {
          final page = uri.queryParameters['page'] ?? '1';
          if (page == '1') {
            return {
              'ok': 1,
              'data': {
                'since_id': 'desk-cursor-2',
                'list': [
                  for (var i = 1; i <= 8; i++)
                    {'idstr': '10$i', 'text': '桌面兜底微博 $i'},
                ],
              },
            };
          }
          return {
            'ok': 1,
            'data': {
              'since_id': '0',
              'list': [
                {'idstr': '201', 'text': '桌面兜底第二页'},
              ],
            },
          };
        }
        return {'ok': 0};
      },
    )));
    await tester.pumpAndSettle();

    expect(find.text('桌面兜底微博 1'), findsOneWidget);
    expect(find.text('加载失败，请检查网络后重试。'), findsNothing);

    await tester.scrollUntilVisible(find.text('桌面兜底第二页'), 200);
    await tester.pumpAndSettle();
    expect(find.text('桌面兜底第二页'), findsOneWidget);
    expect(
      paths.where((p) => p == '/ajax/statuses/mymblog').length,
      greaterThanOrEqualTo(2),
    );
  });

  for (final desktopLimited in [true, false]) {
    testWidgets(
        'profile rate limit retains diagnostic tag on ${desktopLimited ? "desktop" : "mobile fallback"}',
        (tester) async {
      var mobileCalls = 0;
      await tester.pumpWidget(_localized(ProfilePage(
          uid: '12',
          getJson: (uri) async {
            if (uri.path == '/ajax/statuses/mymblog' && !desktopLimited) {
              throw const FeedException(Copy.weiboServerErrorTryAgainLater,
                  kind: FeedErrorKind.serverError,
                  httpStatus: 500,
                  endpoint: '/ajax/statuses/mymblog',
                  source: 'desktop');
            }
            final mobile = uri.queryParameters['containerid'] == 'posts';
            if (mobile) mobileCalls++;
            if (mobile || uri.path == '/ajax/statuses/mymblog') {
              throw FeedException(Copy.weiboRateLimitedTryAgainLater,
                  rateLimited: true,
                  kind: FeedErrorKind.rateLimited,
                  httpStatus: 418,
                  endpoint: uri.path,
                  source: mobile ? 'mobile' : 'desktop');
            }
            return _selfJson(uri);
          })));
      await tester.pumpAndSettle();
      expect(mobileCalls, desktopLimited ? 0 : 1);
      expect(find.text('请求过于频繁或触发微博验证，请稍后再试'), findsOneWidget);
      expect(
          find.text(desktopLimited
              ? '[desktop] HTTP 418 · rateLimited · /ajax/statuses/mymblog'
              : '[mobile] HTTP 418 · rateLimited · /api/container/getIndex'),
          findsOneWidget);
    });
  }

  testWidgets(
      'pin-only desktop rows fall back to mobile and stay there for pagination',
      (tester) async {
    var desktopCalls = 0;
    await tester.pumpWidget(_localized(ProfilePage(
        uid: '12',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/mymblog') {
            desktopCalls++;
            return {
              'ok': 1,
              'data': {
                'bottom_tips_visible': true,
                'list': [
                  {
                    'id': 42,
                    'isTop': 1,
                    'user': {'id': 12}
                  }
                ]
              }
            };
          }
          if (uri.queryParameters['containerid'] == 'posts') {
            if (uri.queryParameters['since_id'] == 'mobile-next')
              return _selfJson(uri);
            return {
              'ok': 1,
              'data': {
                'cardlistInfo': {'since_id': 'mobile-next'},
                'statuses': [
                  {'id': 72, 'text': '移动首屏'}
                ],
              }
            };
          }
          return _selfJson(uri);
        })));
    await tester.pumpAndSettle();
    expect(find.text('移动首屏'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('我的微博'), 200);
    expect(desktopCalls, 1);
    expect(find.text('我的微博'), findsOneWidget);
  });

  testWidgets(
      'private liked posts show the empty state and allow switching back',
      (tester) async {
    await tester.pumpWidget(_localized(ProfilePage(
        uid: '12',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/likelist') {
            throw const FeedException(Copy.noUsableContentReturnedTryAgainLater,
                httpStatus: 403);
          }
          return _selfJson(uri);
        })));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('赞过的微博'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileLikedPostsPage), findsOneWidget);
    expect(find.text('暂无点赞'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('我的微博'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('profile-post-filter')));
    await tester.pumpAndSettle();
    expect(find.text('全部微博'), findsWidgets);
    expect(find.text('原创微博'), findsOneWidget);
    expect(find.text('赞过的微博'), findsNothing);
  });

  test('mobile profile removes likes without losing cursor or ad count', () async {
    final api = ProfileApi(getJson: (_) async => {
      'ok': 1,
      'data': {
        'cardlistInfo': {'since_id': 'next'},
        'cards': [
          {'is_ad': 1},
          {
            'title': {'text': '赞了这条微博'},
            'mblog': {'id': 1, 'text': '点赞动态'}
          },
          {'id': 2, 'text': '正文'}
        ]
      }
    });
    final page = await api.posts('12', 'posts', null);
    expect(page.posts.single.id, '2');
    expect(page.next?.parameters, {'since_id': 'next'});
    expect(page.filteredAds, 1);
  });

  for (final bottom in [true, false]) {
    testWidgets('profile filters liked activity with bottom=$bottom',
        (tester) async {
      final pages = <Map<String, String>>[];
      await tester.pumpWidget(_localized(ProfilePage(
          uid: '12',
          getJson: (uri) async {
            if (uri.path != '/ajax/statuses/mymblog') return _selfJson(uri);
            pages.add(uri.queryParameters);
            final first = pages.length == 1;
            return {
              'ok': 1,
              'data': {
                'bottom_tips_visible': bottom || !first,
                'since_id': '45',
                'list': [
                  {
                    'title': {'text': '她昨天赞过的微博 (19)'},
                    'mblog': {'id': 100, 'text': '包装点赞'}
                  },
                  {'id': 101, 'text': '普通点赞', 'mblogtypename': '赞了这条微博'},
                  if (!first) {'id': 102, 'text': '第二页正文'}
                ]
              }
            };
          })));
      await tester.pumpAndSettle();
      expect(pages.map((p) => p['page']), ['1', if (!bottom) '2']);
      if (!bottom) expect(pages.last['since_id'], '45');
      expect(find.text('包装点赞'), findsNothing);
      expect(find.text('普通点赞'), findsNothing);
      expect(find.text(bottom ? '暂无微博' : '第二页正文'), findsOneWidget);
    });
  }

  testWidgets('profile actions open paginated likes and post details',
      (tester) async {
    final requests = <Uri>[];
    await tester.pumpWidget(_localized(ProfilePage(
        uid: '12',
        getJson: (uri) async {
          if (uri.path == '/ajax/statuses/likelist') {
            requests.add(uri);
            final page = uri.queryParameters['page'];
            return {
              'ok': 1,
              'total_page': 3,
              'data': {
                'list': [
                  {'id': 99, 'text': '已删除内容', 'deleted': 1},
                  if (page == '2')
                    for (var i = 0; i < 8; i++)
                      {'id': 200 + i, 'text': '喜欢的内容 $i'},
                  if (page == '3') {'id': 300, 'text': '最后一条喜欢的内容'}
                ]
              }
            };
          }
          return _selfJson(uri);
        })));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('赞过的微博'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileLikedPostsPage), findsOneWidget);
    expect(find.text('喜欢的内容 1'), findsOneWidget);
    expect(find.text('喜欢的内容 0'), findsOneWidget);
    expect(find.text('已删除内容'), findsNothing);
    await tester.scrollUntilVisible(find.text('最后一条喜欢的内容'), 200);
    await tester.pumpAndSettle();
    expect(requests.map((uri) => uri.queryParameters), [
      for (var page = 1; page <= 3; page++)
        {'uid': '12', 'page': '$page', 'with_total': 'true'}
    ]);
    await tester.ensureVisible(find.text('最后一条喜欢的内容'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('最后一条喜欢的内容'));
    await tester.pumpAndSettle();
    expect(find.byType(PostDetailPage), findsOneWidget);
  });

  testWidgets(
      'embedded self profile skips redundant follow and block state network calls',
      (tester) async {
    final requestedPaths = <String>[];
    Future<Map<String, dynamic>> trackedGet(Uri uri) {
      requestedPaths.add(uri.path);
      return _selfJson(uri);
    }

    final actions = PostActionsApi(
      getJson: trackedGet,
      postForm: (_, __) async => {'ok': 1},
      desktopGetJson: trackedGet,
      desktopPostForm: (_, __) async => {'ok': 1},
    );

    await tester.pumpWidget(PostActions(
      api: actions,
      child: _localized(ProfilePage(
        uid: '12',
        getJson: trackedGet,
        selfTabs: const [
          ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
        ],
      )),
    ));
    await tester.pumpAndSettle();

    expect(requestedPaths, isNot(contains('/api/config')));
    expect(requestedPaths, isNot(contains('/ajax/setting/getFilteredUsers')));
  });

  testWidgets(
      'embedded ProfilePage keeps settings action on invalidation and owner-keyed rebuild recovers',
      (tester) async {
    late Directory dir;
    late ReadingStore store;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('profile-owner-key-');
      store = ReadingStore(directory: () async => dir);
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        store.dispose();
        await dir.delete(recursive: true);
      });
    });

    var settingsTaps = 0;
    await tester.pumpWidget(_localized(ReadingScope(
      store: store,
      child: ProfilePage(
        uid: '12',
        getJson: _selfJson,
        onOpenSettings: () => settingsTaps++,
        selfTabs: const [
          ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
        ],
      ),
    )));
    await tester.pumpAndSettle();

    // Changing ReadingStore.owner invalidates the current ProfilePage, yet the
    // embedded fallback bar preserves the settings action instead of locking up.
    store.owner.value = '12';
    await tester.pump();
    final settingsIcon = find.byIcon(Icons.settings_outlined);
    expect(settingsIcon, findsOneWidget);
    await tester.tap(settingsIcon);
    expect(settingsTaps, 1);

    // Keying the embedded self-profile by `owner` replaces the stale state cleanly
    // when login handoff binds `ReadingStore.owner`.
    store.owner.value = null;
    await tester.pumpWidget(_localized(ReadingScope(
      store: store,
      child: ValueListenableBuilder<String?>(
        valueListenable: store.owner,
        builder: (_, owner, __) => ProfilePage(
          key: ValueKey(('me', '12', 1, 1, owner)),
          uid: '12',
          getJson: _selfJson,
          onOpenSettings: () => settingsTaps++,
          selfTabs: const [
            ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
          ],
        ),
      ),
    )));
    await tester.pumpAndSettle();

    store.owner.value = '12';
    for (var i = 0;
        i < 50 &&
            (find
                    .byKey(const ValueKey('profile-settings'))
                    .evaluate()
                    .isEmpty ||
                find.text('我自己').evaluate().isEmpty);
        i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(find.byKey(const ValueKey('profile-settings')), findsOneWidget);
    expect(find.text('我自己'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'double-tapping a pinned Me tab scrolls content to top while keeping tab bar pinned',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    TopTabDoubleTapSettings.resetForTest(mode: TopTabDoubleTapMode.scrollOnly);
    addTearDown(() => TopTabDoubleTapSettings.resetForTest());

    Future<Map<String, dynamic>> meJson(Uri uri) async {
      if (uri.host == 'weibo.com') return {'ok': 0};
      if (!uri.queryParameters.containsKey('containerid')) {
        return {
          'ok': 1,
          'data': {
            'userInfo': {'id': 12, 'screen_name': '我自己'},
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
            for (var i = 1; i <= 30; i++)
              {'idstr': '$i', 'text': '我的微博 #$i 正文内容'},
          ],
        },
      };
    }

    final outerScroll = ScrollController();
    final commentScroll = ScrollController();
    addTearDown(() {
      outerScroll.dispose();
      commentScroll.dispose();
    });

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(400, 800),
          padding: EdgeInsets.only(top: 44, bottom: 24),
        ),
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS),
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: ProfilePage(
            uid: '12',
            getJson: meJson,
            scrollController: outerScroll,
            onSwitchAccount: () {},
            onOpenSettings: () {},
            onEditProfile: () {},
            onFollowGroups: () {},
            selfTabs: [
              const ProfileSelfTab(id: ProfileSelfTab.posts, label: '微博'),
              ProfileSelfTab(
                id: 'comments',
                label: '评论',
                builder: (_, __) => ListView.builder(
                  controller: commentScroll,
                  itemCount: 40,
                  itemBuilder: (_, i) => ListTile(title: Text('评论 #$i')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tabsFinder = find.byKey(const ValueKey('profile-tabs'));
    final tabsWidgetFinder = find.byType(HomeStyleTabs<String>);

    // 1. Embedded custom tab ('评论'): scroll header past collapse, then scroll inner list.
    await tester
        .tap(find.descendant(of: tabsWidgetFinder, matching: find.text('评论')));
    await tester.pumpAndSettle();
    await tester.drag(find.text('评论 #1'), const Offset(0, -650));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -450));
    await tester.pumpAndSettle();

    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(find.text('评论 #0'), findsNothing);
    expect(outerScroll.offset, greaterThan(100));
    expect(commentScroll.offset, greaterThan(50));

    final commentsTab =
        find.descendant(of: tabsWidgetFinder, matching: find.text('评论'));
    await tester.tap(commentsTab);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(commentsTab);
    await tester.pumpAndSettle();

    // Inner list returned to top, while tab bar stays pinned at y = 44.0.
    expect(commentScroll.offset, closeTo(0.0, 1.0));
    expect(find.text('评论 #0'), findsOneWidget);
    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(outerScroll.offset, greaterThan(100));
    expect(find.text('我自己').hitTestable(), findsNothing);

    // 2. Outer posts tab ('微博'): drag past collapse + further down posts, double-tap keeps tab bar pinned.
    final postsTab =
        find.descendant(of: tabsWidgetFinder, matching: find.text('微博'));
    await tester.tap(postsTab);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(find.textContaining('我的微博 #1 正文内容'), findsNothing);

    await tester.tap(postsTab);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(postsTab);
    await tester.pumpAndSettle();

    expect(tester.getRect(tabsFinder).top, closeTo(44.0, 0.5));
    expect(outerScroll.offset, greaterThan(100));
    expect(find.textContaining('我的微博 #1 正文内容'), findsOneWidget);
  });
}
