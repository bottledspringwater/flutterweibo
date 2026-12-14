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
    expect(tester.getSize(find.byType(ClipRRect)), const Size(180, 180));
    expect(tester.widget<CachedImage>(find.byType(CachedImage)).alignment,
        Alignment.topCenter);
    expect(find.text('长图'), findsNothing);
  });
}
