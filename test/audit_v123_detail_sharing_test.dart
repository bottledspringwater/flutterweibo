import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/comment_like_menu.dart';
import 'package:flutterweibo/detail/edit_history.dart';
import 'package:flutterweibo/detail/edit_history_page.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/sharing/post_share_poster.dart';
import 'package:flutterweibo/supertopics/supertopic_link.dart';
import 'package:flutterweibo/text/topic_links.dart';
import 'package:material_ui/material_ui.dart';

Future<Map<String, dynamic>> _mobileConfig(Uri _) async => {
      'ok': 1,
      'data': {'login': true, 'st': 'test-token', 'uid': '42'},
    };

PostActionsApi _favoriteApi({
  required List<String> desktopWrites,
  Map<String, dynamic> Function(Uri)? desktopConfig,
  Map<String, dynamic> mobileResult = const {'ok': 0, 'msg': '操作失败'},
}) =>
    PostActionsApi(
      getJson: _mobileConfig,
      postForm: (uri, form) async => mobileResult,
      desktopGetJson: desktopConfig == null
          ? null
          : (uri) async {
              expect(uri.path, '/ajax/statuses/config');
              return desktopConfig(uri);
            },
      desktopPostJson: (uri, json) async {
        desktopWrites.add(uri.path);
        return {'ok': 1};
      },
    );

