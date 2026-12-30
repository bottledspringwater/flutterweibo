import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/timeline_image_settings.dart';
import 'package:flutterweibo/reading/cached_image.dart';

PostImage photo(int id, {int width = 100, int height = 300}) => PostImage(
    thumbnailUrl: 'https://example.invalid/$id.jpg',
    fullUrl: 'https://example.invalid/full-$id.jpg',
    width: width,
    height: height);

Widget host(List<PostImage> images,
    {bool detail = false, TimelineImageSettings? settings}) {
  final child = MaterialApp(
      home: Scaffold(
          body: SizedBox(
              width: 300,
              child: PostImages(
                  images: images,
                  detailLayout: detail,
                  timelineImages: settings != null))));
  return settings == null
      ? child
      : TimelineImageScope(settings: settings, child: child);
}

void main() {
  for (final explicit in [true, false]) {
    testWidgets(
        'single photo has no overflow and detail shows 1 / 1 explicit=$explicit',
        (tester) async {
      final post = WeiboPost.fromJson({
        'idstr': '101',
        'pic_num': 2,
        if (explicit) ...{
          'pics': [
            {'pid': 'photo1', 'url': photo(1).thumbnailUrl}
          ],
          'pic_ids': ['photo1'],
        } else
          'thumbnail_pic': photo(1).thumbnailUrl,
      });
      var loads = 0;
      for (final detail in [false, true]) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: PostImages(
              images: post.images,
              totalCount: post.totalMediaCount,
              detailLayout: detail,
              loadFullMedia: () async {
                loads++;
                return null;
              },
            ),
          ),
        ));
        expect(find.byType(CachedImage), findsOneWidget);
        expect(find.byKey(const ValueKey('post-media-overflow-badge')),
            findsNothing);
        expect(find.text('+1'), findsNothing);
      }
      await tester.tap(find.byType(CachedImage));
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewer), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      expect(loads, 0);
    });
  }

  for (final height in [200, 300, 3000]) {
    testWidgets('a 100 by $height single image shows its top square',
        (tester) async {
      final image = photo(1, height: height);
      await tester.pumpWidget(host([image]));
      expect(tester.getSize(find.byType(ClipRRect)), const Size(300, 300));
      final preview = tester.widget<CachedImage>(find.byType(CachedImage));
      expect(preview.alignment, Alignment.topCenter);
      expect(preview.fit, BoxFit.cover);
      expect(find.text('长图'), findsNothing);
      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<ImageViewer>(find.byType(ImageViewer))
              .images
              .single
              .fullUrl,
          'https://example.invalid/full-1.jpg');
    });
  }

  for (final count in [4, 9]) {
    testWidgets('$count image puzzle crops each tall tile from the top',
        (tester) async {
      // The first image is square; later tiles must use their own dimensions.
      final images = [
        photo(0, height: 100),
        for (var i = 1; i < count; i++) photo(i)
      ];
      await tester.pumpWidget(host(images));
      for (final (index, image) in images.indexed) {
        final preview = tester.widget<CachedImage>(find.byWidgetPredicate(
            (w) => w is CachedImage && w.url == image.thumbnailUrl));
        expect(preview.alignment,
            index == 0 ? Alignment.center : Alignment.topCenter);
      }
      final tiles = find.byType(ClipRRect);
      for (var i = 0; i < count; i++) {
        final size = tester.getSize(tiles.at(i));
        expect(size.width, size.height);
      }
    });
  }

  testWidgets('a tall first tile does not shift an ordinary portrait',
      (tester) async {
    await tester.pumpWidget(host([photo(0), photo(1, height: 150)]));
    final images =
        tester.widgetList<CachedImage>(find.byType(CachedImage)).toList();
    expect(images[0].alignment, Alignment.topCenter);
    expect(images[1].alignment, Alignment.center);
  });

  testWidgets('compact single images keep the smaller square and top crop',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final settings = TimelineImageSettings();
    addTearDown(settings.dispose);
    await settings.setSquareSingleImage(true);
    await tester.pumpWidget(host([photo(1)], settings: settings));
    expect(tester.getSize(find.byType(ClipRRect)), const Size(148, 148));
    expect(tester.widget<CachedImage>(find.byType(CachedImage)).alignment,
        Alignment.topCenter);
  });

  testWidgets(
      'detail tall previews also use a top square without an extra label',
      (tester) async {
    await tester.pumpWidget(host([photo(1)], detail: true));
    expect(tester.getSize(find.byType(ClipRRect)), const Size(300, 300));
    final preview = tester.widget<CachedImage>(find.byType(CachedImage));
    expect(preview.alignment, Alignment.topCenter);
    expect(preview.fit, BoxFit.cover);
    expect(find.text('长图'), findsNothing);
  });

  testWidgets(
      'detail ordinary and dimensionless single images span full width',
      (tester) async {
    void expectAllImagesCenteredCover() {
      final previews =
          tester.widgetList<CachedImage>(find.byType(CachedImage)).toList();
      expect(previews, isNotEmpty);
      for (final preview in previews) {
        expect(preview.alignment, Alignment.center);
        expect(preview.fit, BoxFit.cover);
      }
    }

    for (final (:width, :height, :expectedSize) in [
      (width: 100, height: 100, expectedSize: const Size(300, 300)),
      (width: 300, height: 400, expectedSize: const Size(300, 400)),
      (width: 400, height: 200, expectedSize: const Size(300, 150)),
    ]) {
      final image = photo(1, width: width, height: height);
      await tester.pumpWidget(host([image], detail: true));
      expect(tester.getSize(find.byType(ClipRRect)), expectedSize);
      expectAllImagesCenteredCover();
    }

    const noDimensions = PostImage(
      thumbnailUrl: 'https://example.invalid/nodim.jpg',
      fullUrl: 'https://example.invalid/full-nodim.jpg',
    );
    await tester.pumpWidget(host([noDimensions], detail: true));
    final noDimSize = tester.getSize(find.byType(ClipRRect));
    expect(noDimSize.width, 300);
    expect(noDimSize.height, closeTo(300 / 1.3, 0.01));
    expectAllImagesCenteredCover();
  });

  testWidgets(
      'detail keeps full width even when timeline squareSingleImage is on',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final settings = TimelineImageSettings();
    addTearDown(settings.dispose);
    await settings.setSquareSingleImage(true);
    await tester
        .pumpWidget(host([photo(1, width: 400, height: 200)], detail: true, settings: settings));
    expect(tester.getSize(find.byType(ClipRRect)), const Size(300, 150));
    await tester.pumpWidget(host([photo(1)], detail: false, settings: settings));
    expect(tester.getSize(find.byType(ClipRRect)), const Size(148, 148));
  });

  testWidgets(
      'fractional container width and PostCard main/quoted single images stay full width',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 360.75,
          child: PostImages(
            images: [photo(1, width: 300, height: 200)],
          ),
        ),
      ),
    ));
    expect(tester.getSize(find.byType(ClipRRect)).width, 360.75);
    expect(tester.getSize(find.byType(ClipRRect)).height, closeTo(240.5, 0.01));

    const post = WeiboPost(
      id: '101',
      author: 'Main',
      text: 'Main post',
      images: [
        PostImage(
          thumbnailUrl: 'https://example.invalid/main.jpg',
          fullUrl: 'https://example.invalid/full-main.jpg',
          width: 400,
          height: 300,
        ),
      ],
      retweet: WeiboPost(
        id: '102',
        author: 'Orig',
        text: 'Quoted post',
        images: [
          PostImage(
            thumbnailUrl: 'https://example.invalid/quoted.jpg',
            fullUrl: 'https://example.invalid/full-quoted.jpg',
            width: 300,
            height: 400,
          ),
        ],
      ),
    );
    for (final detail in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(detail),
        home: Scaffold(
          body: SizedBox(
            width: 390,
            child: SingleChildScrollView(
              child: PostCard(post: post, detailLayout: detail),
            ),
          ),
        ),
      ));
      final grids = tester
          .widgetList<PostImages>(find.byType(PostImages))
          .toList();
      expect(grids, hasLength(2));
      for (var i = 0; i < 2; i++) {
        final gridFinder = find.byType(PostImages).at(i);
        final clipFinder =
            find.descendant(of: gridFinder, matching: find.byType(ClipRRect));
        expect(tester.getSize(clipFinder).width,
            tester.getSize(gridFinder).width);
      }
      expect(tester.getSize(find.byType(PostImages).first).width, 358);
    }
  });
}
