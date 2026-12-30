import 'dart:async';
import 'dart:io';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/detail_order_settings.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/comment_images.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/feed_list.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/reading/reading_text_settings.dart';

void main() {
  setUp(() => DetailOrderSettings.resetForTest());

  testWidgets('known replies expand under their parent and can be reopened',
      (tester) async {
    var replyRequests = 0;
    final commentRequests = <String>[];
    final api = PostDetailApi(getJson: (uri) async {
      Map<String, dynamic> comment(String id, String text, {int? replies}) => {
            'idstr': id,
            'text': text,
            'user': {'screen_name': '读者'},
            if (replies != null) 'reply_count': replies,
          };
      switch (uri.path) {
        case '/statuses/show':
          return {
            'ok': 1,
            'data': {
              'idstr': '123',
              'text': '微博正文内容',
              'user': {'idstr': '42'},
            }
          };
        case '/ajax/statuses/buildComments':
          if (uri.queryParameters['fetch_level'] == '1') {
            replyRequests++;
            expect(uri.queryParameters['id'], '1');
            expect(uri.queryParameters['uid'], '42');
            return {
              'ok': 1,
              'data': [comment('4', '子回复内容')],
            };
          }
          final flow = uri.queryParameters['flow'];
          commentRequests.add('${uri.path}?flow=$flow');
          if (flow == '0') {
            expect(uri.host, 'weibo.com');
            expect(uri.queryParameters, {
              'id': '123',
              'uid': '42',
              'is_mix': '0',
              'fetch_level': '0',
              'is_reload': '1',
              'is_show_bulletin': '2',
              'count': '20',
              'locale': 'zh-CN',
              'flow': '0',
            });
            return {
              'ok': 1,
              'data': [
                {
                  ...comment('1', '有回复的评论', replies: 1),
                  'text': '有回复的评论<a href="https://t.cn/invalid">评论配图</a>',
                  'pics': [
                    for (var i = 1; i <= 3; i++)
                      {'url': 'https://wx1.sinaimg.cn/large/photo$i.jpg'},
                  ],
                },
                comment('2', '没有回复的评论', replies: 0),
                comment('3', '回复数未知的评论'),
              ],
            };
          }
          return {
            'ok': 1,
            'filter_group': [
              {'title': '按时间', 'param': 'flow=1'},
            ],
            'data': [comment('5', '时间序评论')],
          };
        default:
          commentRequests.add(uri.path);
          return {
            'ok': 1,
            'data': {
              'data': [
                comment('1', '有回复的评论', replies: 1),
                comment('2', '没有回复的评论', replies: 0),
                comment('3', '回复数未知的评论'),
              ],
              'max': 1,
            }
          };
      }
    });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PostDetailPage(
            initial: const WeiboPost(
                id: '123', author: '作者', authorUid: '42', text: '正文'),
            api: api)));
    await tester.pumpAndSettle();
    expect(commentRequests, ['/ajax/statuses/buildComments?flow=0']);
    expect(
        tester
            .widget<CommentImages>(find.byType(CommentImages))
            .images
            .map((image) => image.viewerUrl),
        [
          for (var i = 1; i <= 3; i++)
            'https://wx1.sinaimg.cn/large/photo$i.jpg',
        ]);
    expect(find.textContaining('评论配图'), findsNothing);
    expect(find.text('按热度'), findsOneWidget);
    expect(replyRequests, 0);
    expect(find.text('查看 1 条回复'), findsOneWidget);
    expect(find.text('查看回复'), findsNothing);
    await tester.tap(find.text('查看 1 条回复'));
    await tester.pumpAndSettle();
    expect(find.text('子回复内容'), findsOneWidget);
    expect(find.text('打开回复页'), findsNothing);
    await tester.tap(find.text('收起回复'));
    await tester.pumpAndSettle();
    expect(find.text('子回复内容'), findsNothing);
    await tester.tap(find.text('查看 1 条回复'));
    await tester.pumpAndSettle();
    expect(find.text('子回复内容'), findsOneWidget);
    expect(replyRequests, 1);
    final thread = find.byKey(const ValueKey('inline-replies-1'));
    final orderPicker = find.descendant(
      of: find.byKey(const ValueKey('detail-tabs')),
      matching: find.byType(ReplyOrderToggle),
    );
    expect(orderPicker, findsOneWidget);
    expect(
      find.descendant(of: thread, matching: find.text('按热度')),
      findsNothing,
    );
    expect(tester.widget<ReplyOrderToggle>(orderPicker).order, DetailOrder.hot);
    expect(find.descendant(of: orderPicker, matching: find.text('按热度')),
        findsOneWidget);
    expect(find.descendant(of: orderPicker, matching: find.text('按时间')),
        findsOneWidget);
    expect(find.text('默认排序'), findsNothing);
    await tester
        .tap(find.descendant(of: orderPicker, matching: find.text('按时间')));
    await tester.pumpAndSettle();
    expect(find.text('时间序评论'), findsOneWidget);
    expect(
        tester.widget<ReplyOrderToggle>(orderPicker).order, DetailOrder.time);
    expect(find.descendant(of: orderPicker, matching: find.text('按时间')),
        findsOneWidget);
    await tester
        .tap(find.descendant(of: orderPicker, matching: find.text('按热度')));
    await tester.pumpAndSettle();
    expect(commentRequests.last, '/ajax/statuses/buildComments?flow=0');
    expect(find.text('查看 1 条回复'), findsOneWidget);
  });

  testWidgets('inline reply order resets its cursor and applies to more pages',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requests = <(String?, String?)>[];
    Map<String, dynamic> row(String id, String label, int minute) => {
          'idstr': id,
          'text': label,
          'created_at': 'Mon Nov 23 16:$minute:00 +0800 2026',
          'user': {'screen_name': '读者'},
        };
    final older = row('11', '旧回复', 41);
    final newer = row('12', '新回复', 57);
    final newest = row('13', '最新回复', 59);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: PostDetailPage(
        initial: const WeiboPost(
          id: '123',
          author: '作者',
          authorUid: '42',
          text: '正文',
        ),
        api: PostDetailApi(
          canReadDesktopMedia: () => true,
          getJson: (uri) async {
            if (uri.path == '/statuses/show') {
              return {
                'ok': 1,
                'data': {
                  'idstr': '123',
                  'text': '正文',
                  'user': {'idstr': '42', 'screen_name': '作者'},
                },
              };
            }
            final params = uri.queryParameters;
            if (uri.path != '/ajax/statuses/buildComments') return {'ok': 0};
            if (params['fetch_level'] == '0') {
              return {
                'ok': 1,
                'data': [
                  {...row('1', '主评论', 20), 'total_number': 3},
                ],
              };
            }
            expect(params['id'], '1');
            final cursor = params['max_id'];
            requests.add((params['flow'], cursor));
            return {
              'ok': 1,
              'data': cursor == null ? [older, newer] : [newest],
              'max_id': cursor == null ? 'next' : '0',
            };
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final expand = find.text('查看 3 条回复');
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();

    final thread = find.byKey(const ValueKey('inline-replies-1'));
    final inlineOrder = find.byKey(const ValueKey('inline-reply-order-1'));
    Finder inThread(String text) =>
        find.descendant(of: thread, matching: find.text(text));
    double top(String text) => tester.getTopLeft(inThread(text)).dy;
    expect(top('旧回复'), lessThan(top('新回复')));
    expect(inThread('按热度'), findsOneWidget);
    await tester.ensureVisible(inlineOrder);
    await tester.pumpAndSettle();
    await tester
        .tap(find.descendant(of: inlineOrder, matching: find.text('按时间')));
    await tester.pumpAndSettle();
    expect(inThread('按时间'), findsOneWidget);
    expect(top('新回复'), lessThan(top('旧回复')));

    final more = inThread('继续加载更多回复');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(top('最新回复'), lessThan(top('新回复')));
    expect(more, findsNothing);
    expect(requests, [('0', null), ('1', null), ('1', 'next')]);

    await tester.ensureVisible(inlineOrder);
    await tester.pumpAndSettle();
    await tester
        .tap(find.descendant(of: inlineOrder, matching: find.text('按热度')));
    await tester.pumpAndSettle();
    expect(requests.last, ('0', null));
    expect(inThread('按热度'), findsOneWidget);
    expect(inThread('最新回复'), findsNothing);
    expect(top('旧回复'), lessThan(top('新回复')));
  });

  for (final scenario in [
    'missing UID',
    'desktop error',
    'malformed desktop'
  ]) {
    test('hot comments fall back to mobile for $scenario', () async {
      final requests = <Uri>[];
      final api = PostDetailApi(getJson: (uri) async {
        requests.add(uri);
        if (uri.host == 'weibo.com') {
          if (scenario == 'malformed desktop') return {'ok': 1, 'data': {}};
          throw const FeedException('Desktop unavailable');
        }
        return {
          'ok': 1,
          'data': {
            'data': [
              {
                'idstr': '1',
                'text': '正文<a href="https://t.cn/broken">评论配图</a>',
                'user': {'screen_name': '读者'},
                'pic': {'url': 'https://wx1.sinaimg.cn/large/mobile.jpg'},
              },
            ],
            'max_id': uri.queryParameters['max_id'] == null ? 'mobile-next' : 0,
          },
        };
      });
      final uid = scenario == 'missing UID' ? null : '42';
      final result = await api.fetchEntries('123', DetailTab.comments,
          authorUid: uid, order: DetailOrder.hot);
      expect(requests.map((uri) => uri.path), [
        if (uid != null) '/ajax/statuses/buildComments',
        '/comments/hotflow',
      ]);
      expect(result.entries.single.images.single.viewerUrl,
          'https://wx1.sinaimg.cn/large/mobile.jpg');
      expect(result.entries.single.text, '正文');
      await api.fetchEntries('123', DetailTab.comments,
          authorUid: '42', order: DetailOrder.hot, cursor: result.cursor);
      expect(requests.last.host, 'm.weibo.cn');
      expect(requests.last.queryParameters['max_id'], 'mobile-next');
      expect(requests.where((uri) => uri.host == 'weibo.com'),
          hasLength(uid == null ? 0 : 1));
    });
  }

  test('hot comments keep desktop and mobile pagination cursors separate',
      () async {
    final requests = <Uri>[];
    final api = PostDetailApi(getJson: (uri) async {
      requests.add(uri);
      final params = uri.queryParameters;
      if (uri.host == 'weibo.com') {
        if (params['max_id'] == 'desktop-next') return {'ok': 0};
        return {'ok': 1, 'data': [], 'max_id_str': 'desktop-next'};
      }
      return {
        'ok': 1,
        'data': {'data': [], 'max_id': 'mobile-next', 'max_id_type': 0},
      };
    });
    Future<DetailEntries> page([FeedCursor? cursor]) =>
        api.fetchEntries('123', DetailTab.comments,
            authorUid: '42', order: DetailOrder.hot, cursor: cursor);

    final first = await page();
    expect(first.cursor?.parameters, {'flow': '0', 'max_id': 'desktop-next'});
    final fallback = await page(first.cursor);
    expect(requests[1].queryParameters['flow'], '0');
    expect(requests[1].queryParameters['max_id'], 'desktop-next');
    expect(requests[2].host, 'm.weibo.cn');
    expect(requests[2].queryParameters['max_id'], isNull);
    final repeated = await page(fallback.cursor);
    expect(requests[3].queryParameters['max_id'], 'mobile-next');
    expect(repeated.hasMore, isFalse);
    expect(repeated.cursor, isNull);
  });

  testWidgets('tapping comments and replies sends to the selected comment ID',
      (tester) async {
    final writes = <Map<String, String>>[];
    const parent = {
      'idstr': '456',
      'text': '主评论正文',
      'reply_count': 1,
      'user': {'screen_name': '评论作者'}
    };
    const child = {
      'idstr': '789',
      'text': '子回复正文',
      'user': {'screen_name': '子回复作者'}
    };
    final detail = PostDetailApi(getJson: (uri) async {
      return switch (uri.path) {
        '/statuses/show' => {
            'ok': 1,
            'data': {'idstr': '123', 'text': '微博正文'}
          },
        '/comments/hotFlowChild' => {
            'ok': 1,
            'data': [child]
          },
        _ => {
            'ok': 1,
            'data': {
              'data': [parent],
              'max': 0
            }
          },
      };
    });
    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'uid': '1', 'st': 'token'}
      },
      postForm: (uri, body) async {
        expect(uri.path, '/api/comments/reply');
        writes.add(body);
        return {'ok': 1};
      },
    );
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (_, child) => PostActions(api: actions, child: child!),
      home: PostDetailPage(
        initial: const WeiboPost(id: '123', author: '作者', text: '正文'),
        api: detail,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextButton, '回复'), findsNothing);

    Future<void> reply(String body, String author) async {
      final text = find.text(body);
      await tester.ensureVisible(text);
      await tester.tap(text);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.descendant(
          of: find.byType(BottomSheet), matching: find.text('回复')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, '回复 $author'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '这是一条回复');
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-send')));
      await tester.pumpAndSettle();
    }

    await reply('主评论正文', '评论作者');
    expect(writes.map((body) => body['cid']), ['456']);
    expect(find.text('主评论正文'), findsOneWidget);
    await tester.tap(find.text('查看 2 条回复'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, '回复'), findsNothing);
    await reply('子回复正文', '子回复作者');

    // Replies stay inline: no separate thread page is pushed.
    expect(find.text('打开回复页'), findsNothing);
    expect(find.text('收起回复'), findsOneWidget);
    await reply('子回复正文', '子回复作者');

    expect(writes.map((body) => body['cid']), ['456', '789', '789']);
    expect(writes.map((body) => body['mid']), ['123', '123', '123']);
  });

  testWidgets('tapping repost body opens that repost', (tester) async {
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show')
        return {
          'ok': 1,
          'data': {'idstr': uri.queryParameters['id'], 'text': '正文'}
        };
      if (uri.path == '/api/statuses/repostTimeline')
        return {
          'ok': 1,
          'data': {
            'data': [
              {
                'idstr': '456',
                'text': '点击转发正文',
                'user': {'screen_name': '转发作者'}
              }
            ],
            'max': 1
          }
        };
      return {
        'ok': 1,
        'data': {'data': [], 'max': 0}
      };
    });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PostDetailPage(
            initial: const WeiboPost(id: '123', author: '作者', text: '正文'),
            api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('转发 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('点击转发正文'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('转发操作'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(BottomSheet), matching: find.text('查看微博详情')));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(PostDetailPage), matching: find.byType(BackButton)),
        findsOneWidget);
  });
  for (final terminal in [false, true]) {
    testWidgets('failed refresh retries page one after terminal=$terminal',
        (tester) async {
      var fail = false;
      final pages = <String>[];
      final api = PostDetailApi(getJson: (uri) async {
        if (uri.path == '/statuses/show')
          return {
            'ok': 1,
            'data': {'idstr': '123', 'text': '正文'}
          };
        pages.add(uri.queryParameters['max_id'] ?? 'first');
        if (fail) throw const FeedException('刷新断网');
        return {
          'ok': 1,
          'data': {
            'data': [
              {
                'id': '1',
                'text': '已有评论',
                'user': {'screen_name': '用户'}
              }
            ],
            'max_id': terminal ? '0' : 'next'
          }
        };
      });
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: PostDetailPage(
              initial: const WeiboPost(id: '123', author: '作者', text: '正文'),
              api: api)));
      await tester.pumpAndSettle();
      fail = true;
      await tester
          .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
          .onRefresh();
      await tester.pumpAndSettle();
      expect(find.text('已有评论'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(
          pages.where((page) => page == 'first'), ['first', 'first', 'first']);
      expect(find.text('刷新断网'), findsNothing);
    });
  }
  testWidgets('home long-post link survives cache and opens the full text',
      (tester) async {
    final cached = postFromSnapshot(postToSnapshot(WeiboPost.fromJson({
      'idstr': '123',
      'text_raw': '长微博的开头……全文',
      'isLongText': true,
    })));
    final feed = FeedController(
        load: (_) async => FeedPage(posts: [
              cached,
              const WeiboPost(id: '124', author: '作者', text: '普通微博'),
            ]));
    addTearDown(feed.dispose);
    await feed.refresh();
    final requests = <String>[];
    final api = PostDetailApi(getJson: (uri) async {
      requests.add(uri.path);
      return switch (uri.path) {
        '/statuses/show' => {
            'ok': 1,
            'data': {'idstr': '123', 'text': '短正文', 'isLongText': true}
          },
        '/statuses/extend' => {
            'ok': 1,
            'data': {'longTextContent': '展开后的完整正文'}
          },
        _ => {
            'ok': 1,
            'data': {'data': []}
          },
      };
    });
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: FeedList(
          controller: feed,
          storageKey: 'home-long-post',
          hasSession: true,
          onOpenSession: () {},
          detailApi: api,
          showFullTextLink: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('查看全文'), findsNothing);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byWidgetPredicate((widget) =>
          widget is RichText && widget.text.toPlainText() == '长微博的开头……全文'),
    );
    final marker = paragraph
        .getBoxesForSelection(
            const TextSelection(baseOffset: 8, extentOffset: 10))
        .single;
    await tester.tapAt(paragraph.localToGlobal(marker.toRect().center));
    await tester.pumpAndSettle();
    expect(find.text('展开后的完整正文'), findsOneWidget);
    expect(find.text('查看全文'), findsNothing);
    expect(requests, contains('/statuses/extend'));
  });

  testWidgets('tap timeline text opens full post and back retains the list',
      (tester) async {
    final feed = FeedController(
        load: (_) async => const FeedPage(
            posts: [WeiboPost(id: '123', author: '作者', text: '点击这条正文')]));
    addTearDown(feed.dispose);
    await feed.refresh();
    final api = PostDetailApi(
        getJson: (uri) async => uri.path == '/statuses/show'
            ? {
                'ok': 1,
                'data': {'idstr': '123', 'text': '完整正文'}
              }
            : {
                'ok': 1,
                'data': {'data': [], 'max': 0}
              });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
            body: FeedList(
                controller: feed,
                storageKey: 'detail-navigation',
                hasSession: true,
                onOpenSession: () {},
                detailApi: api))));
    await tester.tap(find.text('点击这条正文'));
    await tester.pumpAndSettle();
    expect(find.byType(PostDetailPage), findsOneWidget);
    expect(find.text('完整正文'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(PostDetailPage), matching: find.byType(BackButton)));
    await tester.pumpAndSettle();
    expect(find.text('点击这条正文'), findsOneWidget);
  });

  testWidgets(
      'failed next page retries same page and deduplicates repeated items',
      (tester) async {
    final pages = <String>[];
    var fail = true;
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show')
        return {
          'ok': 1,
          'data': {'id': '123', 'text': '全文'}
        };
      final page = uri.queryParameters['max_id'] ?? 'first';
      pages.add(page);
      if (page == 'next' && fail) throw const FeedException('暂时断网');
      return {
        'ok': 1,
        'data': {
          'data': [
            {
              'id': '1',
              'user': {'screen_name': '读者'},
              'text': '第一条'
            },
            if (page == 'next')
              {
                'id': '2',
                'user': {'screen_name': '读者'},
                'text': '第二条'
              },
          ],
          'max_id': page == 'next' ? '0' : 'next'
        }
      };
    });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PostDetailPage(
            initial: const WeiboPost(id: '123', author: '作者', text: '正文'),
            api: api)));
    await tester.pumpAndSettle();
    expect(pages, ['first', 'next']);
    final scroll = find.byType(CustomScrollView);
    await tester.drag(scroll, const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(pages, ['first', 'next']);
    await tester.drag(scroll, const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(find.text('第一条'), findsOneWidget);
    expect(find.text('暂时断网'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(pages, ['first', 'next', 'next']);
    expect(find.text('第一条'), findsOneWidget);
    expect(find.text('第二条'), findsOneWidget);
  });

  testWidgets('keeps seed on failure and switches lists without reloading',
      (tester) async {
    final calls = <String>[];
    final api = PostDetailApi(getJson: (uri) async {
      calls.add(uri.path);
      if (uri.path == '/statuses/show') throw const FeedException('仅粉丝可见');
      return {
        'ok': 1,
        'data': {'data': [], 'max': 0}
      };
    });
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PostDetailPage(
            initial: const WeiboPost(id: '123', author: '作者', text: '缓存正文'),
            api: api)));
    await tester.pumpAndSettle();
    expect(find.text('缓存正文'), findsOneWidget);
    expect(find.text('仅粉丝可见'), findsOneWidget);
    await tester.tap(find.text('赞 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('评论 0'));
    await tester.pumpAndSettle();
    expect(calls.where((p) => p == '/comments/hotflow'), hasLength(1));
    expect(calls.where((p) => p == '/api/attitudes/show'), hasLength(1));
  });
  testWidgets('late response after back does not update disposed page',
      (tester) async {
    final response = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PostDetailPage(
            initial: const WeiboPost(id: '123', author: '作者', text: '正文'),
            api: PostDetailApi(getJson: (_) => response.future))));
    await tester.pumpWidget(const MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: SizedBox()));
    response.complete({'ok': 0});
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'detail tabs omit top divider, pin sort control on right on demand, and offer direct comment like button',
      (tester) async {
    final likedCalls = <(String, bool)>[];
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show') {
        return {
          'ok': 1,
          'data': {
            'idstr': '123',
            'text': '正文内容',
            'user': {'idstr': '42', 'screen_name': '作者'},
            'reposts_count': 0,
            'comments_count': 1,
            'attitudes_count': 0,
          },
        };
      }
      if (uri.path == '/comments/hotflow') {
        return {
          'ok': 1,
          'data': {
            'data': [
              {
                'idstr': '999001',
                'text': '测试评论',
                'created_at': '今天 16:33',
                'like_count': 2,
                'liked': false,
                'user': {'idstr': '88', 'screen_name': '评论者'},
              }
            ],
            'max': 1,
          },
        };
      }
      return {
        'ok': 1,
        'data': {'data': [], 'max': 1},
      };
    });

    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'st': 'tok'},
      },
      postForm: (uri, fields, {photo}) async {
        likedCalls.add((fields['id'] ?? '', uri.path.endsWith('/update')));
        return {'ok': 1};
      },
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: PostActions(
        api: actions,
        child: PostDetailPage(
          initial: const WeiboPost(id: '123', author: '作者', text: '正文内容'),
          api: api,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Detail PostCard must not draw a bottom divider above the 3 tabs.
    final cardBox = tester.widget<DecoratedBox>(find
        .descendant(
            of: find.byType(PostCard).first,
            matching: find.byType(DecoratedBox))
        .first);
    expect((cardBox.decoration as BoxDecoration).border, isNull);

    // Sort toggle sits inside detail-tabs when comments tab is active.
    final tabs = find.byKey(const ValueKey('detail-tabs'));
    final sort =
        find.descendant(of: tabs, matching: find.byType(ReplyOrderToggle));
    expect(sort, findsOneWidget);

    // Switching to reposts hides the on-demand trailing sort control.
    await tester.tap(find.text('转发 0'));
    await tester.pumpAndSettle();
    expect(sort, findsNothing);

    // Switching back to comments restores sort control and shows direct comment like button.
    await tester.tap(find.text('评论 1'));
    await tester.pumpAndSettle();
    expect(sort, findsOneWidget);

    final likeBtn = find.byKey(const ValueKey('comment-like-999001'));
    expect(likeBtn, findsOneWidget);
    expect(
        find.descendant(of: likeBtn, matching: find.text('2')), findsOneWidget);

    await tester.tap(likeBtn);
    await tester.pumpAndSettle();
    expect(likedCalls, [('999001', true)]);
    expect(
        find.descendant(of: likeBtn, matching: find.text('3')), findsOneWidget);
  });

  testWidgets(
      'inline sub-comment preview aligns author ID with first line across reading sizes, emojis, and image-only replies',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final emojiStore = EmojiCatalogStore(
      supportDirectory: () async => throw const FileSystemException(),
    );
    final textSettings = ReadingTextSettings()..value = ReadingTextSize.large;
    addTearDown(() {
      emojiStore.dispose();
      textSettings.dispose();
    });
    await tester.runAsync(emojiStore.initialize);

    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show') {
        return {
          'ok': 1,
          'data': {
            'idstr': '123',
            'text': '正文内容',
            'user': {'idstr': '42', 'screen_name': '作者'},
          },
        };
      }
      if (uri.path == '/comments/hotflow' || uri.path == '/api/comments/show') {
        return {
          'ok': 1,
          'data': {
            'data': [
              {
                'idstr': '101',
                'text': '单行预览评论',
                'user': {'idstr': '11', 'screen_name': '主评甲'},
                'reply_count': 1,
                'comments': [
                  {
                    'idstr': '201',
                    'text': '这是单行回复对得齐',
                    'user': {'idstr': '21', 'screen_name': '甲子'},
                  },
                ],
              },
              {
                'idstr': '102',
                'text': '双行与表情预览评论',
                'user': {'idstr': '12', 'screen_name': '主评乙'},
                'reply_count': 2,
                'comments': [
                  {
                    'idstr': '202',
                    'text': '这是一条非常非常长一定会在狭窄手机屏幕上换行显示成两行的子评论内容测试对齐效果',
                    'user': {'idstr': '22', 'screen_name': '乙子'},
                  },
                  {
                    'idstr': '203',
                    'text': '[2021]',
                    'user': {'idstr': '23', 'screen_name': '丙子'},
                  },
                ],
              },
              {
                'idstr': '103',
                'text': '纯图预览评论',
                'user': {'idstr': '13', 'screen_name': '主评丙'},
                'reply_count': 1,
                'comments': [
                  {
                    'idstr': '204',
                    'text': '',
                    'pic': {'url': 'https://wx1.sinaimg.cn/large/subimg.jpg'},
                    'user': {'idstr': '24', 'screen_name': '丁子'},
                  },
                ],
              },
              {
                'idstr': '104',
                'text': '图文预览评论',
                'user': {'idstr': '14', 'screen_name': '主评丁'},
                'reply_count': 1,
                'comments': [
                  {
                    'idstr': '205',
                    'text': '带文字也有图',
                    'pic': {'url': 'https://wx1.sinaimg.cn/large/subimg2.jpg'},
                    'user': {'idstr': '25', 'screen_name': '戊子'},
                  },
                ],
              },
            ],
            'max': 1,
          },
        };
      }
      return {
        'ok': 1,
        'data': {'data': [], 'max': 1},
      };
    });

    Future<void> pumpDetail(ReadingTextSize size) async {
      textSettings.value = size;
      await tester.pumpWidget(
        ReadingTextScope(
          settings: textSettings,
          child: EmojiScope(
            store: emojiStore,
            child: MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: const [Locale('zh'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: PostDetailPage(
                initial: const WeiboPost(id: '123', author: '作者', text: '正文内容'),
                api: api,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> assertAlignments() async {
      // 1. Single-line text reply.
      final singleThread = find.byKey(const ValueKey('inline-replies-101'));
      await tester.ensureVisible(singleThread);
      await tester.pumpAndSettle();
      final singleAuthor =
          find.descendant(of: singleThread, matching: find.text('甲子：'));
      final singleBody = find.descendant(
          of: singleThread,
          matching: find.byWidgetPredicate(
              (w) => w is EmojiText && w.text == '这是单行回复对得齐'));
      expect(
        (tester.getCenter(singleAuthor).dy - tester.getCenter(singleBody).dy)
            .abs(),
        lessThanOrEqualTo(0.5),
      );
      expect(
        (tester.getSize(singleAuthor).height -
                tester.getSize(singleBody).height)
            .abs(),
        lessThanOrEqualTo(0.5),
      );

      // 2. Multi-line wrapped text reply & emoji-only reply.
      final wrapThread = find.byKey(const ValueKey('inline-replies-102'));
      await tester.ensureVisible(wrapThread);
      await tester.pumpAndSettle();
      final wrapAuthor =
          find.descendant(of: wrapThread, matching: find.text('乙子：'));
      final wrapBody = find.descendant(
          of: wrapThread,
          matching: find.byWidgetPredicate(
              (w) => w is EmojiText && w.text.startsWith('这是一条非常非常长')));
      final wrapAuthorBox = tester.getRect(wrapAuthor);
      final wrapBodyBox = tester.getRect(wrapBody);
      expect(wrapBodyBox.height, greaterThan(wrapAuthorBox.height * 1.5));
      expect(
          (wrapAuthorBox.top - wrapBodyBox.top).abs(), lessThanOrEqualTo(0.5));

      final emojiAuthor =
          find.descendant(of: wrapThread, matching: find.text('丙子：'));
      final emojiBody = find.descendant(
          of: wrapThread,
          matching: find
              .byWidgetPredicate((w) => w is EmojiText && w.text == '[2021]'));
      expect(
        (tester.getCenter(emojiAuthor).dy - tester.getCenter(emojiBody).dy)
            .abs(),
        lessThanOrEqualTo(1.0),
      );

      // 3. Image-only reply.
      final imgThread = find.byKey(const ValueKey('inline-replies-103'));
      await tester.ensureVisible(imgThread);
      await tester.pumpAndSettle();
      final imgAuthor =
          find.descendant(of: imgThread, matching: find.text('丁子：'));
      final imgChip = find.descendant(
          of: imgThread, matching: find.byType(CommentInlineImageChip));
      expect(
        (tester.getCenter(imgAuthor).dy - tester.getCenter(imgChip).dy).abs(),
        lessThanOrEqualTo(0.5),
      );

      // 4. Text + image reply: image chip aligns left with body text, not author.
      final textImgThread = find.byKey(const ValueKey('inline-replies-104'));
      await tester.ensureVisible(textImgThread);
      await tester.pumpAndSettle();
      final textImgAuthor =
          find.descendant(of: textImgThread, matching: find.text('戊子：'));
      final textImgBody = find.descendant(
          of: textImgThread,
          matching: find
              .byWidgetPredicate((w) => w is EmojiText && w.text == '带文字也有图'));
      final textImgChip = find.descendant(
          of: textImgThread, matching: find.byType(CommentInlineImageChip));
      final textImgAuthorBox = tester.getRect(textImgAuthor);
      final textImgBodyBox = tester.getRect(textImgBody);
      final textImgChipBox = tester.getRect(textImgChip);
      expect((textImgAuthorBox.top - textImgBodyBox.top).abs(),
          lessThanOrEqualTo(0.5));
      expect((textImgChipBox.left - textImgBodyBox.left).abs(),
          lessThanOrEqualTo(0.5));
      expect(textImgChipBox.left, greaterThan(textImgAuthorBox.left));
      expect(textImgChipBox.top, greaterThanOrEqualTo(textImgBodyBox.bottom));
    }

    await pumpDetail(ReadingTextSize.large);
    await assertAlignments();
    await pumpDetail(ReadingTextSize.standard);
    await assertAlignments();
  });
}
