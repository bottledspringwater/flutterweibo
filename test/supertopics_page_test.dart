import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/composer_preferences.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/supertopics/super_topic_preferences.dart';
import 'package:flutterweibo/supertopics/supertopic_actions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/tab_swipe_settings.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/supertopics/supertopic_cache.dart';
import 'package:flutterweibo/supertopics/supertopic_api.dart';
import 'package:flutterweibo/supertopics/super_topics_page.dart';
import 'package:flutterweibo/ui/app_ui.dart';

Map<String, dynamic> topicResponse(String text, {String? next}) => {
      'ok': 1,
      'data': {
        'pageInfo': {
          'page_title': 'Test Topic',
          if (next != null) 'since_id': next,
          'cardlist_head_cards': [
            {
              'channel_list': [
                {'name': 'Posts', 'containerid': '100808topic_posts'},
                {'name': 'Videos', 'containerid': '100808topic_videos'},
              ]
            }
          ],
        },
        'cards': [
          {
            'card_type': 9,
            'mblog': {'idstr': text, 'text': text}
          },
        ]
      }
    };

Widget app(Widget page) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: page,
    );

void main() {
  setUp(() {
    SuperTopicPreferences.resetForTest();
    ComposerPreferences.resetForTest();
  });

  testWidgets(
      'renders native feed and switches only supplied channel containers',
      (tester) async {
    final containers = <String?>[];
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      api: SuperTopicApi(getJson: (uri) async {
        containers.add(uri.queryParameters['containerid']);
        return topicResponse(containers.last == '100808topic_videos'
            ? 'video post'
            : 'first post');
      }),
    )));
    await tester.pumpAndSettle();
    expect(find.text('first post'), findsOneWidget);
    await tester.tap(find.text('Videos'));
    await tester.pumpAndSettle();
    expect(containers, ['100808topic', '100808topic_videos']);
    final videoFilter = find.widgetWithText(AppPillButton, 'Videos');
    expect(tester.widget<AppPillButton>(videoFilter).selected, isTrue);
    expect(find.text('video post'), findsOneWidget);
    expect(find.text('first post'), findsNothing);
  });

  testWidgets('channel swipes load once and keep the topic and pills in sync',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await TabSwipeSettings.load();
    addTearDown(() => TabSwipeSettings.setEnabled(true));
    final requests = <String?>[];
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      api: SuperTopicApi(getJson: (uri) async {
        final id = uri.queryParameters['containerid'];
        requests.add(id);
        final result = topicResponse('Content from $id');
        final info = (result['data'] as Map)['pageInfo'] as Map;
        final header = (info['cardlist_head_cards'] as List).first as Map;
        header['channel_list'] = <Map<String, String>>[
          for (final item in header['channel_list'] as List)
            Map<String, String>.from(item as Map),
          for (var index = 1; index <= 12; index++)
            {
              'name': 'Extra channel $index',
              'containerid': '100808topic_extra$index',
            },
        ];
        return result;
      }),
    )));
    await tester.pumpAndSettle();

    final pills = find.byWidgetPredicate((widget) =>
        widget is SingleChildScrollView &&
        widget.scrollDirection == Axis.horizontal);
    await tester.drag(pills, const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(requests, ['100808topic']);

    final pager = find.byType(PageView);
    final rect = tester.getRect(pager);
    final gesture = await tester
        .startGesture(Offset(rect.left + rect.width * .8, rect.center.dy));
    await gesture.moveBy(const Offset(-24, 0));
    await gesture.moveBy(Offset(-rect.width * .65, 0));
    await tester.pump();
    expect(requests, ['100808topic']);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(requests, ['100808topic', '100808topic_videos']);
    final videos = find.widgetWithText(AppPillButton, 'Videos');
    expect(tester.widget<AppPillButton>(videos).selected, isTrue);
    expect(videos.hitTestable(), findsOneWidget);
    expect(find.text('Test Topic'), findsWidgets);
    expect(find.text('Content from 100808topic_videos'), findsOneWidget);

    await TabSwipeSettings.setEnabled(false);
    await tester.pump();
    await tester.drag(pager, Offset(rect.width * .65, 0));
    await tester.pumpAndSettle();
    expect(requests, ['100808topic', '100808topic_videos']);
    expect(tester.widget<AppPillButton>(videos).selected, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'channel filters belong to the selected channel and survive filtering',
      (tester) async {
    final requests = <String>[];
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      api: SuperTopicApi(getJson: (uri) async {
        final id = uri.queryParameters['containerid']!;
        requests.add(id);
        final result = topicResponse(id);
        if (!id.endsWith('_latest')) {
          final video = id.endsWith('_videos');
          ((result['data'] as Map)['cards'] as List).add({
            'filter_group': [
              {
                'name': video ? 'Video latest' : 'Post latest',
                'containerid': video
                    ? '100808topic_videos_latest'
                    : '100808topic_posts_latest'
              }
            ]
          });
        }
        return result;
      }),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Post latest'), findsOneWidget);
    await tester.tap(find.text('Videos'));
    await tester.pumpAndSettle();
    expect(find.text('Video latest'), findsOneWidget);
    expect(find.text('Post latest'), findsNothing);
    await tester.tap(find.text('Video latest'));
    await tester.pumpAndSettle();
    expect(requests.last, '100808topic_videos_latest');
    expect(find.text('Video latest'), findsOneWidget);
    expect(find.text('Posts'), findsOneWidget);
  });

  testWidgets('pagination finishing during follow cannot leave actions busy',
      (tester) async {
    final harness = _ActionHarness();
    final write = Completer<void>();
    harness.beforeWrite = () => write.future;
    final page = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: _actionTopic,
      uid: '7',
      actions: harness.api,
      api: SuperTopicApi(getJson: (uri) async {
        if (uri.queryParameters['since_id'] != null) return page.future;
        return topicResponse('first post', next: 'page2');
      }),
    )));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.widgetWithText(AppPillButton, 'Follow'));
    await tester.pump();
    page.complete(topicResponse('second post'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    write.complete();
    await tester.pumpAndSettle();
    final following = find.widgetWithText(AppPillButton, 'Following');
    expect(following, findsOneWidget);
    expect(tester.widget<AppPillButton>(following).onPressed, isNotNull);
  });

  testWidgets('continuation without metadata preserves header and filters',
      (tester) async {
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      api: SuperTopicApi(getJson: (uri) async {
        if (uri.queryParameters['since_id'] != null)
          return {
            'ok': 1,
            'data': {
              'cards': [
                {
                  'mblog': {'idstr': 'second', 'text': 'second page'}
                }
              ]
            }
          };
        final response = topicResponse('first page', next: 'page2');
        ((response['data'] as Map)['cards'] as List).add({
          'filter_group': [
            {'name': 'Latest posts', 'containerid': '100808topic_latest'}
          ]
        });
        return response;
      }),
    )));
    await tester.pumpAndSettle();
    expect(find.text('second page'), findsOneWidget);
    expect(find.text('Test Topic'), findsNWidgets(2));
    expect(find.text('Latest posts'), findsOneWidget);
    expect(find.text('Videos'), findsOneWidget);
  });

  testWidgets('a filter can replace its own nested filter group',
      (tester) async {
    await tester.pumpWidget(app(SuperTopicDetailPage(
        containerId: '100808topic',
        api: SuperTopicApi(getJson: (uri) async {
          final id = uri.queryParameters['containerid'];
          final result = topicResponse('$id');
          ((result['data'] as Map)['cards'] as List).add({
            'filter_group': [
              id == '100808topic_latest'
                  ? {
                      'name': 'Featured filter',
                      'containerid': '100808topic_featured'
                    }
                  : {
                      'name': 'Latest filter',
                      'containerid': '100808topic_latest'
                    }
            ]
          });
          return result;
        }))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latest filter'));
    await tester.pumpAndSettle();
    expect(find.text('Featured filter'), findsOneWidget);
    expect(find.text('Latest filter'), findsNothing);
  });

  testWidgets('refresh removes community notices that are no longer returned',
      (tester) async {
    var first = true;
    await tester.pumpWidget(app(SuperTopicDetailPage(
        containerId: '100808topic',
        api: SuperTopicApi(getJson: (uri) async {
          final result = topicResponse('post');
          if (first)
            (result['data'] as Map)['cards'] = <Object?>[
              ...((result['data'] as Map)['cards'] as List),
              {
                'card_type': 41,
                'item_name': '公告',
                'item_content': 'Old notice'
              },
              {'card_type': 41, 'item_name': '规则', 'item_content': 'Old rules'}
            ];
          first = false;
          return result;
        }))));
    await tester.pumpAndSettle();
    expect(find.text('Notice'), findsOneWidget);
    expect(find.text('Rules'), findsOneWidget);
    unawaited(tester
        .state<RefreshIndicatorState>(find.bySubtype<RefreshIndicator>())
        .show());
    await tester.pumpAndSettle();
    expect(find.text('Notice'), findsNothing);
    expect(find.text('Rules'), findsNothing);
  });

  testWidgets('account generation change rejects a late feed response',
      (tester) async {
    final response = Completer<Map<String, dynamic>>();
    var generation = 1;
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      uid: '12',
      generation: () => generation,
      api: SuperTopicApi(getJson: (_) => response.future),
    )));
    await tester.pump();
    generation++;
    response.complete(topicResponse('old account post'));
    await tester.pumpAndSettle();
    expect(find.text('old account post'), findsNothing);
  });

  testWidgets('new channel selection ignores prior pending response',
      (tester) async {
    final response = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      api: SuperTopicApi(getJson: (uri) async {
        if (uri.queryParameters['containerid'] == '100808topic_posts') {
          return response.future;
        }
        return topicResponse(
            uri.queryParameters['containerid'] == '100808topic_videos'
                ? 'video result'
                : 'initial result');
      }),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Posts'));
    await tester.pump();
    await tester.tap(find.text('Videos'));
    await tester.pumpAndSettle();
    response.complete(topicResponse('stale post result'));
    await tester.pumpAndSettle();
    expect(find.text('video result'), findsOneWidget);
    expect(find.text('stale post result'), findsNothing);
  });
  testWidgets('discovery search rejects earlier results after a new query',
      (tester) async {
    final earlier = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(app(SuperTopicsPage(
      api: SuperTopicApi(getJson: (uri) async {
        if (uri.path.endsWith('/cates'))
          return {
            'data': [
              {'id': 1, 'name': 'Popular'}
            ]
          };
        final query = uri.queryParameters['keyword'];
        if (query == 'earlier') return earlier.future;
        return topicListResponse(
            query == 'current' ? 'Current topic' : 'Discover topic');
      }),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Discover topic'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'earlier');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'current');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    earlier.complete(topicListResponse('Stale topic'));
    await tester.pumpAndSettle();
    expect(find.text('Current topic'), findsOneWidget);
    expect(find.text('Stale topic'), findsNothing);
  });

  testWidgets('overlapping feed pages continue with a new cursor',
      (tester) async {
    final cursors = <String?>[];
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      api: SuperTopicApi(getJson: (uri) async {
        final cursor = uri.queryParameters['since_id'];
        cursors.add(cursor);
        return switch (cursor) {
          null => topicResponse('overlap', next: 'page2'),
          'page2' => topicResponse('overlap', next: 'page3'),
          _ => topicResponse('later post'),
        };
      }),
    )));
    await tester.pumpAndSettle();
    expect(cursors, [null, 'page2', 'page3']);
    expect(find.text('overlap'), findsOneWidget);
    expect(find.text('later post'), findsOneWidget);
  });

  testWidgets('overlapping topic lists continue to the next server page',
      (tester) async {
    final pages = <String?>[];
    await tester.pumpWidget(app(SuperTopicsPage(
      initialQuery: 'topic',
      api: SuperTopicApi(getJson: (uri) async {
        final page = uri.queryParameters['page'];
        pages.add(page);
        final result =
            topicListResponse(page == '3' ? 'Later topic' : 'Overlap');
        result['count'] = 3;
        if (page == '3') {
          ((result['data'] as List).first as Map)['scheme'] =
              'https://weibo.com/p/100808later';
        }
        return result;
      }),
    )));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2', '3']);
    expect(find.text('Overlap'), findsOneWidget);
    expect(find.text('Later topic'), findsOneWidget);
  });

  testWidgets('repeated feed cursor ends automatic pagination', (tester) async {
    var calls = 0;
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      api: SuperTopicApi(getJson: (_) async {
        calls++;
        return topicResponse('post $calls', next: 'same-cursor');
      }),
    )));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('post 1'), findsOneWidget);
    expect(find.text('post 2'), findsOneWidget);
  });

  testWidgets(
      'saved offline feed renders immediately without action privileges',
      (tester) async {
    final response = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      uid: '12',
      cache: _SavedCache(const SuperTopicPage(
        topic: SuperTopicSummary(id: '100808topic', name: 'Saved topic'),
        feed: FeedPage(posts: [
          WeiboPost(id: '1', author: 'Author', text: 'Offline post')
        ]),
      )),
      api: SuperTopicApi(getJson: (_) => response.future),
    )));
    await tester.pump();
    await tester.pump();
    expect(find.text('Offline post'), findsOneWidget);
    expect(find.text('Saved copy - refresh to update'), findsOneWidget);
    expect(
        tester
            .widget<AppPillButton>(find.widgetWithText(AppPillButton, 'Follow'))
            .onPressed,
        isNull);
    expect(
        tester
            .widget<AppPillButton>(
                find.widgetWithText(AppPillButton, 'Post to Super Topic'))
            .onPressed,
        isNull);
    response.completeError(const FeedException('Offline'));
    await tester.pumpAndSettle();
    expect(find.text('Offline post'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
  });

  testWidgets('album images open the shared full screen image viewer',
      (tester) async {
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: '100808topic',
      api: SuperTopicApi(
          getJson: (_) async => {
                'ok': 1,
                'data': {
                  'pageInfo': {'page_title': 'Album topic'},
                  'cards': [
                    {
                      'card_type': 47,
                      'pics': [
                        {
                          'pic_middle': 'https://images.example.test/thumb.jpg',
                          'pic_big': 'https://images.example.test/full.jpg'
                        },
                      ]
                    },
                  ],
                },
              }),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(
        'supertopic-image-https://images.example.test/full.jpg')));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
  });
  testWidgets('follow and check in submit only after explicit manual taps',
      (tester) async {
    final harness = _ActionHarness();
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: _actionTopic,
      uid: '7',
      api: SuperTopicApi(getJson: (_) async => topicResponse('topic post')),
      actions: harness.api,
    )));
    await tester.pumpAndSettle();
    expect(harness.writes, isEmpty);
    await tester.tap(find.widgetWithText(AppPillButton, 'Follow'));
    await tester.pumpAndSettle();
    expect(harness.writes.map((w) => w.$1.path),
        ['/ajax_proxy/chaohua/page/follow']);
    expect(find.widgetWithText(AppPillButton, 'Following'), findsOneWidget);
    await tester.tap(find.widgetWithText(AppPillButton, 'Check in'));
    await tester.pumpAndSettle();
    expect(harness.writes.last.$1.path, '/ajax_proxy/chaohua/page/checkin');
    expect(find.text('Checked in today'), findsOneWidget);
    expect(harness.writes.length, 2);
  });

  testWidgets('denied topic publish keeps its draft and explicit target',
      (tester) async {
    final harness = _ActionHarness()..following = true;
    final draftStore = _MemoryDraftStore();
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: _actionTopic,
      uid: '7',
      api: SuperTopicApi(getJson: (_) async => topicResponse('topic post')),
      actions: harness.api,
      draftStoreForTopic: (_) => draftStore,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppPillButton, 'Post to Super Topic'));
    await tester.pumpAndSettle();
    expect(find.byType(ActionComposer), findsOneWidget);
    expect(find.byTooltip('Audience'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Keep my topic draft');
    await tester.tap(find.text('Also post to my profile'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('composer-send')));
    await tester.pumpAndSettle();
    expect(find.text('Publish denied'), findsOneWidget);
    expect(find.text('Keep my topic draft'), findsOneWidget);
    expect(draftStore.draft.text, 'Keep my topic draft');
    expect(harness.writes.length, 1);
    expect(harness.writes.single.$2['topic_id'], '1022:$_actionTopic');
    expect(harness.writes.single.$2['sync_mblog'], '0');
    expect(find.byType(ActionComposer), findsOneWidget);
  });

  testWidgets('unfollowing a supertopic asks for confirmation before write',
      (tester) async {
    final harness = _ActionHarness()..following = true;
    await tester.pumpWidget(app(SuperTopicDetailPage(
      containerId: _actionTopic,
      uid: '7',
      api: SuperTopicApi(getJson: (_) async => topicResponse('topic post')),
      actions: harness.api,
    )));
    await tester.pumpAndSettle();

    // Tapping Following opens confirmation dialog; Cancel does nothing.
    await tester.tap(find.widgetWithText(AppPillButton, 'Following'));
    await tester.pumpAndSettle();
    expect(find.text('Unfollow this supertopic?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(harness.writes, isEmpty);
    expect(find.widgetWithText(AppPillButton, 'Following'), findsOneWidget);

    // Confirming calls unfollow and updates button + toast.
    await tester.tap(find.widgetWithText(AppPillButton, 'Following'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unfollow'));
    await tester.pumpAndSettle();
    expect(harness.writes.map((w) => w.$1.path),
        ['/ajax_proxy/chaohua/page/unfollow']);
    expect(find.widgetWithText(AppPillButton, 'Follow'), findsOneWidget);
    expect(find.text('Unfollowed'), findsOneWidget);
  });
}

Map<String, dynamic> topicListResponse(String title) => {
      'data': [
        {
          'title': title,
          'scheme': 'sinaweibo://pageinfo?containerid=100808topic',
          'description': 'Topic summary',
        }
      ],
      'count': 1,
    };

class _SavedCache extends SuperTopicCache {
  _SavedCache(this.page) : super(ReadingStore());
  final SuperTopicPage page;
  @override
  Future<SuperTopicPage?> load(String uid, String containerId) async => page;
  @override
  Future<void> save(
      String uid, String containerId, SuperTopicPage page) async {}
}

const _actionTopic = '1008080123456789abcdef0123456789abcdef';

class _ActionHarness {
  bool following = false, checkedIn = false;
  Future<void> Function()? beforeWrite;
  final writes = <(Uri, Map<String, String>)>[];
  late final api = SuperTopicActionsApi(
    timezone: 'Asia/Shanghai',
    platform: 'Android',
    userAgent: 'test',
    postActions: PostActionsApi(
      generation: () => 0,
      desktopGeneration: () => 0,
      getJson: (uri) async => {
        'ok': 1,
        'data': {'uid': '7', 'login': true, 'st': 'token'}
      },
      postForm: (_, fields) async =>
          throw StateError('Unexpected mobile write'),
      desktopGetJson: (uri) async {
        if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '7'};
        if (uri.path == '/ajax_proxy/chaohua/page')
          return {
            'header': {
              'data': {'oid': '1022:$_actionTopic', 'nick': 'Target topic'}
            },
            'items': <dynamic>[],
          };
        if (uri.path == '/ajax_proxy/chaohua/page/extend')
          return {
            'is_followed': following,
            'is_checked': checkedIn,
            'follow_btn_text': following ? '已关注' : '关注',
          };
        throw StateError('Unexpected desktop read');
      },
      desktopPostForm: (uri, fields) async {
        await beforeWrite?.call();
        writes.add((uri, Map.of(fields)));
        if (uri.path.endsWith('/follow')) {
          following = true;
          return {'code': 100000, 'follow_btn_text': '已关注'};
        }
        if (uri.path.endsWith('/unfollow')) {
          following = false;
          return {'code': 10000};
        }
        if (uri.path.endsWith('/checkin')) {
          checkedIn = true;
          return {'code': 100000};
        }
        return {'code': 200001, 'msg': 'Publish denied'};
      },
    ),
  );
}

class _MemoryDraftStore extends OriginalPostDraftStore {
  _MemoryDraftStore()
      : super(const FlutterSecureStorage(), '7', scope: 'topic-test');
  OriginalPostDraft draft = const OriginalPostDraft();
  @override
  Future<OriginalPostDraft> load() async => draft;
  @override
  Future<void> save(OriginalPostDraft value) async {
    draft = value;
  }

  @override
  Future<void> prune(OriginalPostDraft value) async {}
}
