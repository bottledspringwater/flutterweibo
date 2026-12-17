import 'package:flutterweibo/ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/cover_image_client.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/media_save_button.dart';
import 'package:flutterweibo/feed/media_viewer_surface.dart';

const _images = [
  PostImage(
      thumbnailUrl: 'https://example.invalid/a.jpg',
      fullUrl: 'https://example.invalid/a.jpg'),
  PostImage(
      thumbnailUrl: 'https://example.invalid/b.jpg',
      fullUrl: 'https://example.invalid/b.jpg'),
];
Future<void> _openImages(WidgetTester tester,
    {ScrollController? scroll,
    TargetPlatform platform = TargetPlatform.android}) async {
  await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: platform),
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
          body: ListView(controller: scroll, children: [
        const SizedBox(height: 120),
        const PostImages(images: _images),
        const SizedBox(height: 1000)
      ]))));
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
  if (scroll != null) {
    scroll.jumpTo(80);
    await tester.pump();
  }
  await tester.runAsync(() async {
    for (final image in _images) {
      await precacheImage(
          NetworkImage(image.fullUrl), tester.element(find.byType(PostImages)));
    }
  });
  await tester.tap(find
      .descendant(of: find.byType(PostImages), matching: find.byType(InkWell))
      .first);
  await tester.pump();
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pumpAndSettle();
}

Finder get _picture => find.byType(InteractiveViewer).hitTestable().first;
void main() {
  void networkImageTest(String description, WidgetTesterCallback body) {
    testWidgets(description, (tester) async {
      debugNetworkImageHttpClientProvider = () => CoverImageClient();
      try {
        await body(tester);
      } finally {
        debugNetworkImageHttpClientProvider = null;
        await tester.pumpWidget(const SizedBox.shrink());
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      }
    });
  }

  networkImageTest(
      'image canvas tap hides and reveals controls without closing',
      (tester) async {
    await _openImages(tester);
    final center = tester.getCenter(_picture);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    expect(find.byType(GlassCircleButton).hitTestable(), findsNothing);
    expect(find.byType(MediaSaveButton).hitTestable(), findsNothing);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.byType(GlassCircleButton).hitTestable(), findsOneWidget);
  });
  networkImageTest(
      'short downward drag rebounds and a full drag returns to the same scroll position',
      (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await _openImages(tester, scroll: scroll);
    expect(
        ModalRoute.of(tester.element(find.byType(ImageViewer)))!.opaque, false);
    final start = tester.getCenter(_picture), before = scroll.offset;
    expect(before, greaterThan(0));
    final short = await tester.startGesture(start);
    await short.moveBy(const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 400));
    await short.up();
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    expect(tester.getCenter(_picture), start);
    await tester.dragFrom(start, const Offset(0, 230));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsNothing);
    expect(scroll.offset, before);
  });
  networkImageTest(
      'double tap zooms and zoomed panning cannot dismiss or change images',
      (tester) async {
    await _openImages(tester);
    final center = tester.getCenter(_picture);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
        tester
            .widget<InteractiveViewer>(_picture)
            .transformationController!
            .value
            .getMaxScaleOnAxis(),
        inExclusiveRange(1, 2.5));
    await tester.pumpAndSettle();
    expect(tester.widget<InteractiveViewer>(_picture).transformationController,
        isNotNull);
    expect(
        tester
            .widget<InteractiveViewer>(_picture)
            .transformationController!
            .value
            .getMaxScaleOnAxis(),
        greaterThan(1));
    await tester.dragFrom(center, const Offset(0, 230));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<InteractiveViewer>(_picture)
            .transformationController!
            .value
            .getMaxScaleOnAxis(),
        closeTo(1, 0.01));
    await tester.dragFrom(center, const Offset(-700, 0));
    await tester.pump(const Duration(milliseconds: 350));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
  });
  networkImageTest(
      'a second pointer or cancellation after a long drag rebounds',
      (tester) async {
    await _openImages(tester);
    final center = tester.getCenter(_picture);
    for (final mode in ['inside', 'outside', 'cancel']) {
      final a = await tester.startGesture(center, pointer: 1);
      await a.moveBy(const Offset(0, 220));
      await tester.pump();
      if (mode == 'cancel') {
        await a.cancel();
      } else {
        final b = await tester.startGesture(
            mode == 'outside'
                ? const Offset(40, 70)
                : center + const Offset(50, 0),
            pointer: 2);
        await a.up();
        await b.up();
      }
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewer), findsOneWidget);
    }
  });
  networkImageTest(
      'a finger held on the toolbar prevents another finger dismissing media',
      (tester) async {
    await _openImages(tester);
    final toolbar = await tester
        .startGesture(tester.getCenter(find.text('1 / 2')), pointer: 2);
    final media =
        await tester.startGesture(tester.getCenter(_picture), pointer: 1);
    await media.moveBy(const Offset(0, 220));
    await media.up();
    await toolbar.up();
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
  });
  networkImageTest(
      'iOS drag reveals the source in place and edge back remains available',
      (tester) async {
    await _openImages(tester, platform: TargetPlatform.iOS);
    expect(tester.getTopLeft(find.byType(PostImages)).dx, 0);
    await tester.dragFrom(const Offset(1, 250), const Offset(650, 0));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsNothing);
  });
  testWidgets('a root media surface rebounds instead of disappearing',
      (tester) async {
    final controller = MediaViewerController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
        home: MediaViewerScaffold(
            controller: controller,
            title: const Text('root'),
            bodyBuilder: (_, c) => MediaViewerGestureRegion(
                controller: c, child: const SizedBox.expand()))));
    await tester.dragFrom(const Offset(200, 200), const Offset(0, 230));
    await tester.pumpAndSettle();
    expect(find.text('root'), findsOneWidget);
    expect(controller.dragOffset, 0);
    expect(controller.closing, false);
  });
  networkImageTest('two-finger movement never closes the image viewer',
      (tester) async {
    await _openImages(tester);
    final center = tester.getCenter(_picture);
    final a =
        await tester.startGesture(center - const Offset(40, 0), pointer: 1);
    final b =
        await tester.startGesture(center + const Offset(40, 0), pointer: 2);
    await a.moveBy(const Offset(0, 200));
    await b.moveBy(const Offset(0, 200));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
  });
}
