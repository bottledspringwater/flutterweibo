import 'dart:async';
import 'package:flutterweibo/feed/viewer/gallery_image.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/post_embed_cards.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/post_videos.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

const _durations = [7, 19, 24, 6];
const _title = '样本作者的微博视频';
const _layout = ['photo1', 'video1', 'photo2', 'video2', 'video3', 'video4'];
String _cover(String id) => 'https://wx1.sinaimg.cn/large/$id.jpg';

Map<String, dynamic> _video(int i) => {
      'type': 'video',
      'object_id': '1034:$i',
      'page_title': _title,
      'pic_id': 'video$i',
      'page_pic': {'url': _cover('video$i')},
      'media_info': {
        'stream_url': 'https://f.video.weibocdn.com/source$i.mp4',
        'duration': _durations[i - 1],
      }
    };

Map<String, dynamic> _photo(String id, {bool live = false}) => {
      'pic_id': id,
      'large': {'url': _cover(id), 'width': 100, 'height': 400},
      if (live) 'type': 'livephoto',
      if (live) 'video': 'https://f.video.weibocdn.com/motion.mp4',
    };

Map<String, dynamic> _desktop() => {
      'idstr': '123',
      'text_raw': '正文 http://t.cn/Short。',
      'url_struct': [
        {
          'short_url': 'https://t.cn/Short',
          'long_url': 'https://weibo.com/123/456',
          'url_title': '微博正文',
        }
      ],
      'pic_infos': {'photo2': _photo('photo2')},
      'mix_media_info': {
        'items': [
          {'type': 'pic', 'data': _photo('photo1', live: true)},
          {'type': 'video', 'data': _video(1)},
          {
            'type': 'pic',
            'data': {'pic_id': 'photo2'}
          },
          for (var i = 2; i <= 4; i++) {'type': 'video', 'data': _video(i)},
        ],
      },
    };

Map<String, dynamic> _mobile() => {
      'idstr': '123',
      'text': '移动端最新正文',
      'pics': [
        for (final id in _layout)
          {'pid': id, 'url': 'https://wx2.sinaimg.cn/orj360/$id.jpg'}
      ],
      'page_info': _video(1),
    };

Widget _app(Widget child, {void Function(Uri)? open}) => MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (_, body) =>
          PostEmbedScope(onOpenWeb: (_, uri) => open?.call(uri), child: body!),
      home: child,
    );

Iterable<String> _ordered(WeiboPost post) =>
    post.mediaItems.map((item) => switch (item) {
          PostMediaImage(:final image) => image.picId!,
          PostMediaVideo(:final video) => video.coverPicId!,
        });

const _albumId = '5379987740035282';
Map<String, dynamic> _album({int count = 9, bool desktop = false}) {
  final ids = [for (var i = 1; i <= count; i++) 'photo$i'];
  return {
    'idstr': _albumId,
    'text': '相册',
    'user': {'id': '42', 'screen_name': '作者'},
    'liked': false,
    'favorited': true,
    'can_repost': true,
    'pic_num': 10,
    'pic_ids': ids,
    if (desktop)
      'pic_infos': {for (final id in ids) id: _photo(id)}
    else
      'pics': [for (final id in ids) _photo(id)],
  };
}

