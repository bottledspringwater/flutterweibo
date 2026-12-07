import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/comment_images.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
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

    final expand = find.text('查看 1 条回复');
    await tester.scrollUntilVisible(expand, 160);
    await tester.tap(expand);
    await tester.pumpAndSettle();
    final collapse = find.text('收起回复');
    await tester.scrollUntilVisible(collapse, 160);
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
          'pics': [for (final photo in photos) {'url': url(photo)}],
        };
    final preview = comment('3', '第一条回复', ['a', 'preview']);
    final expanded = comment('3', '第一条回复', ['expanded', 'a']);
    final otherReply = comment('4', '第二条回复', ['other']);
    final api = PostDetailApi(getJson: (uri) async => switch (uri.path) {
          '/statuses/show' => {
              'ok': 1,
              'data': {'idstr': '1', 'text': '原帖'},
            },
          '/comments/hotFlowChild' => {
              'ok': 1,
              'data': [otherReply, expanded],
            },
          _ => {
              'ok': 1,
              'data': {
                'data': [
                  {
                    ...comment('2', '主评论', ['parent']),
                    'reply_count': 2,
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

    Map<String, State<CachedImage>> checkPhotos({required bool isExpanded}) {
      final expected = {
        '主评论': ['parent'],
        '第一条回复': isExpanded ? ['expanded', 'a'] : ['a', 'preview'],
        '第二条回复': ['other'],
      };
      final groups = find.byType(CommentImages);
      expect(groups, findsNWidgets(expected.length));
      final states = <String, State<CachedImage>>{};
      for (final (index, entry) in expected.entries.indexed) {
        final group = groups.at(index);
        final authorLeft = tester.getTopLeft(find.text(entry.key)).dx;
        final groupRect = tester.getRect(group);
        expect(groupRect.left, closeTo(authorLeft, 0.01));
        final tiles =
            find.descendant(of: group, matching: find.byType(CachedImage));
        expect(tiles, findsNWidgets(entry.value.length));
        for (final (tileIndex, photo) in entry.value.indexed) {
          final tile = tiles.at(tileIndex);
          expect(tester.widget<CachedImage>(tile).url, url(photo));
          final rect = tester.getRect(tile);
          expect(rect.left, greaterThanOrEqualTo(authorLeft));
          expect(rect.right, lessThanOrEqualTo(groupRect.right));
          expect(rect.right, lessThanOrEqualTo(320));
          expect(rect.width, rect.height);
          states[photo] = tester.state<State<CachedImage>>(tile);
        }
      }
      expect(tester.takeException(), isNull);
      return states;
    }

    final expand = find.text('查看 2 条回复');
    final collapse = find.text('收起回复');
    var previous = checkPhotos(isExpanded: false);
    for (final (button, isExpanded) in [
      (expand, true),
      (collapse, false),
      (expand, true),
    ]) {
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      final current = checkPhotos(isExpanded: isExpanded);
      for (final photo in ['parent', 'other', 'a']) {
        expect(current[photo], same(previous[photo]), reason: photo);
      }
      final newPhoto = isExpanded ? 'expanded' : 'preview';
      final oldPhoto = isExpanded ? 'preview' : 'expanded';
      expect(current[newPhoto], isNot(same(previous[oldPhoto])));
      previous = current;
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

    test('sub-comments are always sorted chronologically oldest to newest', () async {
      final api = PostDetailApi(
        canReadDesktopMedia: () => true,
        getJson: (uri) async {
          expect(uri.host, 'weibo.com');
          expect(uri.path, '/ajax/statuses/buildComments');
          expect(uri.queryParameters['fetch_level'], '1');
          expect(uri.queryParameters['is_mix'], '1');
          return {
            'ok': 1,
            'data': [
              {
                'idstr': '200',
                'created_at': 'Mon Nov 23 20:49:00 +0800 2026',
                'text': '后发回复',
                'user': {'screen_name': '乙'},
              },
              {
                'idstr': '100',
                'created_at': 'Mon Nov 23 20:43:00 +0800 2026',
                'text': '先发回复',
                'user': {'screen_name': '甲'},
              },
            ],
          };
        },
      );
      final result = await api.fetchReplies('999', authorUid: '42');
      expect(result.entries.map((e) => e.id), ['100', '200']);
      expect(result.entries.map((e) => e.author), ['甲', '乙']);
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
    test('parses all 5 images with 30-31 char modern y PIDs without ss fallback',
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
        expect(images[i].thumbnailUrl,
            matches(r'^https://wx[1-4]\.sinaimg\.cn/orj360/' + pids[i] + r'\.jpg$'));
        expect(images[i].viewerUrl,
            matches(r'^https://wx[1-4]\.sinaimg\.cn/large/' + pids[i] + r'\.jpg$'));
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
              'u1': {'orj360': {'url': 'https://wx1.sinaimg.cn/orj360/u1.jpg'}, 'largest': {'url': 'https://wx1.sinaimg.cn/large/u1.jpg'}},
              'u2': {'bmiddle': {'url': 'https://wx1.sinaimg.cn/bmiddle/u2.jpg'}, 'large': {'url': 'https://wx1.sinaimg.cn/large/u2.jpg'}},
              'u3': {'pic_small': {'url': 'https://wx2.sinaimg.cn/orj360/u3.jpg'}, 'pic_big': {'url': 'https://wx2.sinaimg.cn/large/u3.jpg'}},
              'u4': {'thumbnail': 'https://wx3.sinaimg.cn/thumbnail/u4.jpg', 'original': 'https://wx3.sinaimg.cn/original/u4.jpg'},
              'u5': {'url': 'https://wx4.sinaimg.cn/orj360/u5.jpg'},
            },
          },
        ],
      });
      expect(fromUrlStruct, hasLength(5));
      expect(fromUrlStruct[0].fullUrl, 'https://wx1.sinaimg.cn/large/u1.jpg');
      expect(fromUrlStruct[2].viewerUrl, 'https://wx2.sinaimg.cn/large/u3.jpg');
      expect(fromUrlStruct[3].fullUrl, 'https://wx3.sinaimg.cn/original/u4.jpg');
      expect(fromUrlStruct[4].viewerUrl, 'https://wx4.sinaimg.cn/large/u5.jpg');
    });

    test('flat pic_infos single-image map parses once without fake variant pids',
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
      expect(find.byType(CachedImage), findsNWidgets(5));
      final tiles = find.byType(CachedImage);
      expect(tester.widgetList<CachedImage>(tiles).map((tile) => tile.url),
          fiveImages.map((image) => image.thumbnailUrl));
      await tester.tap(tiles.at(2));
      await tester.pumpAndSettle();
      final viewer = tester.widget<ImageViewer>(find.byType(ImageViewer));
      expect(viewer.images, hasLength(5));
      expect(viewer.initialIndex, 2);
      expect(find.text('3 / 5'), findsOneWidget);
    });
  });

  group('CachedImage and ImageViewer retry reload', () {
    final validPng = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAADklEQVR4nGP4DwYMEAoAU7oL9ZisIGcAAAAASUVORK5CYII=');

    Future<void> waitFor(
      WidgetTester tester,
      bool Function() predicate,
    ) async {
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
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
        await tester.pumpWidget(const SizedBox.shrink());
        debugNetworkImageHttpClientProvider = null;
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      });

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
        await tester.pumpWidget(const SizedBox.shrink());
        debugNetworkImageHttpClientProvider = null;
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        store.dispose();
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });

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
    });

    testWidgets(
        'CachedImage retryGeneration busts failed ImageCache and corrupt disk file',
        timeout: const Timeout(Duration(seconds: 15)), (tester) async {
      const url = 'https://wx3.sinaimg.cn/large/retry-direct.jpg';
      final client = CoverImageClient()..failures.add(url);
      debugNetworkImageHttpClientProvider = () => client;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        debugNetworkImageHttpClientProvider = null;
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      });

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
    });
  });
}
