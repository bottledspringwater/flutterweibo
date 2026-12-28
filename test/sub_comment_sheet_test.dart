import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/comment_images.dart';
import 'package:flutterweibo/detail/comment_like_menu.dart';
import 'package:flutterweibo/detail/detail_order_settings.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/detail/sub_comment_sheet.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => DetailOrderSettings.resetForTest());

  test(
      'later pages strip inherited root and sibling photos using cached replies',
      () {
    const rootPhoto = PostImage(
      thumbnailUrl: 'https://wx1.sinaimg.cn/large/root.jpg',
      fullUrl: 'https://wx1.sinaimg.cn/large/root.jpg',
    );
    const siblingPhoto = PostImage(
      thumbnailUrl: 'https://wx1.sinaimg.cn/large/sibling.jpg',
      fullUrl: 'https://wx1.sinaimg.cn/large/sibling.jpg',
    );
    const parent = DetailEntry(id: '1', author: 'Root', text: '');
    const hydrated =
        DetailEntry(id: '1', author: 'Root', text: '', images: [rootPhoto]);
    const sibling = DetailEntry(
        id: '2', author: 'Sibling Name', text: '', images: [siblingPhoto]);
    final first = SubCommentCacheSnapshot.empty(parent).withPage(
      parent,
      const DetailEntries([sibling], hasMore: false, rootComment: hydrated),
      requestedOrder: DetailOrder.hot,
    );
    final second = first.withPage(
      parent,
      const DetailEntries([
        DetailEntry(id: '3', author: 'Reply', text: '', images: [rootPhoto]),
        DetailEntry(
            id: '4',
            author: 'Reply',
            text: '',
            replyToId: '1',
            images: [rootPhoto]),
        DetailEntry(
            id: '5',
            author: 'Reply',
            text: '',
            replyToId: '2',
            images: [siblingPhoto]),
        DetailEntry(
            id: '6',
            author: 'Reply',
            text: '回复@Sibling Name：你好',
            images: [siblingPhoto]),
        DetailEntry(
            id: '7',
            author: 'Reply',
            text: '',
            replyToId: '2',
            images: [siblingPhoto],
            hasOwnPhotoText: true),
        DetailEntry(
            id: '8',
            author: 'Reply',
            text: '',
            replyToId: '2',
            images: [siblingPhoto, rootPhoto]),
        DetailEntry(
            id: '9',
            author: 'Reply',
            text: '',
            replyTarget: ReplyTargetSummary(id: '2', author: 'Sibling Name'),
            images: [siblingPhoto]),
        DetailEntry(
            id: '10',
            author: 'Reply',
            text: '',
            replyToId: '11',
            images: [siblingPhoto]),
        DetailEntry(
            id: '11', author: 'New sibling', text: '', images: [siblingPhoto]),
      ], hasMore: false),
      requestedOrder: DetailOrder.hot,
      more: true,
    );
    for (final id in ['3', '4', '5', '6', '9', '10']) {
      expect(second.replies[id]!.images, isEmpty, reason: id);
    }
    expect(second.replies['7']!.images, [siblingPhoto]);
    expect(second.replies['8']!.images, [siblingPhoto, rootPhoto]);
    expect(second.replies['2']!.images, [siblingPhoto]);
  });

  test('hydrating the root preserves parent and cached images across pages',
      () {
    const working = PostImage(
      thumbnailUrl: 'https://wx1.sinaimg.cn/large/photo.jpg',
      fullUrl: 'https://wx1.sinaimg.cn/large/photo.jpg',
    );
    const degraded = PostImage(
      thumbnailUrl: 'https://wx2.sinaimg.cn/thumbnail/photo.jpg',
      fullUrl: 'https://wx2.sinaimg.cn/thumbnail/photo.jpg',
      width: 200,
    );
    const extra = PostImage(
      thumbnailUrl: 'https://wx1.sinaimg.cn/large/extra.jpg',
      fullUrl: 'https://wx1.sinaimg.cn/large/extra.jpg',
    );
    const parent = DetailEntry(
      id: '2',
      author: '主评',
      text: '原正文',
      images: [working],
      time: '今天',
    );
    const root = DetailEntry(
      id: '2',
      author: '主评',
      text: '新正文',
      replyCount: 8,
      avatar: 'https://tvax.sinaimg.cn/large/avatar.jpg',
    );
    final initial = SubCommentCacheSnapshot.empty(parent).withPage(
      parent,
      const DetailEntries([], hasMore: false, rootComment: root),
      requestedOrder: DetailOrder.hot,
    );
    expect(initial.rootEntry!.images, [working]);
    expect(initial.rootEntry!.text, root.text);
    expect(initial.rootEntry!.time, parent.time);

    const row = DetailEntry(
      id: '2',
      author: '主评',
      text: '新正文',
      region: '上海',
      images: [extra, degraded],
    );
    final next = initial.withPage(
      parent,
      const DetailEntries([row], hasMore: false),
      requestedOrder: DetailOrder.hot,
      more: true,
    );
    final hydrated = next.rootEntry!;
    expect(next.replies, isEmpty);
    expect(hydrated.images.first, extra);
    expect(hydrated.images.last.thumbnailUrl, working.thumbnailUrl);
    expect(hydrated.images.last.viewerUrl, working.viewerUrl);
    expect(hydrated.images.last.fullUrl, working.fullUrl);
    expect(hydrated.images.last.width, degraded.width);
    expect(hydrated.replyCount, 8);
    expect(hydrated.avatar, root.avatar);
    expect(hydrated.region, row.region);

    final emptyRoot = next.withPage(
      parent,
      const DetailEntries([], hasMore: false, rootComment: root),
      requestedOrder: DetailOrder.hot,
    );
    expect(emptyRoot.rootEntry!.images, hydrated.images);
  });

  Widget wrapApp(Widget child, {PostActionsApi? actions}) {
    final app = MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: child,
    );
    return actions == null ? app : PostActions(api: actions, child: app);
  }

  testWidgets(
      'Scheme C threshold: <= 5 expands inline, > 5 opens SubCommentSheet, and <= 2 fully previewed hides expand button',
      (tester) async {
    const picUrl = 'https://wx1.sinaimg.cn/large/photo1.jpg';
    final api = PostDetailApi(
      getJson: (uri) async {
        switch (uri.path) {
          case '/statuses/show':
            return {
              'ok': 1,
              'data': {
                'idstr': '100',
                'text': '原帖',
                'user': {'idstr': '10', 'screen_name': '原帖作者'},
              },
            };
          case '/comments/hotflow':
            return {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'idstr': '1',
                    'text': '两条已完整展示预览',
                    'reply_count': 2,
                    'user': {'idstr': '11', 'screen_name': '主评A'},
                    'comments': [
                      {
                        'idstr': '11',
                        'text': '第一条预览',
                        'user': {'idstr': '21', 'screen_name': '回复甲'},
                      },
                      {
                        'idstr': '12',
                        'text': '',
                        'user': {'idstr': '22', 'screen_name': '回复乙'},
                        'pic': {'url': picUrl},
                      },
                    ],
                  },
                  {
                    'idstr': '2',
                    'text': '四条楼中楼内联展开',
                    'reply_count': 4,
                    'user': {'idstr': '12', 'screen_name': '主评B'},
                  },
                  {
                    'idstr': '3',
                    'text': '八条楼中楼走抽屉',
                    'reply_count': 8,
                    'user': {'idstr': '13', 'screen_name': '主评C'},
                  },
                ],
                'max': 0,
              },
            };
          case '/comments/hotFlowChild':
            final cid = uri.queryParameters['cid'];
            return {
              'ok': 1,
              'total_number': cid == '3' ? 8 : 4,
              'data': [
                for (var i = 1; i <= (cid == '3' ? 8 : 4); i++)
                  {
                    'idstr': '${cid}_$i',
                    'text': '子回复${cid}_$i',
                    'user': {'idstr': '9$i', 'screen_name': '用户$i'},
                  },
              ],
            };
          default:
            return {'ok': 0};
        }
      },
    );

    await tester.pumpWidget(wrapApp(PostDetailPage(
      initial: const WeiboPost(id: '100', author: '原帖作者', text: '原帖'),
      api: api,
    )));
    await tester.pumpAndSettle();

    // 2 previewed of 2 total: no redundant 查看 2 条回复 button, inline image chip opens ImageViewer.
    expect(find.text('第一条预览'), findsOneWidget);
    expect(find.byType(CommentInlineImageChip), findsOneWidget);
    expect(find.text('查看 2 条回复'), findsNothing);

    await tester.tap(find.byType(CommentInlineImageChip));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    Navigator.of(tester.element(find.byType(ImageViewer))).pop();
    await tester.pumpAndSettle();

    // <= 5 replies expand inline.
    expect(find.text('查看 4 条回复'), findsOneWidget);
    await tester.ensureVisible(find.text('查看 4 条回复'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看 4 条回复'));
    await tester.pumpAndSettle();
    expect(find.byType(SubCommentSheet), findsNothing);
    expect(find.text('子回复2_1'), findsOneWidget);
    expect(find.text('收起回复'), findsOneWidget);

    // > 5 replies open SubCommentSheet drawer.
    final verticalScroll = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('查看全部 8 条回复'),
      150,
      scrollable: verticalScroll,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看全部 8 条回复'));
    await tester.pumpAndSettle();
    expect(find.byType(SubCommentSheet), findsOneWidget);
    expect(find.text('子回复3_1'), findsOneWidget);
  });

  testWidgets(
      'upgraded comment action sheet shows quote card, view image, and owner-only delete with fallback',
      (tester) async {
    const picUrl = 'https://wx1.sinaimg.cn/large/cphoto.jpg';
    final writes = <(String, Map<String, String>)>[];
    final desktopWrites = <(String, Map<String, dynamic>)>[];
    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'uid': '7', 'st': 'tok'},
      },
      postForm: (uri, fields) async {
        writes.add((uri.path, fields));
        if (uri.path == '/comments/destroy') {
          throw const FeedException('mobile destroy blocked');
        }
        return {'ok': 1};
      },
      desktopPostJson: (uri, body) async {
        desktopWrites.add((uri.path, body));
        return {'ok': 1};
      },
    );
    final api = PostDetailApi(
      getJson: (uri) async {
        switch (uri.path) {
          case '/statuses/show':
            return {
              'ok': 1,
              'data': {
                'idstr': '100',
                'text': '原帖',
                'user': {'idstr': '99', 'screen_name': '帖主'},
              },
            };
          case '/comments/hotflow':
            return {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'idstr': '501',
                    'text': '我的带图评论',
                    'created_at': '3分钟前',
                    'source': '来自上海',
                    'user': {'idstr': '7', 'screen_name': '我自己'},
                    'pic': {'url': picUrl},
                  },
                  {
                    'idstr': '502',
                    'text': '别人的评论',
                    'user': {'idstr': '8', 'screen_name': '路人'},
                  },
                ],
                'max': 0,
              },
            };
          default:
            return {'ok': 0};
        }
      },
    );

    await tester.pumpWidget(wrapApp(
      PostDetailPage(
        initial: const WeiboPost(
          id: '100',
          author: '帖主',
          authorUid: '99',
          text: '原帖',
        ),
        api: api,
      ),
      actions: actions,
    ));
    await tester.pumpAndSettle();

    // Non-owner comment does NOT show 删除评论.
    await tester.ensureVisible(find.text('别人的评论'));
    await tester.tap(find.text('别人的评论'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(
        find.descendant(of: sheet, matching: find.text('删除评论')), findsNothing);
    expect(
        find.descendant(of: sheet, matching: find.text('查看图片')), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Own image comment shows quoted preview card, 查看图片, and 删除评论.
    await Scrollable.ensureVisible(
      tester.element(find.text('我的带图评论')),
      alignment: 0.4,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的带图评论'));
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(
        find.descendant(of: sheet, matching: find.text('我自己')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('我的带图评论')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('查看图片')),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('删除评论')),
        findsOneWidget);

    await tester.tap(find.descendant(of: sheet, matching: find.text('查看图片')));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    Navigator.of(tester.element(find.byType(ImageViewer))).pop();
    await tester.pumpAndSettle();

    // Delete with confirmation removes the comment immediately.
    await tester.tap(find.text('我的带图评论'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: sheet, matching: find.text('删除评论')));
    await tester.pumpAndSettle();
    expect(find.text('删除这条评论？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除评论'));
    await tester.pumpAndSettle();

    expect(
        writes.any((w) => w.$1 == '/comments/destroy' && w.$2['cid'] == '501'),
        isTrue);
    expect(
        desktopWrites.any(
            (w) => w.$1 == '/ajax/comments/destroy' && w.$2['cid'] == '501'),
        isTrue);
    expect(find.text('已删除评论'), findsOneWidget);
    expect(find.text('我的带图评论'), findsNothing);
  });

  testWidgets(
      'SubCommentSheet keeps list visible during sort switch, syncs likes, sends quick replies, and preserves bottom clearance',
      (tester) async {
    final replyWrites = <(String, Map<String, String>)>[];
    final pendingTime = Completer<Map<String, dynamic>>();
    var sentReply = false;
    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': true, 'uid': '7', 'st': 'tok'},
      },
      postForm: (uri, fields) async {
        replyWrites.add((uri.path, fields));
        if (uri.path == '/api/comments/reply') sentReply = true;
        return {'ok': 1};
      },
    );
    final api = PostDetailApi(
      canReadDesktopMedia: () => true,
      getJson: (uri) async {
        switch (uri.path) {
          case '/statuses/show':
            return {
              'ok': 1,
              'data': {
                'idstr': '100',
                'text': '原帖',
                'user': {'idstr': '42', 'screen_name': '原帖作者'},
              },
            };
          case '/comments/hotflow':
            return {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'idstr': '300',
                    'text': '主评论300',
                    'reply_count': 6,
                    'user': {'idstr': '50', 'screen_name': '主评作者'},
                    'comments': [
                      {
                        'idstr': '301',
                        'text': '预览回复301',
                        'liked': false,
                        'like_count': 4,
                        'user': {'idstr': '51', 'screen_name': '回复1'},
                      },
                    ],
                  },
                  {
                    'idstr': '399',
                    'text': '末尾最后一条评论',
                    'user': {'idstr': '59', 'screen_name': '末尾用户'},
                  },
                ],
                'max': 0,
              },
            };
          case '/ajax/statuses/buildComments':
            if (uri.queryParameters['fetch_level'] == '0') {
              return {
                'ok': 1,
                'data': [
                  {
                    'idstr': '300',
                    'text': '主评论300',
                    'total_number': sentReply ? 7 : 6,
                    'user': {'idstr': '50', 'screen_name': '主评作者'},
                    'comments': [
                      {
                        'idstr': '301',
                        'text': '预览回复301',
                        'liked': false,
                        'like_count': 4,
                        'user': {'idstr': '51', 'screen_name': '回复1'},
                      },
                    ],
                  },
                  {
                    'idstr': '399',
                    'text': '末尾最后一条评论',
                    'user': {'idstr': '59', 'screen_name': '末尾用户'},
                  },
                ],
                'max': 0,
              };
            }
            final flow = uri.queryParameters['flow'];
            if (flow == '1' && !pendingTime.isCompleted) {
              return pendingTime.future;
            }
            if (flow == '1') {
              return {
                'ok': 1,
                'total_number': sentReply ? 7 : 6,
                'data': [
                  if (sentReply)
                    {
                      'idstr': '309',
                      'text': '刚发送的新回复',
                      'created_at': '刚刚',
                      'user': {'idstr': '7', 'screen_name': '我自己'},
                    },
                  {
                    'idstr': '301',
                    'text': '时间序首位回复',
                    'liked': false,
                    'like_count': 4,
                    'created_at': '1分钟前',
                    'user': {'idstr': '61', 'screen_name': '楼友1'},
                  },
                ],
              };
            }
            return {
              'ok': 1,
              'total_number': sentReply ? 7 : 6,
              'data': [
                if (sentReply)
                  {
                    'idstr': '309',
                    'text': '刚发送的新回复',
                    'created_at': '刚刚',
                    'user': {'idstr': '7', 'screen_name': '我自己'},
                  },
                for (var i = 1; i <= 6; i++)
                  {
                    'idstr': '${300 + i}',
                    'text': '热序回复$i',
                    'liked': false,
                    'like_count': 4,
                    'created_at': '5分钟前',
                    'user': {'idstr': '${60 + i}', 'screen_name': '楼友$i'},
                  },
              ],
            };
          default:
            return {'ok': 0};
        }
      },
    );

    await tester.pumpWidget(wrapApp(
      PostDetailPage(
        initial: const WeiboPost(
          id: '100',
          author: '原帖作者',
          authorUid: '42',
          text: '原帖',
        ),
        api: api,
      ),
      actions: actions,
    ));
    await tester.pumpAndSettle();

    // Bottom floating action bar clearance: scroll last comment into view above action bar.
    final verticalScroll = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('末尾最后一条评论'),
      250,
      scrollable: verticalScroll,
    );
    await tester.pumpAndSettle();
    final lastRect = tester.getRect(find.text('末尾最后一条评论'));
    final barRect = tester.getRect(find.byKey(const Key('detail-action-bar')));
    expect(lastRect.bottom, lessThanOrEqualTo(barRect.top));

    // Open Scheme C drawer.
    await tester.scrollUntilVisible(
      find.text('查看全部 6 条回复'),
      -250,
      scrollable: verticalScroll,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看全部 6 条回复'));
    await tester.pumpAndSettle();
    final sheet = find.byType(SubCommentSheet);
    expect(sheet, findsOneWidget);
    expect(find.text('热序回复1'), findsOneWidget);

    // Sort toggle keeps old list visible while loading new order (no blank flash).
    final sheetOrderToggle =
        find.descendant(of: sheet, matching: find.byType(ReplyOrderToggle));
    expect(sheetOrderToggle, findsOneWidget);
    await tester.tap(sheetOrderToggle);
    await tester.pump();
    expect(find.descendant(of: sheetOrderToggle, matching: find.text('按时间')),
        findsOneWidget);
    expect(find.text('热序回复1'), findsOneWidget);
    expect(
        find.descendant(
            of: sheet, matching: find.byType(LinearProgressIndicator)),
        findsOneWidget);
    pendingTime.complete({
      'ok': 1,
      'total_number': 6,
      'data': [
        {
          'idstr': '301',
          'text': '时间序首位回复',
          'liked': false,
          'like_count': 4,
          'created_at': '1分钟前',
          'user': {'idstr': '61', 'screen_name': '楼友1'},
        },
      ],
    });
    await tester.pumpAndSettle();
    expect(find.text('时间序首位回复'), findsOneWidget);

    // Quick reply input inside drawer sends reply and merges cleanly.
    await tester.enterText(
      find.descendant(of: sheet, matching: find.byType(TextField)),
      '测试快捷回复',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sub-comment-send')));
    await tester.pumpAndSettle();
    expect(
      replyWrites.any((w) =>
          w.$1 == '/api/comments/reply' &&
          w.$2['cid'] == '300' &&
          w.$2['content'] == '测试快捷回复'),
      isTrue,
    );
    expect(find.text('刚发送的新回复'), findsOneWidget);

    // Like a reply inside drawer and verify sync back on main PostDetailPage.
    await tester.tap(find.descendant(
      of: sheet,
      matching: find.byKey(const ValueKey('comment-like-301')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sub-comment-sheet-close')));
    await tester.pumpAndSettle();
    expect(find.byType(SubCommentSheet), findsNothing);
    expect(find.text('查看全部 7 条回复'), findsOneWidget);

    // Toggle inline/like verification: root comment like in drawer also reflects on main page.
    await tester.tap(find.text('查看全部 7 条回复'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(SubCommentSheet),
      matching: find.byKey(const ValueKey('comment-like-300')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sub-comment-sheet-close')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('comment-like-300')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
      'notification sub-comment fallback renders when missing from fetched pages and rootComment hydrates placeholder',
      (tester) async {
    final api = PostDetailApi(
      getJson: (uri) async {
        switch (uri.path) {
          case '/statuses/show':
            return {
              'ok': 1,
              'data': {
                'idstr': '100',
                'text': '原帖',
                'user': {'idstr': '42', 'screen_name': '原帖作者'},
              },
            };
          case '/comments/hotflow':
            return {
              'ok': 1,
              'data': {'data': const [], 'max': 0},
            };
          case '/comments/hotFlowChild':
            return {
              'ok': 1,
              'total_number': 10,
              'rootComment': {
                'idstr': '800',
                'text': '回填的根评论',
                'reply_count': 10,
                'user': {'idstr': '88', 'screen_name': '根作者'},
              },
              'data': [
                {
                  'idstr': '801',
                  'text': '普通回复',
                  'user': {'idstr': '89', 'screen_name': '旁人'},
                },
              ],
            };
          default:
            return {'ok': 0};
        }
      },
    );

    await tester.pumpWidget(wrapApp(PostDetailPage(
      initial: const WeiboPost(id: '100', author: '原帖作者', text: '原帖'),
      api: api,
      focusParentCommentId: '800',
      focusCommentId: '999',
      focusComment: const DetailEntry(
        id: '999',
        author: '通知作者',
        text: '兜底展示的通知回复',
      ),
    )));
    await tester.pumpAndSettle();

    expect(find.byType(SubCommentSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SubCommentSheet),
        matching: find.text('根作者'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(SubCommentSheet),
        matching: find.text('回填的根评论'),
      ),
      findsOneWidget,
    );
    expect(find.text('来自通知'), findsOneWidget);
    expect(find.text('兜底展示的通知回复'), findsOneWidget);
  });

  testWidgets(
      'CommentLikeMenu like button stays active after rebuild while menu is open',
      (tester) async {
    var likes = 0;
    final actions = PostActionsApi(
      getJson: (_) async => {
        'ok': 1,
        'data': {'login': 1, 'st': 'tok', 'uid': '1'},
      },
      postForm: (uri, fields) async {
        if (uri.path == '/api/likes/update') likes++;
        return {'ok': 1};
      },
    );
    final menuKey = GlobalKey<CommentLikeMenuState>();
    final rebuild = ValueNotifier<int>(0);
    addTearDown(rebuild.dispose);

    await tester.pumpWidget(wrapApp(
      actions: actions,
      Scaffold(
        body: ValueListenableBuilder<int>(
          valueListenable: rebuild,
          builder: (_, __, ___) => CommentLikeMenu(
            key: menuKey,
            entry: const DetailEntry(id: '601', author: '作者', text: '评论正文'),
          ),
        ),
      ),
    ));

    unawaited(menuKey.currentState!.openMenu());
    await tester.pumpAndSettle();
    rebuild.value++;
    await tester.pump();
    Navigator.of(tester.element(find.byType(CommentLikeMenu))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('comment-like-601')));
    await tester.pumpAndSettle();
    expect(likes, 1);
  });

  testWidgets(
      'SubCommentSheet opens Scheme A conversation chain view, loads unloaded ancestors, and restores flat list',
      (tester) async {
    final api = PostDetailApi(
      canReadDesktopMedia: () => true,
      getJson: (uri) async {
        switch (uri.path) {
          case '/statuses/show':
            return {
              'ok': 1,
              'data': {
                'idstr': '100',
                'text': '原帖',
                'user': {'idstr': '42', 'screen_name': '原帖作者'},
              },
            };
          case '/comments/hotflow':
            return {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'idstr': '700',
                    'text': '主评论700',
                    'reply_count': 6,
                    'user': {'idstr': '50', 'screen_name': '根作者'},
                  },
                ],
                'max': 0,
              },
            };
          case '/ajax/statuses/buildComments':
            final cursor = uri.queryParameters['max_id'];
            if (uri.queryParameters['fetch_level'] == '0') {
              return {
                'ok': 1,
                'data': [
                  {
                    'idstr': '700',
                    'text': '主评论700',
                    'total_number': 6,
                    'user': {'idstr': '50', 'screen_name': '根作者'},
                  },
                ],
                'max': 0,
              };
            }
            if (cursor == null || cursor == '0') {
              return {
                'ok': 1,
                'total_number': 6,
                'max_id': 'page2',
                'data': [
                  {
                    'idstr': '701',
                    'text': '独立子评论无强关联',
                    'user': {'idstr': '61', 'screen_name': '路人甲'},
                  },
                  {
                    'idstr': '703',
                    'text': '回复@父层用户: 焦点子评论',
                    'created_at': 'Tue Dec 01 10:10:00 +0800 2026',
                    'user': {'idstr': '63', 'screen_name': '焦点用户'},
                    'reply_comment': {
                      'idstr': '702',
                      'text': '未加载父评论摘要',
                      'user': {'idstr': '62', 'screen_name': '父层用户'},
                    },
                  },
                  {
                    'idstr': '704',
                    'text': '直接下级子回复',
                    'created_at': 'Tue Dec 01 10:12:00 +0800 2026',
                    'user': {'idstr': '64', 'screen_name': '追问用户'},
                    'reply_comment': {
                      'idstr': '703',
                      'text': '焦点子评论',
                      'user': {'idstr': '63', 'screen_name': '焦点用户'},
                    },
                  },
                  for (var i = 5; i <= 10; i++)
                    {
                      'idstr': '${700 + i}',
                      'text': '分页占位回复$i',
                      'user': {'idstr': '${70 + i}', 'screen_name': '楼友$i'},
                    },
                ],
              };
            }
            return {
              'ok': 1,
              'total_number': 6,
              'max_id': '0',
              'data': [
                {
                  'idstr': '702',
                  'text': '补全加载出来的真实父评论',
                  'created_at': 'Tue Dec 01 10:05:00 +0800 2026',
                  'user': {'idstr': '62', 'screen_name': '父层用户'},
                },
              ],
            };
          default:
            return {'ok': 0};
        }
      },
    );

    await tester.pumpWidget(wrapApp(PostDetailPage(
      initial: const WeiboPost(
        id: '100',
        author: '原帖作者',
        authorUid: '42',
        text: '原帖',
      ),
      api: api,
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.text('查看全部 6 条回复'));
    await tester.pumpAndSettle();
    expect(find.byType(SubCommentSheet), findsOneWidget);

    // 1. Standalone sub-comment must NOT offer 查看对话链.
    await tester.tap(find.text('独立子评论无强关联'));
    await tester.pumpAndSettle();
    expect(find.text('查看对话链'), findsNothing);
    Navigator.of(tester.element(find.byType(BottomSheet).last)).pop();
    await tester.pumpAndSettle();

    // 2. Strong-linked sub-comment offers 查看对话链 and opens filtered chain view.
    await tester.tap(find.textContaining('焦点子评论'));
    await tester.pumpAndSettle();
    expect(find.text('查看对话链'), findsOneWidget);
    await tester.tap(find.text('查看对话链'));
    await tester.pumpAndSettle();

    final chainView = find.byKey(const ValueKey('sub-comment-chain-703'));
    expect(chainView, findsOneWidget);
    expect(find.text('评论对话'), findsOneWidget);
    expect(find.text('独立子评论无强关联'), findsNothing);
    expect(
      find.descendant(of: chainView, matching: find.text('主评论700')),
      findsOneWidget,
    );
    expect(
        find.byKey(const ValueKey('missing-chain-node-702')), findsOneWidget);
    expect(find.text('原评论暂未加载'), findsOneWidget);
    expect(find.text('未加载父评论摘要'), findsOneWidget);
    expect(
      find.descendant(of: chainView, matching: find.text('直接下级子回复')),
      findsOneWidget,
    );

    // 3. Loading more context upgrades the missing ancestor summary to the real comment.
    final loadContext =
        find.byKey(const ValueKey('sub-comment-chain-load-more'));
    await tester.ensureVisible(loadContext);
    await tester.tap(loadContext);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('missing-chain-node-702')), findsNothing);
    expect(
      find.descendant(
        of: chainView,
        matching: find.text('补全加载出来的真实父评论'),
      ),
      findsOneWidget,
    );

    // 4. Back button restores the full flat sub-comment list.
    await tester.tap(find.byKey(const ValueKey('sub-comment-chain-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sub-comment-chain-703')), findsNothing);
    expect(find.text('独立子评论无强关联'), findsOneWidget);
  });

  testWidgets(
      'inline sub-comment menu opens SubCommentSheet directly in conversation chain view',
      (tester) async {
    final api = PostDetailApi(
      canReadDesktopMedia: () => true,
      getJson: (uri) async {
        switch (uri.path) {
          case '/statuses/show':
            return {
              'ok': 1,
              'data': {
                'idstr': '100',
                'text': '原帖',
                'user': {'idstr': '42', 'screen_name': '原帖作者'},
              },
            };
          case '/ajax/statuses/buildComments':
            if (uri.queryParameters['fetch_level'] == '0') {
              return {
                'ok': 1,
                'data': [
                  {
                    'idstr': '900',
                    'text': '小楼根评论',
                    'total_number': 2,
                    'user': {'idstr': '50', 'screen_name': '主评'},
                    'comments': [
                      {
                        'idstr': '901',
                        'text': '楼友第一条',
                        'user': {'idstr': '51', 'screen_name': '楼友甲'},
                      },
                      {
                        'idstr': '902',
                        'text': '精准回复楼友甲',
                        'user': {'idstr': '52', 'screen_name': '楼友乙'},
                        'reply_comment': {
                          'idstr': '901',
                          'text': '楼友第一条',
                          'user': {'idstr': '51', 'screen_name': '楼友甲'},
                        },
                      },
                    ],
                  },
                ],
                'max': 0,
              };
            }
            return {
              'ok': 1,
              'total_number': 2,
              'max_id': '0',
              'data': [
                {
                  'idstr': '901',
                  'text': '楼友第一条',
                  'user': {'idstr': '51', 'screen_name': '楼友甲'},
                },
                {
                  'idstr': '902',
                  'text': '精准回复楼友甲',
                  'user': {'idstr': '52', 'screen_name': '楼友乙'},
                  'reply_comment': {
                    'idstr': '901',
                    'text': '楼友第一条',
                    'user': {'idstr': '51', 'screen_name': '楼友甲'},
                  },
                },
              ],
            };
          default:
            return {'ok': 0};
        }
      },
    );

    await tester.pumpWidget(wrapApp(PostDetailPage(
      initial: const WeiboPost(
        id: '100',
        author: '原帖作者',
        authorUid: '42',
        text: '原帖',
      ),
      api: api,
    )));
    await tester.pumpAndSettle();

    // Tap inline preview row directly (count <= 2, fully previewed).
    await tester.tap(find.text('精准回复楼友甲'));
    await tester.pumpAndSettle();
    expect(find.text('查看对话链'), findsOneWidget);
    await tester.tap(find.text('查看对话链'));
    await tester.pumpAndSettle();

    expect(find.byType(SubCommentSheet), findsOneWidget);
    final chainView = find.byKey(const ValueKey('sub-comment-chain-902'));
    expect(chainView, findsOneWidget);
    expect(find.text('评论对话'), findsOneWidget);
    expect(
      find.descendant(of: chainView, matching: find.text('小楼根评论')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chainView, matching: find.text('楼友第一条')),
      findsOneWidget,
    );
  });
}
