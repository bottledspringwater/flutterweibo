import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/api/entry_parser.dart'
    show parseDetailEntries;
import 'package:flutterweibo/detail/comment_images.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/live_photo_indicator.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';

import 'support/cover_image_client.dart';

const mainComment = {
  'idstr': '2',
  'text': '主评论',
  'reply_count': 1,
  'user': {'screen_name': '评论作者'},
  'pic': {
    'url': 'https://example.invalid/preview.jpg',
    'large': {'url': 'https://example.invalid/large.jpg'},
  },
};
const child = {
  'idstr': '3',
  'text': '子回复',
  'user': {'screen_name': '回复作者'},
  'pic': {
    'url': 'https://example.invalid/child.jpg',
    'large': 'https://example.invalid/child-large.jpg',
  },
};

void main() {
  test('counted comment albums keep order and strip only rendered placeholders',
      () {
    final ids = List.generate(5, (i) => '00336wGHly1ikf8k96cr2j60xc3dq1k90$i');
    const short = 'http://t.cn/AX8yyM9V';
    const user = {'screen_name': '读者'};
    final album = {'url_title': '查看5张图片', 'short_url': short, 'pic_ids': ids};
    final root = parseDetailEntries([
      {
        'idstr': '100',
        'user': user,
        'text':
            '正文<a data-pids="${ids.join(',')}" href="https://wx2.sinaimg.cn/large/${ids.first}.jpg">查看5张图片</a>',
        'comments': [
          {
            'idstr': '101',
            'user': user,
            'text': '回复 查看 5 张图片',
            'url_struct': [album]
          },
          {
            'idstr': '102',
            'user': user,
            'text': '回复 $short',
            'url_struct': [album],
            'reply_comment': {
              'idstr': '101',
              'user': user,
              'text': '摘要 $short',
              'url_struct': [album]
            }
          },
        ],
      },
    ], DetailTab.comments)
        .single;
    expect(root.text, '正文');
    for (final entry in [root, ...root.replies]) {
      expect(entry.images.map((image) => image.picId), ids);
      expect(entry.webLinks, isEmpty);
      expect(entry.hasOwnPhotoText, isTrue);
    }
    expect(root.replies.map((reply) => reply.text), ['回复', '回复']);
    final target = root.replies.last.replyTarget!;
    expect(target.text, '摘要');
    expect(target.images, hasLength(5));
    expect(target.webLinks, isEmpty);
  });

  test(
      'comments and notifications expand metadata and shift subsequent anchors',
      () async {
    const row = {
      'idstr': '101',
      'user': {'idstr': '10', 'screen_name': '作者'},
      'text': 'http://t.cn/one <a href="https://example.org/second">第二条</a>',
      'url_struct': [
        {
          'short_url': 'https://t.cn/one',
          'long_url': 'https://example.org/first',
          'url_title': '第一条'
        }
      ],
    };
    final comment = parseDetailEntries([row], DetailTab.comments).single;
    expect(comment.text, '第一条 第二条');
    expect(comment.webLinks, {
      '0:3': 'https://example.org/first',
      '4:7': 'https://example.org/second'
    });
    final api = MessagesApi(
      getJson: (_) async => throw StateError('unexpected mobile request'),
      getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
          ? {'ok': 1, 'data': '10'}
          : {
              'ok': 1,
              'data': {
                'comments': [row]
              }
            },
    );
    final notification = (await api.fetch(MessageKind.comments, 1,
            commentCategory: CommentCategory.following))
        .items
        .single;
    expect(notification.text, comment.text);
    expect(notification.webLinks, comment.webLinks);
  });

  test('hotflow keeps only the real photo beside a video placeholder',
      () async {
    const pid = '006VRLVLgy1ijljg82m4bj31o0280hdv';
    const large = 'https://wx1.sinaimg.cn/large/$pid.jpg';
    for (final asset in ['&690', '.jpg', 'null&690', 'undefined.jpg']) {
      final row = {
        'idstr': '5371378941297573',
        'text': '查看图片',
        'user': {'screen_name': 'Author'},
        'pic_num': 1,
        'mix_media_ids': ['http://t.cn/AXHA0N44'],
        'pic': {
          'pid': pid,
          'url': 'https://wx1.sinaimg.cn/orj360/$pid.jpg',
          'large': {'url': large},
        },
        'pics': [
          {
            'pid': null,
            'url': 'https://ss1.sinaimg.cn/orj360/$asset',
            'size': 'orj360',
            'geo': false,
            'large': {
              'size': 'large',
              'url': 'https://ss1.sinaimg.cn/large/$asset',
              'geo': false,
            },
            'duration': 0,
            'type': 'video',
          },
        ],
      };
      final api = PostDetailApi(
          getJson: (_) async => {
                'ok': 1,
                'data': {
                  'data': [row]
                },
              });
      final page =
          await api.fetchEntries('5371378390009423', DetailTab.comments);
      for (final images in [
        parseCommentImages(row),
        page.entries.single.images
      ]) {
        expect(images, hasLength(1), reason: asset);
        expect(images.single.viewerUrl, large);
      }
    }
  });

  test('post comments strip inherited photos but retain explicit attachments',
      () async {
    const photo = 'https://wx1.sinaimg.cn/large/shared.jpg';
    const status = {
      'idstr': '1',
      'pics': [
        {'url': photo}
      ],
    };
    final api = PostDetailApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'data': [
                  for (final (id, text) in [
                    ('2', 'Comment'),
                    ('3', 'Comment 查看图片')
                  ])
                    {
                      'idstr': id,
                      'user': {'screen_name': 'Author'},
                      'text': text,
                      'status': status,
                      'pic': {'url': photo},
                    },
                ],
              },
            });
    final entries = (await api.fetchEntries('1', DetailTab.comments)).entries;
    expect(entries.first.images, isEmpty);
    expect(entries.first.text, 'Comment');
    expect(entries.last.images, hasLength(1));
    expect(entries.last.text, 'Comment');
    expect(entries.last.copyWith().withFolded(true).hasOwnPhotoText, isTrue);
  });

  for (final kind in [MessageKind.comments, MessageKind.reposts]) {
    test('$kind notifications keep images only on their owners', () async {
      const photo = 'https://wx1.sinaimg.cn/large/shared.jpg';
      const status = {
        'idstr': '1',
        'pics': [
          {'url': photo}
        ],
      };
      const reply = {
        'idstr': '2',
        'pic': {'url': photo},
        'user': {'screen_name': 'Parent'},
      };
      final api = MessagesApi(
        getJson: (_) async => throw StateError('unexpected mobile request'),
        getDesktopJson: (uri) async => uri.path == '/ajax/statuses/config'
            ? {'ok': 1, 'data': '10'}
            : {
                'ok': 1,
                'data': {
                  'comments': [
                    for (final (id, parent, own) in [
                      ('3', false, false),
                      ('4', true, false),
                      ('5', true, true),
                    ])
                      {
                        'idstr': id,
                        'text': own ? 'Comment 查看图片' : 'Comment',
                        'user': {'idstr': '20', 'screen_name': 'Author'},
                        'status': status,
                        if (parent) 'reply_comment': reply,
                        'pic': {'url': photo},
                      },
                  ],
                },
              },
      );
      final page = await api.fetch(kind, 1,
          commentCategory: CommentCategory.following,
          mentionCategory: MentionCategory.followingComments);
      final byId = {for (final item in page.items) item.targetEntryId: item};
      expect(byId['3']!.images, isEmpty);
      expect(byId['4']!.images, isEmpty);
      expect(byId['5']!.images, hasLength(1));
    });
  }

  test('replies default to desktop and keep the mobile fallback', () async {
    final requests = <Uri>[];
    var rejectDesktop = false;
    final api = PostDetailApi(getJson: (uri) async {
      requests.add(uri);
      if (uri.host == 'weibo.com') {
        return rejectDesktop
            ? {'ok': 0}
            : {
                'ok': 1,
                'data': [child],
              };
      }
      return {
        'ok': 1,
        'data': [mainComment],
      };
    });

    final desktop = await api.fetchReplies('2', authorUid: '42');
    expect(desktop.entries.single.images.single.fullUrl,
        'https://example.invalid/child-large.jpg');
    final desktopRequest = requests.single;
    expect(desktopRequest.path, '/ajax/statuses/buildComments');
    expect(desktopRequest.queryParameters['fetch_level'], '1');
    expect(desktopRequest.queryParameters['uid'], '42');

    requests.clear();
    rejectDesktop = true;
    final mobile = await api.fetchReplies('2', authorUid: '42');
    expect(requests.map((uri) => uri.path),
        ['/ajax/statuses/buildComments', '/comments/hotFlowChild']);
    expect(mobile.entries.single.id, '2');

    requests.clear();
    await api.fetchReplies('2');
    expect(requests.single.path, '/comments/hotFlowChild');
  });

  test('comment parser keeps preview and full URLs from mobile and desktop',
      () async {
    const id = '009999999y11111111111g11111111111';
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.host == 'weibo.com') {
        return {
          'ok': 1,
          'filter_group': [
            {'title': '按时间', 'param': 'flow=1'},
          ],
          'data': [
            {
              ...mainComment,
              'pic': null,
              'url_struct': [
                {
                  'pic_ids': [id, id, '../invalid']
                },
              ],
            },
          ],
        };
      }
      return {
        'ok': 1,
        'data': {
          'data': [mainComment],
        },
      };
    });
    final mobile =
        await api.fetchEntries('1', DetailTab.comments, order: DetailOrder.hot);
    final image = mobile.entries.single.images.single;
    expect(image.thumbnailUrl, 'https://example.invalid/preview.jpg');
    expect(image.fullUrl, 'https://example.invalid/large.jpg');

    final desktop = await api.fetchEntries('1', DetailTab.comments,
        order: DetailOrder.time, authorUid: '42');
    final desktopImage = desktop.entries.single.images.single;
    expect(desktopImage.thumbnailUrl, 'https://wx2.sinaimg.cn/orj360/$id.gif');
    expect(desktopImage.fullUrl, contains('/mw2000/$id.gif'));
  });

  testWidgets('opens comment photos from detail and shows photos in replies',
      (tester) async {
    final api = PostDetailApi(getJson: (uri) async {
      return switch (uri.path) {
        '/statuses/show' => {
            'ok': 1,
            'data': {'idstr': '1', 'text': '原帖'}
          },
        '/comments/hotFlowChild' => {
            'ok': 1,
            'data': [child]
          },
        _ => {
            'ok': 1,
            'data': {
              'data': [mainComment]
            },
          },
      };
    });
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: PostDetailPage(
        initial: const WeiboPost(id: '1', author: '作者', text: '原帖'),
        api: api,
      ),
    ));
    await tester.pumpAndSettle();
    final images = find.byType(CommentImages);
    expect(images, findsOneWidget);
    await tester.ensureVisible(images);
    await tester.tap(images);
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    Navigator.of(tester.element(find.byType(ImageViewer))).pop();
    await tester.pumpAndSettle();

    final verticalScroll = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    final expand = find.text('查看 1 条回复');
    await tester.scrollUntilVisible(expand, 160, scrollable: verticalScroll);
    await tester.tap(expand);
    await tester.pumpAndSettle();
    final collapse = find.text('收起回复');
    await tester.scrollUntilVisible(collapse, 160, scrollable: verticalScroll);
    expect(images, findsNWidgets(2));
    expect(find.byType(PostDetailPage), findsOneWidget);
  });

  testWidgets('inline reply photos keep their layout and URL across toggles',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    String url(String name) => 'https://wx1.sinaimg.cn/large/$name.jpg';
    Map<String, Object> comment(
            String id, String author, List<String> photos) =>
        {
          'idstr': id,
          'text': '$author正文',
          'user': {'screen_name': author},
          'pics': [
            for (final photo in photos) {'url': url(photo)}
          ],
        };
    final preview = comment('3', '第一条回复', ['a', 'preview']);
    final expanded = comment('3', '第一条回复', ['expanded', 'a']);
    final otherReply = comment('4', '第二条回复', ['other']);
    final thirdReply = comment('5', '第三条回复', []);
    final api = PostDetailApi(
        getJson: (uri) async => switch (uri.path) {
              '/statuses/show' => {
                  'ok': 1,
                  'data': {'idstr': '1', 'text': '原帖'},
                },
              '/comments/hotFlowChild' => {
                  'ok': 1,
                  'data': [otherReply, expanded, thirdReply],
                },
              _ => {
                  'ok': 1,
                  'data': {
                    'data': [
                      {
                        ...comment('2', '主评论', ['parent']),
                        'reply_count': 3,
                        'comments': [preview, otherReply],
                      },
                    ],
                  },
                },
            });
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: PostDetailPage(
        initial: const WeiboPost(id: '1', author: '作者', text: '原帖'),
        api: api,
      ),
    ));
    await tester.pumpAndSettle();

    Map<String, State<CachedImage>> checkExpandedPhotos() {
      final expected = [
        ('2', '主评论', ['parent'], 54.0),
        ('3', '第一条回复', ['expanded', 'a'], 44.0),
        ('4', '第二条回复', ['other'], 44.0),
      ];
      expect(find.byType(CommentImages), findsNWidgets(expected.length));
      final states = <String, State<CachedImage>>{};
      for (final (id, author, photos, expectedSize) in expected) {
        final group = find.byWidgetPredicate(
          (widget) => widget is CommentImages && widget.key == ValueKey(id),
        );
        final authorTopLeft = tester.getTopLeft(find.text(author));
        final groupRect = tester.getRect(group);
        expect(groupRect.left, greaterThan(authorTopLeft.dx));
        expect(groupRect.top, closeTo(authorTopLeft.dy, 1.0));
        expect(groupRect.width, closeTo(expectedSize, 0.01));
        expect(groupRect.height, closeTo(expectedSize, 0.01));
        final tile =
            find.descendant(of: group, matching: find.byType(CachedImage));
        expect(tile, findsOneWidget);
        expect(tester.widget<CachedImage>(tile).url, url(photos.first));
        final rect = tester.getRect(tile);
        expect(rect.right, lessThanOrEqualTo(320));
        expect(rect.width, closeTo(rect.height, 0.01));
        if (photos.length > 1) {
          expect(
            find.descendant(
              of: group,
              matching: find.text('+${photos.length - 1}'),
            ),
            findsOneWidget,
          );
        }
        states[photos.first] = tester.state<State<CachedImage>>(tile);
      }
      expect(tester.takeException(), isNull);
      return states;
    }

    // Collapsed preview shows compact image chips instead of inline thumbnails.
    expect(find.byType(CommentImages), findsOneWidget);
    expect(find.text('查看图片 (2)'), findsOneWidget);
    expect(find.text('查看图片'), findsOneWidget);
    final expand = find.text('查看 3 条回复');
    final collapse = find.text('收起回复');

    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    final firstExpanded = checkExpandedPhotos();

    await tester.ensureVisible(collapse);
    await tester.pumpAndSettle();
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(find.byType(CommentImages), findsOneWidget);
    expect(find.text('查看图片 (2)'), findsOneWidget);

    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    final secondExpanded = checkExpandedPhotos();
    expect(secondExpanded['parent'], same(firstExpanded['parent']),
        reason: 'parent keeps its mounted CachedImage across collapse/expand');
    for (final photo in ['other', 'expanded']) {
      expect(secondExpanded[photo], isNotNull, reason: photo);
    }
  });

  group('comment photo parsing', () {
    const pid = '006abcDEgy1hxyz1234567890abcdefg';

    test('mobile pic upgrades http to https and keeps large for the viewer',
        () {
      final images = parseCommentImages({
        'pic': {
          'pid': pid,
          'url': 'http://wx1.sinaimg.cn/orj360/$pid.jpg',
          'large': {'url': 'http://wx1.sinaimg.cn/large/$pid.jpg'},
        },
      });
      expect(images, hasLength(1));
      expect(
          images.single.thumbnailUrl, 'https://wx1.sinaimg.cn/orj360/$pid.jpg');
      expect(images.single.viewerUrl, 'https://wx1.sinaimg.cn/large/$pid.jpg');
      expect(images.single.fullUrl, 'https://wx1.sinaimg.cn/large/$pid.jpg');
    });

    test('preview-only pic opens the large variant, not the thumbnail', () {
      final image = parseCommentImages({
        'pic': {'url': '//wx3.sinaimg.cn/orj360/$pid.jpg'},
      }).single;
      expect(image.thumbnailUrl, 'https://wx3.sinaimg.cn/orj360/$pid.jpg');
      expect(image.viewerUrl, 'https://wx3.sinaimg.cn/large/$pid.jpg');
      expect(image.fullUrl, 'https://wx3.sinaimg.cn/large/$pid.jpg');
    });

    test('pid-only mobile pic and pics fall back to generated sinaimg URLs',
        () {
      for (final row in [
        {
          'pic': {'pid': pid}
        },
        {
          'pics': [
            {'pid': pid}
          ]
        },
      ]) {
        final image = parseCommentImages(row).single;
        expect(image.thumbnailUrl,
            matches(r'^https://w[wx]\d\.sinaimg\.cn/orj360/'));
        expect(image.viewerUrl, contains('/large/$pid.jpg'));
      }
    });

    test('desktop pic_ids + pic_infos use the provided sizes', () {
      final image = parseCommentImages({
        'pic_ids': [pid],
        'pic_infos': {
          pid: {
            'bmiddle': {'url': 'http://wx2.sinaimg.cn/bmiddle/$pid.jpg'},
            'large': {
              'url': 'http://wx2.sinaimg.cn/large/$pid.jpg',
              'width': 800,
              'height': 600,
            },
          },
        },
      }).single;
      expect(image.thumbnailUrl, 'https://wx2.sinaimg.cn/bmiddle/$pid.jpg');
      expect(image.viewerUrl, 'https://wx2.sinaimg.cn/large/$pid.jpg');
      expect(image.width, 800);
      expect(image.picId, pid);
    });

    test('pic_infos without pic_ids and url_struct entity infos are read', () {
      final infos = {
        pid: {
          'thumbnail': {'url': 'http://wx4.sinaimg.cn/thumbnail/$pid.jpg'},
          'large': {'url': 'http://wx4.sinaimg.cn/large/$pid.jpg'},
        },
      };
      for (final row in [
        {'pic_infos': infos},
        {
          'url_struct': [
            {
              'url_title': '评论配图',
              'pic_ids': [pid],
              'pic_infos': infos
            },
          ],
        },
      ]) {
        final images = parseCommentImages(row);
        expect(images, hasLength(1));
        expect(images.single.thumbnailUrl,
            'https://wx4.sinaimg.cn/thumbnail/$pid.jpg');
        expect(
            images.single.viewerUrl, 'https://wx4.sinaimg.cn/large/$pid.jpg');
      }
    });

    test('url_struct pid-only is generated once', () {
      final images = parseCommentImages({
        'pic_ids': [pid],
        'url_struct': [
          {
            'url_title': '评论配图',
            'pic_ids': [pid]
          },
        ],
      });
      expect(images, hasLength(1));
      expect(images.single.viewerUrl, contains('/large/$pid.jpg'));
    });

    test('inline 评论配图 / 查看图片 image links become photos', () {
      final fromAnchor = parseCommentImages({
        'text':
            '好看<a href="http://wx1.sinaimg.cn/large/$pid.jpg"><span class="surl-text">查看图片</span></a>',
      });
      expect(
          fromAnchor.single.viewerUrl, 'https://wx1.sinaimg.cn/large/$pid.jpg');
      final fromEntity = parseCommentImages({
        'url_struct': [
          {
            'url_title': '评论配图',
            'short_url': 'http://t.cn/abc',
            'long_url': 'http://wx1.sinaimg.cn/large/$pid.jpg',
          },
        ],
      });
      expect(
          fromEntity.single.viewerUrl, 'https://wx1.sinaimg.cn/large/$pid.jpg');
      expect(
          parseCommentImages({
            'text': '<a href="https://example.com/a">查看图片</a>',
          }),
          isEmpty);
    });

    test('comment image labels cannot turn indirect URLs into photo tiles', () {
      const urls = [
        'https://t.cn/redirect',
        'https://weibo.com/comment/image.jpg',
        'https://wx1.sinaimg.cn.example.com/large/photo.jpg',
        'https://wx1.sinaimg.cn/view?image=photo.jpg',
        'https://h5.sinaimg.cn/m/emoticon/icon.png',
        'https://weibo.com/view?pid=006abcDEgy1hxyz1234567890abcdefg',
      ];
      for (final url in urls) {
        expect(
          parseCommentImages({
            'text': '<a href="$url">评论配图</a>'
                '<a href="#" data-url="$url">查看图片</a>',
            'url_struct': [
              {'url_title': '评论配图', 'long_url': url},
            ],
          }),
          isEmpty,
          reason: url,
        );
      }
    });

    test('non-photo url_struct entities never leak photos onto text replies',
        () {
      expect(
        parseCommentImages({
          'text': '回复@某人:好长的狗',
          'url_struct': [
            {
              'url_title': '查看微博',
              'object_type': 'webpage',
              'pic_ids': [pid],
              'pic': {'url': 'https://wx1.sinaimg.cn/orj360/$pid.jpg'},
            },
            {
              'url_title': '@某人',
              'pic': {'url': 'https://wx1.sinaimg.cn/orj360/$pid.jpg'},
            },
          ],
        }),
        isEmpty,
      );
    });

    test('sub-comment Hot keeps server order and Time requests newest first',
        () async {
      final requests = <Uri>[];
      final api = PostDetailApi(
        canReadDesktopMedia: () => true,
        getJson: (uri) async {
          requests.add(uri);
          expect(uri.host, 'weibo.com');
          expect(uri.path, '/ajax/statuses/buildComments');
          expect(uri.queryParameters['fetch_level'], '1');
          expect(uri.queryParameters['is_mix'], '1');
          return {
            'ok': 1,
            'data': [
              {
                'idstr': '200',
                'created_at': 'Mon Nov 23 20:43:00 +0800 2026',
                'text': '先发回复',
                'user': {'screen_name': '甲'},
              },
              {
                'idstr': '100',
                'created_at': 'Mon Nov 23 20:49:00 +0800 2026',
                'text': '后发回复',
                'user': {'screen_name': '乙'},
              },
              {
                'idstr': '300',
                'created_at': 'Mon Nov 23 20:45:00 +0800 2026',
                'text': '中间回复',
                'user': {'screen_name': '丙'},
              },
            ],
            'max_id': 'next',
          };
        },
      );
      final hot = await api.fetchReplies('999', authorUid: '42');
      expect(hot.entries.map((e) => e.id), ['200', '100', '300']);
      final time = await api.fetchReplies('999',
          authorUid: '42', order: DetailOrder.time);
      expect(time.entries.map((e) => e.id), ['100', '300', '200']);
      final repeated = await api.fetchReplies('999',
          authorUid: '42', order: DetailOrder.time, cursor: time.cursor);
      expect(
          requests.map((uri) => uri.queryParameters['flow']), ['0', '1', '1']);
      expect(requests.last.queryParameters['max_id'], 'next');
      expect(repeated.hasMore, isFalse);
    });
  });

  test('comment text drops the photo placeholder but keeps mentions', () async {
    const pid = '006abcDEgy1hxyz1234567890abcdefg';
    final api = PostDetailApi(getJson: (uri) async {
      return {
        'ok': 1,
        'data': {
          'data': [
            {
              'idstr': '9',
              'text':
                  '回复<a href="/n/张三">@张三</a>:好看<a href="http://t.cn/abc"><span class="surl-text">评论配图</span></a> 再看<a href="/n/李四">@李四</a>',
              'user': {'screen_name': '甲'},
              'pic': {'pid': pid},
            },
            {
              'idstr': '10',
              'text':
                  '没有图<a href="http://t.cn/abd"><span class="surl-text">查看图片</span></a>',
              'user': {'screen_name': '乙'},
            },
          ],
        },
      };
    });
    final entries = (await api.fetchEntries('1', DetailTab.comments,
            order: DetailOrder.hot))
        .entries;
    expect(entries[0].images, hasLength(1));
    expect(entries[0].text, '回复@张三:好看 再看@李四');
    expect(entries[0].mentionLinks.values.map((v) => v.split('\n').first),
        containsAll(['@张三', '@李四']));
    // Without a resolvable photo the placeholder stays visible.
    expect(entries[1].images, isEmpty);
    expect(entries[1].text, contains('查看图片'));
  });

  testWidgets('CommentImages renders CachedImage and opens the full URL',
      (tester) async {
    const image = PostImage(
      thumbnailUrl: 'https://wx1.sinaimg.cn/orj360/a.jpg',
      viewerUrl: 'https://wx1.sinaimg.cn/large/a.jpg',
      fullUrl: 'https://wx1.sinaimg.cn/large/a.jpg',
    );
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CommentImages(images: [image])),
    ));
    final cached = tester.widget<CachedImage>(find.byType(CachedImage));
    expect(cached.url, image.thumbnailUrl);
    expect(Uri.parse(cached.url).scheme, 'https');
    await tester.tap(find.byType(CommentImages));
    await tester.pumpAndSettle();
    final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
    expect(
        viewer.images.single.viewerUrl, 'https://wx1.sinaimg.cn/large/a.jpg');
    expect(viewer.initialIndex, 0);
  });

  group('multi-image comment parsing and rendering', () {
    test(
        'parses all 5 images with 30-31 char modern y PIDs without ss fallback',
        () {
      const pids = [
        '006abcDEly1hxyz123456j20b40b4ab', // 31 chars ending in hex (previously ss*.sinaimg.cn 404)
        '006abcDEly1hxyz123456j20b40b4zz', // 31 chars non-hex (previously dropped!)
        '006abcDEly1hxyz123456j20b40b4n0', // 31 chars non-hex (previously dropped!)
        '006abcDEly1hxyz12345j2050050t6', // 30 chars non-hex (previously dropped!)
        '006abcDEly1hxyz123456j30u0140n0o', // 32 chars
      ];
      final images = parseCommentImages({
        'url_struct': [
          {'url_title': '评论配图', 'pic_ids': pids},
        ],
      });
      expect(images, hasLength(5));
      for (var i = 0; i < pids.length; i++) {
        expect(images[i].picId, pids[i]);
        expect(
            images[i].thumbnailUrl,
            matches(r'^https://wx[1-4]\.sinaimg\.cn/orj360/' +
                pids[i] +
                r'\.jpg$'));
        expect(
            images[i].viewerUrl,
            matches(
                r'^https://wx[1-4]\.sinaimg\.cn/large/' + pids[i] + r'\.jpg$'));
        expect(images[i].thumbnailUrl, isNot(contains('ss')));
      }
    });

    test('mix_media_info + pics + partial url_struct pic_ids keep all 5 images',
        () {
      final fromMixAndPics = parseCommentImages({
        'mix_media_info': {
          'items': [
            {
              'type': 'pic',
              'data': {
                'pic_id': 'pid1',
                'bmiddle': {'url': 'https://wx1.sinaimg.cn/bmiddle/pid1.jpg'},
                'large': {'url': 'https://wx1.sinaimg.cn/large/pid1.jpg'},
              },
            },
            {
              'type': 'pic',
              'data': {
                'pic_id': 'pid2',
                'bmiddle': {'url': 'https://wx1.sinaimg.cn/bmiddle/pid2.jpg'},
                'large': {'url': 'https://wx1.sinaimg.cn/large/pid2.jpg'},
              },
            },
          ],
        },
        'pics': [
          for (var i = 1; i <= 5; i++)
            {
              'pid': 'pid$i',
              'url': 'https://wx1.sinaimg.cn/orj360/pid$i.jpg',
              'large': {'url': 'https://wx1.sinaimg.cn/large/pid$i.jpg'},
            },
        ],
      });
      expect(fromMixAndPics, hasLength(5));
      expect(fromMixAndPics.map((img) => img.picId),
          ['pid1', 'pid2', 'pid3', 'pid4', 'pid5']);

      final fromUrlStruct = parseCommentImages({
        'url_struct': [
          {
            'url_title': '评论配图',
            'pic_ids': ['u1', 'u2'],
            'pic_infos': {
              'u1': {
                'orj360': {'url': 'https://wx1.sinaimg.cn/orj360/u1.jpg'},
                'largest': {'url': 'https://wx1.sinaimg.cn/large/u1.jpg'}
              },
              'u2': {
                'bmiddle': {'url': 'https://wx1.sinaimg.cn/bmiddle/u2.jpg'},
                'large': {'url': 'https://wx1.sinaimg.cn/large/u2.jpg'}
              },
              'u3': {
                'pic_small': {'url': 'https://wx2.sinaimg.cn/orj360/u3.jpg'},
                'pic_big': {'url': 'https://wx2.sinaimg.cn/large/u3.jpg'}
              },
              'u4': {
                'thumbnail': 'https://wx3.sinaimg.cn/thumbnail/u4.jpg',
                'original': 'https://wx3.sinaimg.cn/original/u4.jpg'
              },
              'u5': {'url': 'https://wx4.sinaimg.cn/orj360/u5.jpg'},
            },
          },
        ],
      });
      expect(fromUrlStruct, hasLength(5));
      expect(fromUrlStruct[0].fullUrl, 'https://wx1.sinaimg.cn/large/u1.jpg');
      expect(fromUrlStruct[2].viewerUrl, 'https://wx2.sinaimg.cn/large/u3.jpg');
      expect(
          fromUrlStruct[3].fullUrl, 'https://wx3.sinaimg.cn/original/u4.jpg');
      expect(fromUrlStruct[4].viewerUrl, 'https://wx4.sinaimg.cn/large/u5.jpg');
    });

    test(
        'flat pic_infos single-image map parses once without fake variant pids',
        () {
      const pid = '006abcDEly1hxyz123456j30u0140n0o';
      final images = parseCommentImages({
        'pic_infos': {
          'pic_id': pid,
          'thumbnail': {'url': 'https://wx4.sinaimg.cn/thumbnail/$pid.jpg'},
          'bmiddle': {'url': 'https://wx4.sinaimg.cn/bmiddle/$pid.jpg'},
          'largest': {
            'url': 'https://wx4.sinaimg.cn/large/$pid.jpg',
            'width': 1080,
            'height': 1080,
          },
        },
      });
      expect(images, hasLength(1));
      expect(images.single.picId, pid);
      expect(images.single.thumbnailUrl,
          'https://wx4.sinaimg.cn/bmiddle/$pid.jpg');
      expect(images.single.fullUrl, 'https://wx4.sinaimg.cn/large/$pid.jpg');
      expect(images.single.width, 1080);
    });

    testWidgets(
        'renders all 5 comment images and tapping any opens ImageViewer with all 5',
        (tester) async {
      final fiveImages = [
        for (var i = 1; i <= 5; i++)
          PostImage(
            picId: 'p$i',
            thumbnailUrl: 'https://wx1.sinaimg.cn/orj360/p$i.jpg',
            viewerUrl: 'https://wx1.sinaimg.cn/large/p$i.jpg',
            fullUrl: 'https://wx1.sinaimg.cn/mw2000/p$i.jpg',
          ),
      ];
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: const [Locale('zh'), Locale('en')],
        home: Scaffold(body: CommentImages(images: fiveImages)),
      ));
      expect(find.byType(CachedImage), findsOneWidget);
      final tile = find.byType(CachedImage);
      expect(tester.widget<CachedImage>(tile).url,
          fiveImages.first.thumbnailUrl);
      expect(find.text('+4'), findsOneWidget);
      expect(tester.getSize(find.byType(CommentImages)), const Size(54, 54));
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
      expect(viewer.images, hasLength(5));
      expect(viewer.initialIndex, 0);
      expect(find.text('1 / 5'), findsOneWidget);
    });
  });

  group('CachedImage and ImageViewer retry reload', () {
    final validPng = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAADklEQVR4nGP4DwYMEAoAU7oL9ZisIGcAAAAASUVORK5CYII=');

    Future<void> waitFor(
      WidgetTester tester,
      bool Function() predicate,
    ) async {
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump();
        if (predicate()) return;
      }
    }

    testWidgets(
        'tapping ImageViewer retry genuinely re-fetches failed sinaimg with Referer and succeeds',
        (tester) async {
      const url = 'https://wx1.sinaimg.cn/large/retry-first.jpg';
      final client = CoverImageClient()..failures.add(url);
      debugNetworkImageHttpClientProvider = () => client;
      addTearDown(() async {
        debugNetworkImageHttpClientProvider = null;
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      });

      try {
        await tester.pumpWidget(const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: [Locale('zh'), Locale('en')],
          home: ImageViewer(
            images: [
              PostImage(
                thumbnailUrl: 'https://wx1.sinaimg.cn/orj360/retry-first.jpg',
                viewerUrl: url,
                fullUrl: url,
              ),
            ],
            initialIndex: 0,
          ),
        ));

        final retryButton = find.text('图片加载失败，轻点重试');
        await waitFor(tester, () => retryButton.evaluate().isNotEmpty);
        expect(retryButton, findsOneWidget);
        expect(client.requests, hasLength(1));
        expect(client.requestHeaders.first.headers['referer'],
            'https://m.weibo.cn/');

        // Allow the retry request to succeed and tap the reload button.
        client.failures.remove(url);
        await tester.tap(retryButton);
        final decoded = find.byWidgetPredicate(
            (widget) => widget is RawImage && widget.image != null);
        await waitFor(tester, () => decoded.evaluate().isNotEmpty);
        expect(client.requests, hasLength(2));
        expect(decoded, findsOneWidget);
        expect(retryButton, findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugNetworkImageHttpClientProvider = null;
      }
    });

    testWidgets(
        'tapping ImageViewer retry with ReadingStore clears failed live cache and re-fetches via MediaCache',
        timeout: const Timeout(Duration(seconds: 15)), (tester) async {
      const url = 'https://wx2.sinaimg.cn/large/retry-store.jpg';
      final directory =
          Directory.systemTemp.createTempSync('comment-img-retry-');
      var mediaAttempts = 0;
      var failMedia = true;
      final store = ReadingStore(
        directory: () async => directory,
        mediaFetch: (uri) async {
          mediaAttempts++;
          if (failMedia) {
            throw const HttpException('Simulated transient 403');
          }
          return MediaResponse(
            bytes: Stream.value(validPng),
            contentType: 'image/png',
          );
        },
      )..owner.value = '1';
      await tester.runAsync(() => store.initializeStorage());
      final client = CoverImageClient()..failures.add(url);
      debugNetworkImageHttpClientProvider = () => client;
      addTearDown(() async {
        debugNetworkImageHttpClientProvider = null;
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        store.dispose();
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });

      try {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: const [Locale('zh'), Locale('en')],
          home: ReadingScope(
            store: store,
            child: const ImageViewer(
              images: [
                PostImage(
                  thumbnailUrl: 'https://wx2.sinaimg.cn/orj360/retry-store.jpg',
                  viewerUrl: url,
                  fullUrl: url,
                ),
              ],
              initialIndex: 0,
            ),
          ),
        ));

        final retryButton = find.text('图片加载失败，轻点重试');
        await waitFor(tester, () => retryButton.evaluate().isNotEmpty);
        expect(retryButton, findsOneWidget);
        expect(mediaAttempts, 1);

        // Now let MediaCache succeed and tap retry.
        failMedia = false;
        await tester.tap(retryButton);
        final decoded = find.byWidgetPredicate(
            (widget) => widget is RawImage && widget.image != null);
        await waitFor(tester, () => decoded.evaluate().isNotEmpty);
        expect(mediaAttempts, 2);
        expect(decoded, findsOneWidget);
        expect(retryButton, findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugNetworkImageHttpClientProvider = null;
      }
    });

    testWidgets(
        'CachedImage retryGeneration busts failed ImageCache and corrupt disk file',
        timeout: const Timeout(Duration(seconds: 15)), (tester) async {
      const url = 'https://wx3.sinaimg.cn/large/retry-direct.jpg';
      final client = CoverImageClient()..failures.add(url);
      debugNetworkImageHttpClientProvider = () => client;
      addTearDown(() async {
        debugNetworkImageHttpClientProvider = null;
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      });

      try {
        var retryGen = 0;
        late StateSetter update;
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return CachedImage(
                  url,
                  retryGeneration: retryGen,
                  errorBuilder: (_, __, ___) => TextButton(
                    onPressed: () => update(() => retryGen++),
                    child: const Text('Reload'),
                  ),
                );
              },
            ),
          ),
        ));

        final reload = find.text('Reload');
        await waitFor(tester, () => reload.evaluate().isNotEmpty);
        expect(reload, findsOneWidget);
        expect(client.requests, hasLength(1));
        expect(client.requestHeaders.first.headers['referer'],
            'https://m.weibo.cn/');

        client.failures.remove(url);
        await tester.tap(reload);
        final decoded = find.byWidgetPredicate(
            (widget) => widget is RawImage && widget.image != null);
        await waitFor(tester, () => decoded.evaluate().isNotEmpty);
        expect(client.requests, hasLength(2));
        expect(decoded, findsOneWidget);
        expect(reload, findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugNetworkImageHttpClientProvider = null;
      }
    });

    testWidgets(
        'CachedImage falls back to network on OfflineStorageFull while keeping HttpException error-only',
        timeout: const Timeout(Duration(seconds: 15)), (tester) async {
      const fullUrl = 'https://wx3.sinaimg.cn/large/disk-full-fallback.jpg';
      const httpFailUrl = 'https://wx4.sinaimg.cn/large/remote-http-fail.jpg';
      final directory = Directory.systemTemp.createTempSync('cached-image-fb-');
      final store = ReadingStore(
        directory: () async => directory,
        mediaFetch: (uri) async {
          if (uri.toString() == fullUrl) {
            throw const OfflineStorageFull();
          }
          throw const HttpException('404 Not Found');
        },
      )..owner.value = '1';
      await tester.runAsync(() => store.initializeStorage());
      final client = CoverImageClient();
      debugNetworkImageHttpClientProvider = () => client;
      addTearDown(() async {
        debugNetworkImageHttpClientProvider = null;
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        store.dispose();
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });

      try {
        await tester.pumpWidget(MaterialApp(
          home: ReadingScope(
            store: store,
            child: Scaffold(
              body: Column(
                children: [
                  const CachedImage(fullUrl, width: 40, height: 40),
                  CachedImage(
                    httpFailUrl,
                    width: 40,
                    height: 40,
                    errorBuilder: (_, __, ___) => const Text('HTTP failed'),
                  ),
                ],
              ),
            ),
          ),
        ));

        final decoded = find.byWidgetPredicate(
            (widget) => widget is RawImage && widget.image != null);
        final errorLabel = find.text('HTTP failed');
        await waitFor(
            tester,
            () =>
                decoded.evaluate().isNotEmpty &&
                errorLabel.evaluate().isNotEmpty);
        expect(client.requests.map((u) => u.toString()), contains(fullUrl));
        expect(client.requests.map((u) => u.toString()),
            isNot(contains(httpFailUrl)));
        expect(errorLabel, findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        debugNetworkImageHttpClientProvider = null;
      }
    });
  });

  group('preview sub-comment image leak prevention', () {
    const p1 = '006abcDEly1hxyz123456j30u0140001';
    const p2 = '006abcDEly1hxyz123456j30u0140002';
    const p3 = '006abcDEly1hxyz123456j30u0140003';
    const dogPid = '006abcDEly1hxyz123456j30u0140dog';
    const ownPid = '006abcDEly1hxyz123456j30u0140own';

    Map<String, dynamic> infoFor(String pid) => {
          'bmiddle': {'url': 'https://wx1.sinaimg.cn/bmiddle/$pid.jpg'},
          'large': {'url': 'https://wx1.sinaimg.cn/large/$pid.jpg'},
        };

    test(
        'direct text-only preview reply never inherits parent multi-image attachments across payload shapes',
        () async {
      final leakedShapes = <String, Map<String, dynamic>>{
        'url_struct': {
          'url_struct': [
            {
              'url_title': '评论配图',
              'pic_ids': [p1, p2, p3],
              'pic_infos': {p1: infoFor(p1), p2: infoFor(p2), p3: infoFor(p3)},
            },
          ],
        },
        'pic_ids_and_infos': {
          'pic_ids': [p1, p2, p3],
          'pic_infos': {p1: infoFor(p1), p2: infoFor(p2), p3: infoFor(p3)},
        },
        'pics': {
          'pics': [
            for (final pid in [p1, p2, p3])
              {'pid': pid, 'url': 'https://wx1.sinaimg.cn/orj360/$pid.jpg'},
          ],
        },
      };

      for (final entry in leakedShapes.entries) {
        final api = PostDetailApi(
          canReadDesktopMedia: () => true,
          getJson: (uri) async {
            if (uri.path == '/ajax/statuses/buildComments') {
              return {
                'ok': 1,
                'data': [
                  {
                    'idstr': '100',
                    'created_at': 'Mon Dec 07 13:01:00 +0800 2026',
                    'text': 'gemini也太厉害了 这段话可以作为ai图灵测试',
                    'user': {'idstr': '10', 'screen_name': '北极煎饼摊'},
                    'total_number': 3,
                    'pic_ids': [p1, p2, p3],
                    'pic_infos': {
                      p1: infoFor(p1),
                      p2: infoFor(p2),
                      p3: infoFor(p3),
                    },
                    'comments': [
                      {
                        'idstr': '101',
                        'created_at': 'Mon Dec 07 13:11:00 +0800 2026',
                        'text': '问问Gemini',
                        'user': {'idstr': '11', 'screen_name': '测试用户'},
                        ...entry.value,
                      },
                      {
                        'idstr': '102',
                        'created_at': 'Mon Dec 07 15:17:00 +0800 2026',
                        'text': '回复@测试用户:只有gemini看懂了 能连通谷歌地图还是太op了',
                        'user': {'idstr': '10', 'screen_name': '北极煎饼摊'},
                      },
                    ],
                  },
                ],
              };
            }
            return {'ok': 1, 'data': {}};
          },
        );

        final result = await api.fetchEntries(
          '900',
          DetailTab.comments,
          order: DetailOrder.hot,
          authorUid: '1',
        );
        final parent = result.entries.single;
        expect(parent.images, hasLength(3), reason: entry.key);
        expect(parent.replies, hasLength(2), reason: entry.key);
        expect(parent.replies[0].author, '测试用户', reason: entry.key);
        expect(parent.replies[0].images, isEmpty, reason: entry.key);
        expect(parent.replies[1].author, '北极煎饼摊', reason: entry.key);
        expect(parent.replies[1].images, isEmpty, reason: entry.key);
      }
    });

    test(
        'text-only reply-to-sibling strips leaked sibling photo in both raw JSON orders',
        () async {
      final kaede = {
        'idstr': '201',
        'created_at': 'Sun Nov 23 20:43:00 +0800 2026',
        'text': '车座子狙击你',
        'user': {'idstr': '21', 'screen_name': 'KAEDE_AetherLurk'},
        'pics': [
          {'pid': dogPid, 'url': 'https://wx1.sinaimg.cn/orj360/$dogPid.jpg'},
        ],
      };
      final textReply = {
        'idstr': '202',
        'created_at': 'Sun Nov 23 20:49:00 +0800 2026',
        'text': '回复@KAEDE_AetherLurk:好长的bokki',
        'user': {'idstr': '20', 'screen_name': '御纺Lem'},
        'url_struct': [
          {
            'url_title': '评论配图',
            'pic_ids': [dogPid]
          },
        ],
      };

      for (final orderedRows in [
        [kaede, textReply],
        [textReply, kaede],
      ]) {
        final api = PostDetailApi(
          canReadDesktopMedia: () => true,
          getJson: (uri) async => {
            'ok': 1,
            'data': [
              {
                'idstr': '200',
                'created_at': 'Sun Nov 23 20:41:00 +0800 2026',
                'text': '可爱捏',
                'user': {'idstr': '20', 'screen_name': '御纺Lem'},
                'total_number': 2,
                'comments': orderedRows,
              },
            ],
          },
        );
        final parent = (await api.fetchEntries(
          '901',
          DetailTab.comments,
          order: DetailOrder.hot,
          authorUid: '1',
        ))
            .entries
            .single;
        final imageReply =
            parent.replies.firstWhere((r) => r.author == 'KAEDE_AetherLurk');
        final plainReply =
            parent.replies.firstWhere((r) => r.author == '御纺Lem');
        expect(imageReply.images.single.picId, dogPid);
        expect(plainReply.images, isEmpty);
      }
    });

    test(
        'strips leaked reply_comment photo, unreferenced short_url entity, and explicit empty pic_ids',
        () async {
      final api = PostDetailApi(
        canReadDesktopMedia: () => true,
        getJson: (uri) async => {
          'ok': 1,
          'data': [
            {
              'idstr': '300',
              'created_at': 'Mon Dec 07 10:00:00 +0800 2026',
              'text': '主评论',
              'user': {'idstr': '30', 'screen_name': '楼主'},
              'total_number': 2,
              'comments': [
                {
                  'idstr': '301',
                  'created_at': 'Mon Dec 07 10:01:00 +0800 2026',
                  'text': '纯文字引用回复',
                  'user': {'idstr': '31', 'screen_name': '路人甲'},
                  'reply_comment': {
                    'idstr': '299',
                    'user': {'idstr': '32', 'screen_name': '前一条'},
                    'pic_ids': [dogPid],
                    'pic_infos': {dogPid: infoFor(dogPid)},
                  },
                  'pic_ids': [dogPid],
                  'pic_infos': {dogPid: infoFor(dogPid)},
                },
                {
                  'idstr': '302',
                  'created_at': 'Mon Dec 07 10:02:00 +0800 2026',
                  'text': '正文里没有这个短链',
                  'user': {'idstr': '33', 'screen_name': '路人乙'},
                  'url_struct': [
                    {
                      'url_title': '评论配图',
                      'short_url': 'https://t.cn/unreferenced123',
                      'pic_ids': [p1],
                    },
                  ],
                },
              ],
            },
          ],
        },
      );
      final parent = (await api.fetchEntries(
        '902',
        DetailTab.comments,
        order: DetailOrder.hot,
        authorUid: '1',
      ))
          .entries
          .single;
      expect(parent.replies[0].images, isEmpty);
      expect(parent.replies[1].images, isEmpty);

      expect(
        parseCommentImages({
          'pic_ids': <String>[],
          'pic_infos': {p1: infoFor(p1)},
        }),
        isEmpty,
      );
    });

    test('preserves genuine sub-comment images and data-pid anchor images',
        () async {
      final api = PostDetailApi(
        canReadDesktopMedia: () => true,
        getJson: (uri) async => {
          'ok': 1,
          'data': [
            {
              'idstr': '400',
              'created_at': 'Mon Dec 07 10:00:00 +0800 2026',
              'text': '主评论三图',
              'user': {'idstr': '40', 'screen_name': '楼主'},
              'pic_ids': [p1],
              'pic_infos': {p1: infoFor(p1)},
              'total_number': 2,
              'comments': [
                {
                  'idstr': '401',
                  'created_at': 'Mon Dec 07 10:01:00 +0800 2026',
                  'text': '我发自己的新图',
                  'user': {'idstr': '41', 'screen_name': '朋友甲'},
                  'pic_ids': [ownPid],
                  'pic_infos': {ownPid: infoFor(ownPid)},
                },
                {
                  'idstr': '402',
                  'created_at': 'Mon Dec 07 10:02:00 +0800 2026',
                  'text': '我确实也发了这张<a data-pid="$p1">评论配图</a>',
                  'user': {'idstr': '42', 'screen_name': '朋友乙'},
                  'pic_infos': {p1: infoFor(p1)},
                },
              ],
            },
          ],
        },
      );
      final parent = (await api.fetchEntries(
        '903',
        DetailTab.comments,
        order: DetailOrder.hot,
        authorUid: '1',
      ))
          .entries
          .single;
      expect(parent.images.single.picId, p1);
      expect(parent.replies[0].images.single.picId, ownPid);
      expect(parent.replies[1].images.single.picId, p1);
      expect(parent.replies[1].text, '我确实也发了这张');
    });

    testWidgets(
        'PostDetailPage hides leaked parent images in collapsed preview and keeps them hidden on expand',
        (tester) async {
      final api = PostDetailApi(
        canReadDesktopMedia: () => true,
        getJson: (uri) async {
          if (uri.path == '/statuses/show') {
            return {
              'ok': 1,
              'data': {
                'idstr': '950',
                'text': '原帖',
                'user': {'idstr': '1'}
              },
            };
          }
          if (uri.path == '/ajax/statuses/buildComments' &&
              uri.queryParameters['fetch_level'] == '1') {
            return {
              'ok': 1,
              'data': [
                {
                  'idstr': '501',
                  'created_at': 'Mon Dec 07 13:11:00 +0800 2026',
                  'text': '问问Gemini',
                  'user': {'idstr': '11', 'screen_name': '测试用户'},
                },
                {
                  'idstr': '502',
                  'created_at': 'Mon Dec 07 15:17:00 +0800 2026',
                  'text': '回复@测试用户:只有gemini看懂了',
                  'user': {'idstr': '10', 'screen_name': '北极煎饼摊'},
                },
                {
                  'idstr': '503',
                  'created_at': 'Mon Dec 07 15:18:00 +0800 2026',
                  'text': '回复@北极煎饼摊:听说gemini搜索也很猛',
                  'user': {'idstr': '11', 'screen_name': '测试用户'},
                },
              ],
            };
          }
          return {
            'ok': 1,
            'data': [
              {
                'idstr': '500',
                'created_at': 'Mon Dec 07 13:01:00 +0800 2026',
                'text': 'gemini也太厉害了 这段话可以作为ai图灵测试',
                'user': {'idstr': '10', 'screen_name': '北极煎饼摊'},
                'total_number': 3,
                'pic_ids': [p1, p2, p3],
                'pic_infos': {
                  p1: infoFor(p1),
                  p2: infoFor(p2),
                  p3: infoFor(p3)
                },
                'comments': [
                  {
                    'idstr': '501',
                    'created_at': 'Mon Dec 07 13:11:00 +0800 2026',
                    'text': '问问Gemini',
                    'user': {'idstr': '11', 'screen_name': '测试用户'},
                    'url_struct': [
                      {
                        'url_title': '评论配图',
                        'pic_ids': [p1, p2, p3],
                        'pic_infos': {
                          p1: infoFor(p1),
                          p2: infoFor(p2),
                          p3: infoFor(p3),
                        },
                      },
                    ],
                  },
                  {
                    'idstr': '502',
                    'created_at': 'Mon Dec 07 15:17:00 +0800 2026',
                    'text': '回复@测试用户:只有gemini看懂了',
                    'user': {'idstr': '10', 'screen_name': '北极煎饼摊'},
                  },
                ],
              },
            ],
          };
        },
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PostDetailPage(
          initial: const WeiboPost(
              id: '950', author: '博主', authorUid: '1', text: '原帖'),
          api: api,
        ),
      ));
      await tester.pumpAndSettle();

      // Collapsed preview: only the parent comment has CommentImages (cover +2 badge).
      expect(find.text('问问Gemini'), findsOneWidget);
      expect(find.byType(CommentImages), findsOneWidget);
      expect(
        find.descendant(
            of: find.byType(CommentImages),
            matching: find.byType(LivePhotoIndicator)),
        findsOneWidget,
      );
      expect(
        find.descendant(
            of: find.byType(CommentImages), matching: find.text('+2')),
        findsOneWidget,
      );

      // Expand replies: still only the parent comment has CommentImages.
      final expand = find.text('查看 3 条回复');
      await tester.ensureVisible(expand);
      await tester.tap(expand);
      await tester.pumpAndSettle();

      expect(find.text('收起回复'), findsOneWidget);
      expect(find.byType(CommentImages), findsOneWidget);
      expect(
        find.descendant(
            of: find.byType(CommentImages),
            matching: find.byType(LivePhotoIndicator)),
        findsOneWidget,
      );
      expect(
        find.descendant(
            of: find.byType(CommentImages), matching: find.text('+2')),
        findsOneWidget,
      );
    });
  });
}
