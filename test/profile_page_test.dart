import 'dart:async';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';

void main() {
  _selfProfileTests();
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
    await tester.tap(find.byType(ClipOval));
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

Widget _localized(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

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
    expect(avatar.width, 76);
  });
}
