import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/search/hot_search_preferences.dart';
import 'package:flutterweibo/search/search_api.dart';
import 'package:flutterweibo/search/search_page.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';

void main() {
  setUp(() => HotSearchPreferences.resetForTest());

  testWidgets(
      'hot search dropdown selects independent boards and starts a post search',
      (tester) async {
    final requests = <Uri>[];
    final api = SearchApi(getJson: (uri) async {
      requests.add(uri);
      if (uri.path == '/ajax/side/hotSearch') {
        return {
          'ok': 1,
          'data': {
            'realtime': [
              {'word': '示例热词', 'rank': 0, 'topic_flag': 1},
            ],
          },
        };
      }
      if (uri.path == '/ajax/statuses/entertainment') {
        return {
          'ok': 1,
          'data': {
            'band_list': [
              for (var index = 0; index < 25; index++) {'word': '文娱词条$index'},
            ],
          },
        };
      }
      return {
        'ok': 1,
        'data': {'cards': []}
      };
    });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: SearchPage(
          api: api,
          detailApi: PostDetailApi(getJson: (_) async => {}),
          showHotSearch: true,
        )));
    await tester.pumpAndSettle();
    expect(requests.map((uri) => uri.path), ['/ajax/side/hotSearch']);
    expect(find.text('微博热搜'), findsOneWidget);
    expect(find.text('文娱榜'), findsNothing);
    expect(tester.getTopLeft(find.byType(HomeStyleTabs<SearchKind>)).dy,
        greaterThan(tester.getBottomLeft(find.byType(TextField)).dy));
    await tester.tap(find.byTooltip('切换热搜榜'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文娱榜'));
    await tester.pumpAndSettle();
    expect(requests.map((uri) => uri.path),
        ['/ajax/side/hotSearch', '/ajax/statuses/entertainment']);
    expect(find.text('文娱词条0'), findsOneWidget);
    expect(find.text('微博热搜'), findsNothing);
    expect(find.text('示例热词'), findsNothing);
    await tester.tap(find.byTooltip('切换热搜榜'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('微博热搜').last);
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    await tester.tap(find.text('示例热词'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '#示例热词#');
    expect(requests.last.queryParameters['containerid'], contains('q=#示例热词#'));
    expect(find.text('微博热搜'), findsNothing);
  });

  testWidgets('supertopic tab displays native rows and opens exact container',
      (tester) async {
    final requests = <Uri>[];
    String? opened;
    final api = SearchApi(getJson: (uri) async {
      requests.add(uri);
      if (uri.queryParameters['containerid']?.startsWith('100103type=98') ==
              true &&
          uri.queryParameters['page'] == '1') {
        return {
          'ok': 1,
          'data': {
            'cards': [
              {
                'card_type': 8,
                'title_sub': '猫超话',
                'desc1': '社区简介',
                'scheme': 'https://weibo.com/p/100808test'
              },
            ],
          },
        };
      }
      return {
        'ok': 1,
        'data': {'cards': []}
      };
    });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: SearchPage(
            api: api,
            detailApi: PostDetailApi(getJson: (_) async => {}),
            onOpenSession: () async {},
            onOpenUser: (_) async {},
            onOpenSuperTopic: (id) async {
              opened = id;
            })));
    await tester.enterText(find.byType(TextField), '猫');
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    final tabs = find.byType(HomeStyleTabs<SearchKind>);
    final superTopics = find.descendant(of: tabs, matching: find.text('超话'));
    await tester.ensureVisible(superTopics);
    await tester.tap(superTopics);
    await tester.pumpAndSettle();
    expect(find.text('猫超话'), findsOneWidget);
    expect(find.text('社区简介'), findsOneWidget);
    await tester.tap(find.text('猫超话'));
    expect(opened, '100808test');
    expect(requests.where((uri) => uri.path == '/ajax/stopic/list'), isEmpty);
    expect(
        requests.any(
            (uri) => uri.queryParameters['containerid'] == '100103type=98&q=猫'),
        isTrue);
  });

  testWidgets('explicit submit, lazy tab and user profile opening',
      (tester) async {
    final requests = <Uri>[];
    String? opened;
    final api = SearchApi(getJson: (uri) async {
      requests.add(uri);
      final user =
          uri.queryParameters['containerid']!.startsWith('100103type=3');
      return {
        'ok': 1,
        'data': {
          'cards': [
            user
                ? {
                    'user': {
                      'id': '12',
                      'screen_name': '猫用户',
                      'mbtype': 12,
                      'mbrank': 4,
                      'svip': 1,
                      'verified': true,
                      'verified_type': 0,
                    }
                  }
                : {
                    'mblog': {'id': '1', 'text': '猫微博'}
                  }
          ]
        }
      };
    });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: SearchPage(
            api: api,
            detailApi: PostDetailApi(getJson: (_) async => {}),
            onOpenSession: () async {},
            onOpenUser: (uid) async {
              opened = uid;
            })));
    await tester.enterText(find.byType(TextField), '猫');
    await tester.pump();
    expect(requests, isEmpty);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('猫微博'), findsOneWidget);
    await tester.tap(find.descendant(
      of: find.byType(HomeStyleTabs<SearchKind>),
      matching: find.text('用户'),
    ));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(UserName, '猫用户'), findsOneWidget);
    expect(find.byTooltip('SVIP 4'), findsOneWidget);
    expect(find.text('V'), findsOneWidget);
    await tester.tap(find.text('猫用户'));
    expect(opened, '12');
    await tester.tap(find.descendant(
      of: find.byType(HomeStyleTabs<SearchKind>),
      matching: find.text('综合'),
    ));
    await tester.pumpAndSettle();
    expect(requests, hasLength(4));
    expect(requests.map((uri) => uri.queryParameters['page']),
        ['1', '2', '1', '2']);
    expect(find.byTooltip('UID 直达'), findsNothing);
  });

  testWidgets('applying filters on people opens posts and chips rerun search',
      (tester) async {
    final requests = <Uri>[];
    Future<Map<String, dynamic>> get(Uri uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {'cards': []}
      };
    }

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: SearchPage(
        api: SearchApi(
            getJson: get,
            getSearchHtml: (uri) async {
              requests.add(uri);
              return '<div mid="1" action-type="feed_list_item">'
                  '<p node-type="feed_list_content">筛选得到的微博</p></div>';
            }),
        detailApi: PostDetailApi(getJson: get),
        initialKind: SearchKind.users,
        initialQuery: '猫',
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('原创'));
    await tester.tap(find.text('含图片'));
    await tester.tap(find.text('应用筛选'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-active-SearchKind.posts')),
        findsOneWidget);
    expect(find.text('筛选·2'), findsOneWidget);
    expect(find.text('筛选得到的微博'), findsOneWidget);
    expect(requests.last.queryParameters, {
      'q': '猫',
      'Refer': 'g',
      'scope': 'ori',
      'haspic': '1',
    });
    await tester.tap(find.text('原创 ×'));
    await tester.pumpAndSettle();
    expect(find.text('筛选·1'), findsOneWidget);
    expect(requests.last.queryParameters['typeall'], '1');
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.text('含图片 ×'), findsNothing);
    expect(requests.last.queryParameters['containerid'], '100103type=1&q=猫');
  });

  testWidgets('local tab opens unfiltered and updates inline while typing',
      (tester) async {
    final requests = <Uri>[];
    Future<Map<String, dynamic>> get(Uri uri) async {
      requests.add(uri);
      return {
        'ok': 1,
        'data': {'cards': []}
      };
    }

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: SearchPage(
        api: SearchApi(
            getJson: get,
            readHistory: () async => const [
                  WeiboPost(id: '1', author: '甲', text: '历史里的猫'),
                  WeiboPost(id: '2', author: '乙', text: '离线保存的狗'),
                ]),
        detailApi: PostDetailApi(getJson: get),
      ),
    ));
    final tabs = find.byType(HomeStyleTabs<SearchKind>);
    final local = find.descendant(of: tabs, matching: find.text('本地'));
    await tester.ensureVisible(local);
    await tester.tap(local);
    await tester.pumpAndSettle();
    expect(find.text('历史里的猫'), findsOneWidget);
    expect(find.text('离线保存的狗'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '保存');
    await tester.pumpAndSettle();
    expect(find.text('历史里的猫'), findsNothing);
    expect(find.text('离线保存的狗'), findsOneWidget);
    await tester.tap(find.byTooltip('清除'));
    await tester.pumpAndSettle();
    expect(find.text('历史里的猫'), findsOneWidget);
    expect(find.text('离线保存的狗'), findsOneWidget);
    expect(requests, isEmpty);
  });

  testWidgets('custom filters offer dates and all 24 hours with fixed actions',
      (tester) async {
    final requests = <Uri>[];
    Future<Map<String, dynamic>> get(Uri _) async => {
          'ok': 1,
          'data': {'cards': []},
        };
    await tester.pumpWidget(MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: SearchPage(
        api: SearchApi(
            getJson: get,
            getSearchHtml: (uri) async {
              requests.add(uri);
              return '<html></html>';
            }),
        detailApi: PostDetailApi(getJson: get),
        initialQuery: 'cats',
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Custom'));
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    final date = find.textContaining('Start date ·');
    await tester.ensureVisible(date);
    await tester.tap(date);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    final endHour = find.textContaining('End hour ·');
    await tester.ensureVisible(endHour);
    await tester.tap(endHour);
    await tester.pumpAndSettle();
    final lastHour = find.text('23:00');
    await tester.scrollUntilVisible(lastHour, 300,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(lastHour);
    await tester.pumpAndSettle();
    expect(find.text('End hour · 23:00'), findsOneWidget);
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(requests.single.queryParameters['timescope'], endsWith('-23'));
  });

  testWidgets('related users appear above posts and open the selected user',
      (tester) async {
    String? opened;
    Future<Map<String, dynamic>> get(Uri uri) async => {
          'ok': 1,
          'data': {
            'cards': [
              if (uri.queryParameters['page'] == '1') ...[
                {
                  'card_type': 11,
                  'card_group': [
                    {
                      'user': {'idstr': '7', 'screen_name': '相关用户'}
                    },
                  ]
                },
                {
                  'mblog': {'idstr': '1', 'text': '猫的搜索结果'}
                },
              ],
            ],
          },
        };
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: SearchPage(
        api: SearchApi(getJson: get),
        detailApi: PostDetailApi(getJson: get),
        initialQuery: '猫',
        onOpenUser: (uid) async => opened = uid,
      ),
    ));
    await tester.pumpAndSettle();
    final user = find.text('相关用户');
    expect(tester.getBottomLeft(user).dy,
        lessThan(tester.getTopLeft(find.text('猫的搜索结果')).dy));
    await tester.tap(user);
    expect(opened, '7');
  });
}