void main() {
  final single = {..._album(count: 1), 'pic_num': 2};
  final summary = {...single, 'thumbnail_pic': _cover('photo1')}
    ..remove('pics')
    ..remove('pic_ids');

  test('media identity survives CDN shards, sizes, suffixes and missing IDs',
      () {
    const id = '0123456789abcdef0123456789abcdef';
    const pics = [
      {'url': 'https://wx1.sinaimg.cn/bmiddle/$id.jpg'},
      {'url': 'https://wx3.sinaimg.cn/orj360/$id.jpg', 'pid': id},
      {'url': 'https://wx2.sinaimg.com/large/$id&690'},
      {'url': 'https://example.org/another.jpg', 'pic_id': id},
    ];
    for (final source in [
      {
        'pics': pics,
        'pic_ids': [id, id]
      },
      {'pic_urls': pics},
      {
        'mix_media_info': {
          'items': [
            for (final pic in pics) {'type': 'pic', 'data': pic},
          ]
        }
      },
    ]) {
      final post =
          WeiboPost.fromJson({'idstr': '123', 'text': 'body', ...source});
      expect(post.images.single.picId, id);
    }
    const empty = PostImage(thumbnailUrl: '', fullUrl: '');
    const keyed = PostImage(thumbnailUrl: '', fullUrl: '', picId: id);
    const viewer = PostImage(
        thumbnailUrl: '',
        fullUrl: '',
        viewerUrl: 'https://wx4.sinaimg.cn/large/$id.jpg');
    expect(keyed.matches(viewer), isTrue);
    expect(viewer.matches(keyed), isTrue);
    expect(orderPostMedia([empty, empty], []), hasLength(2));
  });

  test('structured duplicates enrich videos without removing explicit photos',
      () {
    const cover = 'https://wx1.sinaimg.cn/large/cover.jpg';
    final items = deduplicatePostMedia(const [
      PostMediaImage(PostImage(thumbnailUrl: cover, fullUrl: cover)),
      PostMediaVideo(PostVideo(title: 'clip', coverUrl: cover)),
      PostMediaVideo(PostVideo(
          title: 'clip',
          coverUrl: 'https://wx4.sinaimg.cn/orj360/cover.jpg',
          streamUrl: 'https://example.com/clip.mp4')),
    ]);
    expect(items, hasLength(2));
    expect(items.first, isA<PostMediaImage>());
    expect((items.last as PostMediaVideo).video.streamUrl,
        'https://example.com/clip.mp4');
  });

  test('explicit single photo ignores stale counts in JSON and snapshots', () {
    final post = WeiboPost.fromJson(single);
    final initial = WeiboPost.fromJson(summary);
    expect(post.images, hasLength(1));
    expect(post.picNum, isNull);
    expect(reconcilePostMedia(post, initial).picNum, isNull);
    expect(
        reconcilePostMediaSnapshots(
            postToSnapshot(post), postToSnapshot(initial)),
        isNot(contains('picNum')));
  });

  for (final count in [1, 9]) {
    test('fresh truncated summary fetches and clears ${count + 1} -> $count',
        () async {
      final initial = WeiboPost.fromJson(count == 1 ? summary : _album());
      expect(initial.images, hasLength(count));
      expect(initial.hasTruncatedMedia, isTrue);
      final requests = <Uri>[];
      final api = PostDetailApi(getJson: (uri) async {
        requests.add(uri);
        return {
          'ok': 1,
          'data': {..._album(count: count), 'pic_num': count}
        };
      });
      final detail =
          await api.fetchPost(_albumId, initial: initial, reuseFresh: true);
      expect(requests.single.path, '/statuses/show');
      expect(detail.post.images, hasLength(count));
      expect(detail.post.picNum, isNull);
    });
  }

  testWidgets('detail resolves a scalar summary to one photo without overflow',
      (tester) async {
    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show') return {'ok': 1, 'data': single};
      return {
        'ok': 1,
        'data': {'data': [], 'max_id': 0}
      };
    });
    await tester.pumpWidget(
        _app(PostDetailPage(initial: WeiboPost.fromJson(summary), api: api)));
    await tester.pumpAndSettle();
    final card = tester.widget<PostCard>(find.byType(PostCard).first);
    expect(card.post.images, hasLength(1));
    expect(card.post.picNum, isNull);
    expect(tester.widget<PostImages>(find.byType(PostImages)).images,
        hasLength(1));
    expect(
        find.byKey(const ValueKey('post-media-overflow-badge')), findsNothing);
  });

  test('unresolved scalar count survives only while detail extras are deferred',
      () async {
    final api = PostDetailApi(getJson: (_) async => {'ok': 1, 'data': summary});
    final deferred = await api.fetchPost(_albumId, skipDesktop: true);
    expect(deferred.post.hasTruncatedMedia, isTrue);
    final resolved = await api.fetchPost(_albumId, initial: deferred.post);
    expect(resolved.post.images, hasLength(1));
    expect(resolved.post.picNum, isNull);
  });

  test('album appends missing IDs without repeating mobile pictures', () {
    final post =
        WeiboPost.fromJson({..._album(), ..._album(count: 10, desktop: true)});
    expect(_ordered(post), _album(count: 10)['pic_ids']);
  });

  test('album freshness cannot hide a truncated snapshot', () async {
    final post = WeiboPost.fromJson(_album());
    final snapshot = postToSnapshot(post);
    expect(snapshot['picNum'], 10);
    final restored = postFromSnapshot(snapshot);
    expect(restored.totalMediaCount, 10);
    expect(restored.hasTruncatedMedia, isTrue);
    expect(
        reconcilePostMediaSnapshots(
            {...snapshot, 'picNum': 12}, snapshot)['picNum'],
        12);
    expect(
        reconcilePostMediaSnapshots(
            snapshot, {...snapshot, 'picNum': 12})['picNum'],
        12);
    final requests = <Uri>[];
    final api = PostDetailApi(getJson: (uri) async {
      requests.add(uri);
      return {'ok': 1, 'data': _album(count: 10)};
    });
    final full =
        (await api.fetchPost(_albumId, initial: post, reuseFresh: true)).post;
    expect(requests.single.path, '/statuses/show');
    expect(full.images, hasLength(10));
    expect(postToSnapshot(full), isNot(contains('picNum')));
    expect(reconcilePostMedia(post, full).images, hasLength(10));
    final merged = reconcilePostMediaSnapshots(snapshot, postToSnapshot(full));
    expect(merged['images'], hasLength(10));
    expect(merged, isNot(contains('picNum')));
    await api.fetchPost(_albumId,
        initial: WeiboPost.fromJson(_album(count: 10)), reuseFresh: true);
    expect(requests, hasLength(1));
  });

  testWidgets('album menu counts missing originals before any fetch',
      (tester) async {
    await tester.pumpWidget(_app(Scaffold(
        body: SizedBox(
            width: 330, child: PostCard(post: WeiboPost.fromJson(_album()))))));
    await tester.longPress(find.text('相册'));
    await tester.pumpAndSettle();
    expect(find.text('保存全部原图（10）'), findsOneWidget);
  });

  testWidgets('quoted album uses scope reader and falls back offline',
      (tester) async {
    final post = WeiboPost.fromJson(
        {'idstr': '123', 'text': '转发', 'retweeted_status': _album()});
    final requests = <Uri>[];
    await tester.pumpWidget(_app(Scaffold(
        body: PostEmbedScope(
      onOpenWeb: (_, __) {},
      getJson: (uri) async {
        requests.add(uri);
        throw StateError('offline');
      },
      child: SingleChildScrollView(
          child: SizedBox(width: 330, child: PostCard(post: post))),
    ))));
    await tester.tapAt(tester.getCenter(find.text('+1')));
    await tester.pumpAndSettle();
    expect(requests.single.queryParameters['id'], _albumId);
    expect(find.text('9 / 9'), findsOneWidget);
  });

  for (final desktop in [false, true]) {
    testWidgets('album ninth cell opens all ten photos desktop=$desktop',
        (tester) async {
      final requests = <Uri>[];
      final response = Completer<Map<String, dynamic>>();
      final post =
          WeiboPost.fromJson(_album(count: desktop ? 10 : 9, desktop: desktop));
      Widget card(bool detail) => _app(Scaffold(
          body: SingleChildScrollView(
              child: SizedBox(
                  width: 330,
                  child: PostCard(
                      post: post,
                      detailLayout: detail,
                      getJson: (uri) {
                        requests.add(uri);
                        return response.future;
                      })))));
      final tiles = find.descendant(
          of: find.byType(PostImages), matching: find.byType(InkWell));
      final badge = find.byKey(const ValueKey('post-media-overflow-badge'));
      if (desktop) {
        await tester.pumpWidget(card(true));
        expect(tiles, findsNWidgets(10));
        expect(badge, findsNothing);
      }
      await tester.pumpWidget(card(false));
      expect(tiles, findsNWidgets(9));
      expect(tester.getCenter(badge), tester.getCenter(tiles.last));
      expect(find.text('+1'), findsOneWidget);
      await tester.tap(tiles.last);
      await tester.pumpAndSettle();
      expect(find.text('9 / 10'), findsOneWidget);
      if (!desktop) {
        expect(requests.single,
            Uri.https('m.weibo.cn', '/statuses/show', {'id': _albumId}));
        response.complete({'ok': 1, 'data': _album(count: 10)});
        await tester.pumpAndSettle();
      }
      await tester.fling(find.byType(PageView), const Offset(-600, 0), 1200);
      await tester.pumpAndSettle();
      expect(find.text('10 / 10'), findsOneWidget);
      expect(
          tester
              .widget<GalleryImage>(
                  find.byWidgetPredicate((w) => w is GalleryImage && w.active))
              .image
              .fullUrl,
          _cover('photo10'));
      Navigator.of(tester.element(find.byType(ImageViewer))).pop();
      await tester.pumpAndSettle();
      await tester.tap(tiles.last);
      await tester.pumpAndSettle();
      expect(tester.widget<ImageViewer>(find.byType(ImageViewer)).images,
          hasLength(10));
      expect(requests, hasLength(desktop ? 0 : 1));
    });
  }

  test('mixed-only photos and all videos survive feed parsing and snapshots',
      () {
    final post = WeiboPost.fromJson(_desktop());
    expect(post.images.map((image) => image.fullUrl),
        [_cover('photo1'), _cover('photo2')]);
    expect(post.images.first.isLivePhoto, isTrue);
    expect(post.videos.map((video) => video.duration!.inSeconds), _durations);
    expect(_ordered(post), _layout);
    expect(post.text, '正文 微博正文。');
    final restored = postFromSnapshot(postToSnapshot(post));
    expect(_ordered(restored), _layout);
    expect(restored.shortLinks, post.shortLinks);
    expect(restored.images.first.isLivePhoto, isTrue);
    expect(
        restored.videos.map((video) => video.duration!.inSeconds), _durations);
  });

  test('a mobile video cover is excluded from legacy image access', () {
    final post = WeiboPost.fromJson(_mobile());
    expect(post.images, hasLength(5));
    expect(
        post.images.any((image) => image.thumbnailUrl.endsWith('/video1.jpg')),
        isFalse);
  });

  for (final photo in [true, false]) {
    test(
        'desktop fills missing ${photo ? "Live Photo motion" : "video stream"}',
        () async {
      final mobile = {
        'idstr': '123',
        'text': 'mobile',
        'liked': false,
        'favorited': true,
        'mix_media_info': {
          'items': [
            if (photo)
              {
                'type': 'pic',
                'data': _photo('photo1', live: true)..remove('video')
              }
            else
              {'type': 'video', 'data': _video(1)..remove('media_info')}
          ]
        }
      };
      final paths = <String>[];
      final api = PostDetailApi(
          canReadDesktopMedia: () => true,
          getJson: (uri) async {
            paths.add(uri.path);
            return uri.path == '/ajax/statuses/show'
                ? _desktop()
                : {'ok': 1, 'data': mobile};
          });
      await api.fetchPost('123');
      expect(paths, ['/statuses/show', '/ajax/statuses/show']);
    });
  }
  test('desktop detail fills the mobile cover slots for a thin entry point',
      () async {
    final requests = <String>[];
    final api = PostDetailApi(
      canReadDesktopMedia: () => true,
      getJson: (uri) async {
        requests.add(uri.path);
        return uri.path == '/ajax/statuses/show'
            ? _desktop()
            : {'ok': 1, 'data': _mobile()};
      },
    );
    final post = (await api.fetchPost('123')).post;
    expect(requests, ['/statuses/show', '/ajax/statuses/show']);
    expect(post.text, '移动端最新正文');
    expect(_ordered(post), _layout);
  });

  test('an anchor labels a raw short link and a video-only link is removed',
      () {
    final post = WeiboPost.fromJson({
      'text_raw': '看这里 https://t.cn/Anchor！',
      'text': '看这里 <a href="http://t.cn/Anchor">网页链接</a>！',
    });
    expect(post.text, '看这里 网页链接！');
    expect(post.shortLinks.values, ['http://t.cn/Anchor']);

    final video = WeiboPost.fromJson({
      'text_raw': 'http://t.cn/Video',
      'page_info': _video(1),
      'url_struct': [
        {
          'short_url': 'https://t.cn/Video',
          'long_url': 'https://weibo.com/tv/show/1034:1',
          'url_title': _title,
          'object_type': 'video',
        }
      ],
    });
    expect(video.text, isEmpty);
    expect(video.shortLinks, isEmpty);
    expect(video.videos, hasLength(1));
  });

  testWidgets('mixed feed and fetched detail share one grid without titles',
      (tester) async {
    final initial = WeiboPost.fromJson(_desktop());
    Uri? opened;
    await tester.pumpWidget(_app(
      Scaffold(body: SingleChildScrollView(child: PostCard(post: initial))),
      open: (uri) => opened = uri,
    ));
    List<Finder> cells() => [
          for (final (index, item) in initial.mediaItems.indexed)
            find.byKey(switch (item) {
              PostMediaImage(:final image) => ValueKey((image.thumbnailUrl, 0)),
              PostMediaVideo() => ValueKey('post-media-$index'),
            }),
        ];
    void expectGrid() {
      final gridCells = cells();
      for (final cell in gridCells) {
        expect(cell, findsOneWidget);
        final size = tester.getSize(cell);
        expect(size.width, closeTo(size.height, .001));
      }
      expect(tester.getTopLeft(gridCells[0]).dy,
          tester.getTopLeft(gridCells[2]).dy);
      expect(tester.getTopLeft(gridCells[3]).dy,
          greaterThan(tester.getTopLeft(gridCells[2]).dy));
      expect(find.byType(PostVideos), findsNothing);
      expect(find.text(_title), findsNothing);
      for (final (i, index) in [1, 3, 4, 5].indexed) {
        expect(
            find.descendant(
                of: gridCells[index],
                matching: find
                    .text('00:${_durations[i].toString().padLeft(2, '0')}')),
            findsOneWidget);
      }
    }

    expectGrid();

    final rich = find.byWidgetPredicate((widget) =>
        widget is RichText && widget.text.toPlainText() == '正文 微博正文。');
    final paragraph = tester.renderObject<RenderParagraph>(rich);
    final link = paragraph
        .getBoxesForSelection(
            const TextSelection(baseOffset: 3, extentOffset: 7))
        .single;
    await tester.tapAt(paragraph.localToGlobal(link.toRect().center));
    expect(opened, Uri.parse('https://weibo.com/123/456'));

    await tester.tap(cells()[2]);
    await tester.pumpAndSettle();
    expect(
        tester.widget<ImageViewer>(find.byType(ImageViewer)).initialIndex, 2);

    final api = PostDetailApi(getJson: (uri) async {
      if (uri.path == '/statuses/show') return {'ok': 1, 'data': _mobile()};
      return {
        'ok': 1,
        'data': {'data': [], 'max_id': 0}
      };
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_app(PostDetailPage(initial: initial, api: api)));
    await tester.pumpAndSettle();
    final card = tester.widget<PostCard>(find.byType(PostCard).first);
    expect(card.post.text, '移动端最新正文');
    expect(card.post.images, hasLength(2));
    expect(
        card.post.videos.map((video) => video.duration!.inSeconds), _durations);
    expect(find.text(_title), findsNothing);
  });
}
