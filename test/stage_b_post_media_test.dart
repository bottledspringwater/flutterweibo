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

void main() {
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
