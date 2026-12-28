import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  group('PostDetailApi folded comments', () {
    test('tolerates folded divider notice rows and marks following entries folded',
        () async {
      final api = PostDetailApi(getJson: (uri) async {
        expect(uri.path, '/ajax/statuses/buildComments');
        return {
          'ok': 1,
          'total_number': 2,
          'trendsText': '已加载全部评论',
          'data': [
            {
              'idstr': '101',
              'text': '正常评论',
              'user': {'idstr': '1', 'screen_name': '路人甲'},
            },
            {'text': '以下为折叠评论'},
            {
              'idstr': '102',
              'text': '被折叠的评论',
              'reply_count': 1,
              'user': {'idstr': '2', 'screen_name': '水獭纱手'},
            },
          ],
          'max_id': 0,
        };
      });

      final result = await api.fetchEntries(
        '500',
        DetailTab.comments,
        authorUid: '42',
        order: DetailOrder.hot,
      );

      expect(result.entries, hasLength(2));
      expect(result.entries[0].id, '101');
      expect(result.entries[0].folded, isFalse);
      expect(result.entries[1].id, '102');
      expect(result.entries[1].folded, isTrue);
      expect(result.totalNumber, 2);
      expect(result.trendsText, '已加载全部评论');
    });

    test('fetchFoldedComments tries desktop first when desktopTried is false and stops on hit',
        () async {
      final requests = <Uri>[];
      final api = PostDetailApi(getJson: (uri) async {
        requests.add(uri);
        return {
          'ok': 1,
          'data': [
            {
              'idstr': '201',
              'text': '😭',
              'reply_count': 1,
              'user': {'idstr': '9', 'screen_name': '水獭纱手'},
            },
          ],
          'max_id': 0,
        };
      });

      final result = await api.fetchFoldedComments(
        '500',
        authorUid: '42',
        order: DetailOrder.hot,
        existingIds: const {},
        desktopTried: false,
        probeSpacing: Duration.zero,
      );

      expect(requests, hasLength(1));
      expect(requests.single.host, 'weibo.com');
      expect(requests.single.path, '/ajax/statuses/buildComments');
      expect(result.entries.single.id, '201');
      expect(result.entries.single.folded, isTrue);
    });

    test('fetchFoldedComments falls back to 1 mobile probe after empty desktop probe and deduplicates',
        () async {
      final requests = <Uri>[];
      final api = PostDetailApi(getJson: (uri) async {
        requests.add(uri);
        if (uri.host == 'weibo.com') {
          return {
            'ok': 1,
            'trendsText': '已加载全部评论',
            'data': [
              {
                'idstr': 'already',
                'text': '已展示',
                'user': {'idstr': '1', 'screen_name': '甲'},
              },
            ],
            'max_id': 0,
          };
        }
        expect(uri.path, '/api/comments/show');
        return {
          'ok': 1,
          'data': {
            'total_number': 2,
            'data': [
              {
                'idstr': 'already',
                'text': '已展示',
                'user': {'idstr': '1', 'screen_name': '甲'},
              },
              {
                'idstr': 'folded-1',
                'text': '折叠恢复评论',
                'user': {'idstr': '2', 'screen_name': '乙'},
              },
            ],
          },
        };
      });

      final result = await api.fetchFoldedComments(
        '500',
        authorUid: '42',
        order: DetailOrder.hot,
        existingIds: const {'already'},
        desktopTried: true,
        lastDesktopMaxIdType: '0',
        lastMobileMaxIdType: '0',
        probeSpacing: Duration.zero,
      );

      expect(requests.map((u) => '${u.host}${u.path}'), [
        'weibo.com/ajax/statuses/buildComments',
        'm.weibo.cn/api/comments/show',
      ]);
      expect(requests.first.queryParameters['flow'], '1');
      expect(result.entries.map((e) => e.id), ['folded-1']);
      expect(result.entries.single.folded, isTrue);
    });

    test('fetchFoldedComments aborts immediately without second probe on rate limit or session error',
        () async {
      for (final code in [418, -100]) {
        final requests = <Uri>[];
        final api = PostDetailApi(getJson: (uri) async {
          requests.add(uri);
          if (code == -100) {
            return {'ok': -100, 'msg': '请先登录'};
          }
          return {'ok': 0, 'errno': 418, 'msg': '访问频次过高'};
        });

        await expectLater(
          api.fetchFoldedComments(
            '500',
            authorUid: '42',
            order: DetailOrder.hot,
            existingIds: const {},
            desktopTried: true,
            probeSpacing: Duration.zero,
          ),
          throwsA(isA<FeedException>()),
        );
        expect(requests, hasLength(1));
      }
    });
  });

  group('PostDetailPage folded comments UI', () {
    Future<void> pumpDetail(
      WidgetTester tester, {
      required PostDetailApi api,
      required WeiboPost post,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: PostDetailPage(
              key: ValueKey(post.id), initial: post, api: api),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
        'makes zero extra requests initially when comments appear folded, and loads folded comments on user tap',
        (tester) async {
      final calls = <String>[];
      final api = PostDetailApi(getJson: (uri) async {
        calls.add('${uri.host}${uri.path}?${uri.query}');
        switch (uri.path) {
          case '/statuses/show':
            return {
              'ok': 1,
              'data': {
                'idstr': '500',
                'text': '微店那个提示的铃声太响了我PTSD了',
                'comments_count': 2,
                'user': {'idstr': '42', 'screen_name': '测试用户'},
              },
            };
          case '/ajax/statuses/buildComments':
            if (uri.queryParameters['flow'] == '0') {
              return {'ok': 1, 'data': [], 'max_id': 0, 'total_number': 2};
            }
            return {
              'ok': 1,
              'data': [
                {
                  'idstr': '700',
                  'text': '😭',
                  'reply_count': 1,
                  'user': {'idstr': '99', 'screen_name': '水獭纱手'},
                },
              ],
              'max_id': 0,
              'total_number': 2,
            };
          default:
            return {'ok': 1, 'data': {}};
        }
      });

      await pumpDetail(
        tester,
        api: api,
        post: const WeiboPost(
          id: '500',
          author: '测试用户',
          authorUid: '42',
          text: '微店那个提示的铃声太响了我PTSD了',
          comments: 2,
        ),
      );

      // Zero automatic folded-comment retries on load.
      expect(
        calls.where((c) => c.contains('buildComments')),
        hasLength(1),
      );
      expect(find.text('暂无评论'), findsNothing);
      expect(find.text('部分评论可能已被折叠'), findsOneWidget);
      expect(find.byKey(const ValueKey('load-folded-comments')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('load-folded-comments')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('folded-comments-divider')), findsOneWidget);
      expect(find.text('以下为折叠评论'), findsOneWidget);
      expect(find.text('水獭纱手'), findsOneWidget);
      expect(find.byKey(const ValueKey('load-folded-comments')), findsNothing);
    });

    testWidgets('shows normal empty state for 0 comments and hides button when replies account for total',
        (tester) async {
      final zeroApi = PostDetailApi(getJson: (uri) async {
        if (uri.path == '/statuses/show') {
          return {
            'ok': 1,
            'data': {
              'idstr': '501',
              'text': '零评论帖子',
              'comments_count': 0,
              'user': {'idstr': '42', 'screen_name': '作者'},
            },
          };
        }
        return {'ok': 1, 'data': [], 'max_id': 0};
      });

      await pumpDetail(
        tester,
        api: zeroApi,
        post: const WeiboPost(
          id: '501',
          author: '作者',
          authorUid: '42',
          text: '零评论帖子',
          comments: 0,
        ),
      );

      expect(find.text('暂无评论'), findsOneWidget);
      expect(find.byKey(const ValueKey('load-folded-comments')), findsNothing);

      final accountedApi = PostDetailApi(getJson: (uri) async {
        if (uri.path == '/statuses/show') {
          return {
            'ok': 1,
            'data': {
              'idstr': '502',
              'text': '共2条评论（1条主评论+1条楼中楼）',
              'comments_count': 2,
              'user': {'idstr': '42', 'screen_name': '作者'},
            },
          };
        }
        return {
          'ok': 1,
          'data': [
            {
              'idstr': '800',
              'text': '主评论',
              'reply_count': 1,
              'user': {'idstr': '1', 'screen_name': '读者'},
            },
          ],
          'max_id': 0,
        };
      });

      await pumpDetail(
        tester,
        api: accountedApi,
        post: const WeiboPost(
          id: '502',
          author: '作者',
          authorUid: '42',
          text: '共2条评论（1条主评论+1条楼中楼）',
          comments: 2,
        ),
      );

      expect(find.text('主评论'), findsOneWidget);
      // 4A: short list (<= 5 entries) hides redundant "没有更多内容" footer.
      expect(find.text('没有更多内容'), findsNothing);
      expect(find.byKey(const ValueKey('load-folded-comments')), findsNothing);
    });

    testWidgets('empty folded probe shows notice and switching sort resets foldedChecked',
        (tester) async {
      final api = PostDetailApi(getJson: (uri) async {
        if (uri.path == '/statuses/show') {
          return {
            'ok': 1,
            'data': {
              'idstr': '503',
              'text': '筛选评论帖子',
              'comments_count': 3,
              'user': {'idstr': '42', 'screen_name': '作者'},
            },
          };
        }
        if (uri.path == '/ajax/statuses/buildComments') {
          if (uri.queryParameters['flow'] == null) {
            return {
              'ok': 1,
              'data': [],
              'filter_group': [
                {'title': '按热度', 'param': 'flow=0'},
                {'title': '按时间', 'param': 'flow=1'},
              ],
              'max_id': 0,
            };
          }
          return {
            'ok': 1,
            'data': [],
            'max_id': 0,
            'trendsText': '博主已开启评论精选',
          };
        }
        return {'ok': 0, 'msg': '还没有人评论'};
      });

      await pumpDetail(
        tester,
        api: api,
        post: const WeiboPost(
          id: '503',
          author: '作者',
          authorUid: '42',
          text: '筛选评论帖子',
          comments: 3,
        ),
      );

      expect(find.text('博主已开启评论精选'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('load-folded-comments')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('folded-comments-empty')), findsOneWidget);
      expect(find.text('博主已开启评论精选'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('detail-comment-order')));
      await tester.pumpAndSettle();
      expect(find.text('按时间'), findsOneWidget);
      expect(find.byKey(const ValueKey('load-folded-comments')), findsOneWidget);
    });
  });
}