void main() {
  group('favorite desktop fallback', () {
    test('requires the desktop login to match the mobile account', () async {
      final writes = <String>[];
      final api = _favoriteApi(
        desktopWrites: writes,
        desktopConfig: (_) => {'ok': 1, 'data': '99'},
      );
      await expectLater(
        api.setFavorited('123', true, expectedUid: '42'),
        throwsA(isA<FeedException>()),
      );
      expect(writes, isEmpty);
    });

    test('does not fall back without a desktop identity probe', () async {
      final writes = <String>[];
      final api = _favoriteApi(desktopWrites: writes);
      await expectLater(
        api.setFavorited('123', true, expectedUid: '42'),
        throwsA(isA<FeedException>()),
      );
      expect(writes, isEmpty);
    });

    test('does not fall back when the mobile session is gone', () async {
      final writes = <String>[];
      final api = _favoriteApi(
        desktopWrites: writes,
        desktopConfig: (_) => {'ok': 1, 'data': '42'},
        mobileResult: const {'ok': -100, 'msg': '请先登录'},
      );
      await expectLater(
        api.setFavorited('123', true, expectedUid: '42'),
        throwsA(isA<FeedException>()
            .having((error) => error.needsSession, 'needsSession', isTrue)),
      );
      expect(writes, isEmpty);
    });

    test('writes through desktop once both logins match', () async {
      final writes = <String>[];
      final api = _favoriteApi(
        desktopWrites: writes,
        desktopConfig: (_) => {'ok': 1, 'data': '42'},
      );
      await api.setFavorited('123', true, expectedUid: '42');
      expect(writes, ['/ajax/statuses/createFavorites']);
    });
  });

  group('detail probes', () {
    const fatal = [
      FeedException('slow down', rateLimited: true),
      FeedException('limited', kind: FeedErrorKind.rateLimited),
      FeedException('changed', kind: FeedErrorKind.accountChanged),
      FeedException(Copy.yourAccountHasChanged),
    ];
    const fallback = [
      FeedException('login', needsSession: true),
      FeedException('expired', kind: FeedErrorKind.sessionExpired),
      FeedException('challenge', kind: FeedErrorKind.wafChallenge),
    ];

    final probes = <String, Future<Object?> Function(PostDetailApi)>{
      'hot comments': (api) => api.fetchEntries('123', DetailTab.comments,
          order: DetailOrder.hot, authorUid: '1'),
      'replies': (api) => api.fetchReplies('9', authorUid: '1'),
    };

    for (final probe in probes.entries) {
      test('${probe.key} rethrow rate limits and account changes', () async {
        for (final error in fatal) {
          final api = PostDetailApi(
            canReadDesktopMedia: () => true,
            getJson: (uri) async {
              if (uri.host == 'weibo.com') throw error;
              throw StateError('mobile fallback must not run');
            },
          );
          await expectLater(probe.value(api), throwsA(same(error)));
        }
      });

      test('${probe.key} fall back to mobile on session and WAF errors',
          () async {
        for (final error in fallback) {
          var mobileCalls = 0;
          final api = PostDetailApi(
            canReadDesktopMedia: () => true,
            getJson: (uri) async {
              if (uri.host == 'weibo.com') throw error;
              mobileCalls++;
              throw StateError('mobile reached');
            },
          );
          await expectLater(probe.value(api), throwsStateError);
          expect(mobileCalls, 1, reason: '${probe.key}: ${error.message}');
        }
      });
    }

    test('folded comments abort without fallback on rate-limit, session or WAF',
        () async {
      for (final error in [...fatal, ...fallback]) {
        final api = PostDetailApi(
          canReadDesktopMedia: () => true,
          getJson: (uri) async {
            if (uri.host == 'weibo.com') throw error;
            throw StateError('mobile fallback must not run');
          },
        );
        await expectLater(
          api.fetchFoldedComments('123',
              authorUid: '1',
              order: DetailOrder.hot,
              existingIds: const {},
              desktopTried: false,
              probeSpacing: Duration.zero),
          throwsA(same(error)),
        );
      }
    });
  });

  group('edit history archive', () {
    setUp(() => EditHistoryStore.instance.clearForTest());
    tearDown(() => EditHistoryStore.instance.clearForTest());

    const first = EditHistoryEntry(text: '旧', rawTime: 'a');
    const second = EditHistoryEntry(text: '新', rawTime: 'b');

    test('non-public posts are never fetched or archived', () async {
      final store = EditHistoryStore.instance;
      var fetches = 0;
      store.observePost(
        const WeiboPost(
          id: '8001',
          author: '作者',
          text: '仅自己可见',
          editCount: 1,
          visibilityType: 1,
          visibilityObservedAt: 1,
        ),
        fetcher: (_) async {
          fetches++;
          return const [first, second];
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fetches, 0);
      expect(store.entriesFor('8001'), isEmpty);
    });

    test('switching owners drops the previous account archive', () {
      final store = EditHistoryStore.instance;
      store.recordSnapshots('1', const [first, second],
          verified: true, owner: 'alice');
      expect(store.entriesFor('1'), hasLength(2));
      store.recordSnapshots('2', const [first, second],
          verified: true, owner: 'bob');
      expect(store.entriesFor('1'), isEmpty);
      expect(store.entriesFor('2'), hasLength(2));
    });

    test(
        'stale async fetcher and microtask do not revert owner or write across accounts',
        () async {
      final store = EditHistoryStore.instance;
      store.resetForOwner('alice');

      // Seed an initial snapshot so a subsequent edit triggers contentChanged microtask.
      store.observePost(
        const WeiboPost(id: '9001', author: '作者', text: '初版', editCount: 0),
        fetcher: (_) async => const [],
        owner: 'alice',
      );

      final gate = Completer<List<EditHistoryEntry>>();
      store.observePost(
        const WeiboPost(id: '9001', author: '作者', text: '修改版', editCount: 1),
        fetcher: (_) => gate.future,
        owner: 'alice',
      );

      // Switch account BEFORE either the contentChanged microtask or fetcher finishes.
      store.resetForOwner('bob');
      expect(store.currentOwner, 'bob');

      gate.complete(const [first, second]);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(store.currentOwner, 'bob');
      expect(store.entriesFor('9001'), isEmpty);
    });

    testWidgets(
        'EditHistoryPage keeps non-public revisions ephemeral and aborts persistence on owner change',
        (tester) async {
      final store = EditHistoryStore.instance;
      store.resetForOwner('alice');

      // 1. Restricted post (visibilityType == 1): displayed in page, NEVER archived in store.
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: EditHistoryPage(
          post: const WeiboPost(
            id: '8101',
            author: '作者',
            text: '仅自己可见',
            editCount: 1,
            visibilityType: 1,
          ),
          loadHistory: () async => const [first, second],
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('edit-history-diff-text-0')),
          findsOneWidget);
      expect(find.textContaining('旧'), findsOneWidget);
      expect(find.text('新'), findsOneWidget);
      expect(store.entriesFor('8101'), isEmpty);

      // 2. Public post whose loadHistory completes AFTER owner switches to bob:
      // must NOT persist Alice's revisions under Bob.
      final gate = Completer<List<EditHistoryEntry>>();
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: EditHistoryPage(
          post: const WeiboPost(
            id: '8102',
            author: '作者',
            text: '公开微博',
            editCount: 1,
            visibilityType: 0,
          ),
          loadHistory: () => gate.future,
        ),
      ));
      await tester.pump();
      store.resetForOwner('bob');
      gate.complete(const [first, second]);
      await tester.pumpAndSettle();

      expect(store.currentOwner, 'bob');
      expect(store.entriesFor('8102'), isEmpty);
    });
  });

  group('detail repost expansion and supertopic links', () {
    testWidgets(
        'PostDetailPage._composeForPost expands long-text retweet and enforces canRepost',
        (tester) async {
      final fetchedIds = <String>[];
      var allowTargetRepost = true;
      final actions = PostActionsApi(
        getJson: _mobileConfig,
        postForm: (_, __) async => {'ok': 1},
      );
      const rootPost = WeiboPost(
        id: '100',
        author: '原博作者',
        text: '原博正文',
      );
      final api = PostDetailApi(
        getJson: (uri) async {
          if (uri.path == '/statuses/show') {
            final id = uri.queryParameters['id'];
            if (id != null) fetchedIds.add(id);
            if (id == '200') {
              return {
                'ok': 1,
                'data': {
                  'idstr': '200',
                  'text': '前文完整长文本//@上游:上游评论',
                  'isLongText': false,
                  'can_repost': allowTargetRepost,
                  'user': {'idstr': '22', 'screen_name': '转发者'},
                  'retweeted_status': {
                    'idstr': '100',
                    'text': '原博正文',
                    'user': {'idstr': '11', 'screen_name': '原博作者'},
                  },
                },
              };
            }
            return {
              'ok': 1,
              'data': {
                'idstr': '100',
                'text': '原博正文',
                'user': {'idstr': '11', 'screen_name': '原博作者'},
              },
            };
          }
          if (uri.path == '/api/statuses/repostTimeline') {
            return {
              'ok': 1,
              'data': {
                'max': 1,
                'data': [
                  {
                    'idstr': '200',
                    'text': '前文...全文',
                    'isLongText': true,
                    'can_repost': true,
                    'user': {'idstr': '22', 'screen_name': '转发者'},
                    'retweeted_status': {
                      'idstr': '100',
                      'text': '原博正文',
                      'user': {'idstr': '11', 'screen_name': '原博作者'},
                    },
                  },
                ],
              },
            };
          }
          return {
            'ok': 1,
            'data': {'data': [], 'max': 0}
          };
        },
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: PostActions(
          api: actions,
          child: PostDetailPage(initial: rootPost, api: api),
        ),
      ));
      await tester.pumpAndSettle();

      // Switch to Reposts tab and open the repost row menu.
      await tester.tap(find.textContaining('转发').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('repost-menu-200')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('转发').last);
      await tester.pumpAndSettle();

      expect(fetchedIds, contains('200'));
      final controller =
          tester.widget<TextField>(find.byType(TextField)).controller!;
      expect(controller.text, '//@转发者:前文完整长文本//@上游:上游评论');

      // Close composer and verify canRepost == false blocks composer opening.
      Navigator.of(tester.element(find.byType(TextField))).pop();
      await tester.pumpAndSettle();
      allowTargetRepost = false;
      await tester.tap(find.byKey(const ValueKey('repost-menu-200')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('转发').last);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets(
        'DetailEntry, PostDetailPage, and ThreadCommentRow wire superTopicLinks to SuperTopicLinkScope',
        (tester) async {
      const superTopicId = '1008080123456789abcdef0123456789abcdef';
      final api = PostDetailApi(
        getJson: (uri) async {
          if (uri.path == '/statuses/show') {
            return {
              'ok': 1,
              'data': {
                'idstr': '300',
                'text': '主帖正文',
                'user': {'idstr': '11', 'screen_name': '原博作者'},
              },
            };
          }
          if (uri.path == '/comments/hotflow' ||
              uri.path == '/api/comments/show') {
            return {
              'ok': 1,
              'data': {
                'max_id': 0,
                'data': [
                  {
                    'idstr': '301',
                    'text':
                        '来看 <a href="https://weibo.com/p/$superTopicId">测试超话</a>',
                    'user': {'idstr': '31', 'screen_name': '评论者'},
                  },
                ],
              },
            };
          }
          if (uri.path == '/comments/hotFlowChild') {
            return {
              'ok': 1,
              'max_id': 0,
              'data': [
                {
                  'idstr': '302',
                  'text':
                      '回复 <a href="https://weibo.com/p/$superTopicId">测试超话</a>',
                  'user': {'idstr': '32', 'screen_name': '楼中楼作者'},
                },
              ],
            };
          }
          return {
            'ok': 1,
            'data': {'data': [], 'max': 0}
          };
        },
      );

      final comments = await api.fetchEntries('300', DetailTab.comments);
      final comment = comments.entries.single;
      expect(comment.superTopicLinks, {'测试超话': superTopicId});
      expect(comment.copyWith(liked: true).superTopicLinks,
          {'测试超话': superTopicId});
      expect(comment.withFolded(true).superTopicLinks, {'测试超话': superTopicId});

      final replies = await api.fetchReplies('301');
      final reply = replies.entries.single;
      expect(reply.superTopicLinks, {'测试超话': superTopicId});

      // Verify PostDetailPage comment row opens SuperTopicLinkScope (not TopicLinkScope).
      String? openedSuperTopic;
      String? openedTopic;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: SuperTopicLinkScope(
          onOpen: (id) => openedSuperTopic = id,
          child: TopicLinkScope(
            onOpen: (topic) => openedTopic = topic,
            child: PostDetailPage(
              initial: const WeiboPost(id: '300', author: '原博作者', text: '主帖正文'),
              api: api,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tapOnText(find.textRange.ofSubstring('#测试[超话]#'));
      expect(openedSuperTopic, superTopicId);
      expect(openedTopic, isNull);

      // Verify ThreadCommentRow in SubCommentSheet also opens SuperTopicLinkScope.
      openedSuperTopic = null;
      openedTopic = null;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: SuperTopicLinkScope(
          onOpen: (id) => openedSuperTopic = id,
          child: TopicLinkScope(
            onOpen: (topic) => openedTopic = topic,
            child: Scaffold(
              body: ThreadCommentRow(
                entry: reply,
                menuKey: GlobalKey<CommentLikeMenuState>(),
                getJson: api.getJson,
                enabled: false,
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tapOnText(find.textRange.ofSubstring('#测试[超话]#'));
      expect(openedSuperTopic, superTopicId);
      expect(openedTopic, isNull);
    });
  });

  group('poster limits', () {
    test('decode and preload bounds stay within safe limits', () {
      expect(posterMaxDecodeHeight, lessThanOrEqualTo(8192));
      expect(posterMaxCroppedDecodeHeight,
          lessThanOrEqualTo(posterMaxDecodeHeight));
      expect(posterPreloadConcurrency, inInclusiveRange(1, 4));
    });
  });
}
