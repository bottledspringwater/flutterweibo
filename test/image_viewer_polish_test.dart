import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature, PictureRecorder;

import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/live_photo_hint.dart';
import 'package:flutterweibo/feed/media_save_button.dart';
import 'package:flutterweibo/feed/media_viewer_surface.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';

import 'support/cover_image_client.dart';
import 'video_viewer_test.dart' show TestVideoPlatform;

class _LivePlayer extends TestVideoPlatform {
  final plays = <int>[], pauses = <int>[], seeks = <Duration>[];
  @override
  Future<void> play(int playerId) async => plays.add(playerId);
  @override
  Future<void> pause(int playerId) async => pauses.add(playerId);
  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      seeks.add(position);
}

const _gif = 'https://wx1.sinaimg.cn/large/polish.gif';
const _live = 'https://example.invalid/polish-live.png';
const _images = [
  PostImage(thumbnailUrl: _gif, fullUrl: _gif, width: 30, height: 50),
  PostImage(
      thumbnailUrl: _live,
      fullUrl: _live,
      mediaType: 'livephoto',
      liveVideoUrl: 'https://example.invalid/polish.mov'),
];

final _canvas = find.byType(InteractiveViewer).hitTestable().first;

TransformationController _transform(WidgetTester tester) =>
    tester.widget<InteractiveViewer>(_canvas).transformationController!;

Future<void> _open(WidgetTester tester,
    {ThemeData? theme,
    bool reduceMotion = false,
    ReadingStore? store,
    CoverImageClient? client,
    LivePhotoHintStore? hints,
    bool settle = true}) async {
  debugNetworkImageHttpClientProvider = () => client ?? CoverImageClient();
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: store == null ? child! : ReadingScope(store: store, child: child!),
    ),
    home: Scaffold(body: Builder(builder: (context) {
      return TextButton(
        onPressed: () => Navigator.of(context).push(MediaViewerRoute<void>(
            builder: (_) => ImageViewer(
                images: _images,
                initialIndex: 0,
                hintStore: hints ??
                    LivePhotoHintStore(
                        read: () async => '3', write: (_) async {})))),
        child: const Text('Open'),
      );
    })),
  ));
  await tester.tap(find.text('Open'));
  await tester.pump();
  if (settle) {
    await _waitForDecodedImage(tester);
  }
}

Future<void> _decode(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await tester.pump();
}

Future<void> _waitForDecodedImage(WidgetTester tester,
    {String url = _gif, Finder? page}) async {
  final decoded = find.descendant(
      of: find.byWidgetPredicate(
          (widget) => widget is CachedImage && widget.url == url),
      matching: find.byWidgetPredicate(
          (widget) => widget is RawImage && widget.image != null));
  // The engine decodes images on a real worker outside the test clock.
  for (var attempt = 0; attempt < 25; attempt++) {
    await _decode(tester);
    if ((page == null || page.evaluate().isNotEmpty) &&
        decoded.evaluate().isNotEmpty) {
      break;
    }
  }
  expect(decoded, findsWidgets);
  await tester.pumpAndSettle();
}

Future<void> _doubleTap(WidgetTester tester, Offset position) async {
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tapAt(position);
  await tester.pump();
}

void main() {
  void networkImageTest(String description, WidgetTesterCallback body) {
    testWidgets(description, (tester) async {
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

  networkImageTest('light theme keeps the image counter white', (tester) async {
    await _open(tester, theme: buildAppTheme(Brightness.light));
    final counter = find.text('1 / 2');
    expect(counter, findsOneWidget);
    expect(tester.widget<AppBar>(find.byType(AppBar)).titleTextStyle?.color,
        Colors.white);
    expect(
        DefaultTextStyle.of(tester.element(counter)).style.color, Colors.white);
  });

  networkImageTest(
      'double tap anchors zoom and preserves tap, paging and dismissal',
      (tester) async {
    await _open(tester);
    final origin = tester.getTopLeft(_canvas);
    final point = const Offset(330, 360);
    final controller = _transform(tester);
    await _doubleTap(tester, origin + point);
    await tester.pump(const Duration(milliseconds: 75));
    expect(controller.value.getMaxScaleOnAxis(), inExclusiveRange(1, 2.5));
    await tester.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), closeTo(2.5, .001));
    expect(controller.toScene(point).dx, closeTo(point.dx, .001));
    expect(controller.toScene(point).dy, closeTo(point.dy, .001));
    expect(find.byType(GlassCircleButton).hitTestable(), findsOneWidget);
    await tester.dragFrom(origin + point, const Offset(0, 160));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    expect(controller.toScene(point).dy, isNot(closeTo(point.dy, 1)));
    await _doubleTap(tester, origin + point);
    await tester.pumpAndSettle();
    expect(controller.value.isIdentity(), isTrue);

    await tester.tapAt(origin + point);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(GlassCircleButton).hitTestable(), findsNothing);
    expect(find.text('1 / 2').hitTestable(), findsNothing);
    await tester.tapAt(origin + point);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byType(GlassCircleButton).hitTestable(), findsOneWidget);
    await tester.dragFrom(origin + point, const Offset(-650, 0));
    final secondPage = find.text('2 / 2');
    await _waitForDecodedImage(tester, url: _live, page: secondPage);
    expect(secondPage, findsOneWidget);
    await tester.dragFrom(tester.getCenter(_canvas), const Offset(650, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.dragFrom(tester.getCenter(_canvas), const Offset(0, 230));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsNothing);
  });

  networkImageTest(
      'reduced motion jumps and clamps zoom to fitted image bounds',
      (tester) async {
    await _open(tester, reduceMotion: true);
    final point = tester.getTopLeft(_canvas) + const Offset(130, 140);
    final controller = _transform(tester);
    await _doubleTap(tester, point);
    expect(controller.value.getMaxScaleOnAxis(), 2.5);
    // The square is centered in the 800×600 viewport, starting at x=100.
    expect(controller.value.getTranslation().x, closeTo(-250, .001));
    await _doubleTap(tester, point);
    expect(controller.value.isIdentity(), isTrue);
    await tester.pump(const Duration(milliseconds: 60));
  });

  networkImageTest('two-finger zoom still works alongside double tap',
      (tester) async {
    await _open(tester);
    final center = tester.getCenter(_canvas);
    final controller = _transform(tester);
    final first =
        await tester.startGesture(center - const Offset(60, 0), pointer: 1);
    final second =
        await tester.startGesture(center + const Offset(60, 0), pointer: 2);
    await tester.pump();
    for (var step = 0; step < 3; step++) {
      await first.moveBy(const Offset(-26, 0));
      await second.moveBy(const Offset(26, 0));
      await tester.pump();
    }
    expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.05));
    await second.up();
    await first.up();
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
  });

  networkImageTest('hidden controls do not spend a Live Photo hint',
      (tester) async {
    String? count;
    final hints = LivePhotoHintStore(
        read: () async => count, write: (value) async => count = value);
    await _open(tester, hints: hints);
    await tester.tapAt(tester.getCenter(_canvas));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.dragFrom(tester.getCenter(_canvas), const Offset(-650, 0));
    await tester.pump();
    final pager = tester.widget<PageView>(find.byType(PageView)).controller!;
    for (var frame = 0;
        frame < 12 && pager.position.isScrollingNotifier.value;
        frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(pager.position.isScrollingNotifier.value, isFalse);
    expect(pager.page, 1);
    expect(count, isNull);
    expect(find.text('Live Photo · Touch and hold to play'), findsNothing);
    await tester.tapAt(tester.getCenter(find.byType(PageView)));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 250));
    expect(count, '1');
    expect(find.text('Live Photo · Touch and hold to play'), findsOneWidget);
  });

  networkImageTest(
      'the gallery hides technical text and uses a compact save action',
      (tester) async {
    final store = ReadingStore()..owner.value = '1';
    addTearDown(store.dispose);
    final file = File('/cached/polish.gif');
    store.rememberImageFile('1', _gif, store.generation, file);
    final provider = ReadingFileImage(file, store.imageCacheKey);
    final recorder = PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = Colors.white);
    final picture = recorder.endRecording();
    final decoded = picture.toImageSync(2, 2);
    picture.dispose();
    PaintingBinding.instance.imageCache.putIfAbsent(
        provider,
        () => OneFrameImageStreamCompleter(
            SynchronousFuture(ImageInfo(image: decoded))));
    final gate = Completer<void>();
    final client = CoverImageClient()..gates[_live] = gate;

    await _open(tester, store: store, client: client, settle: false);
    expect(find.text('2×2'), findsNothing);
    expect(find.text('30×50'), findsNothing);
    await _decode(tester);
    await tester.pumpAndSettle();
    expect(tester.widget<Image>(find.byType(Image)).image, provider);
    expect(find.text('Cached'), findsNothing);
    expect(find.text('2×2'), findsNothing);
    expect(tester.widget<Text>(find.text('1 / 2')).style?.fontFeatures,
        contains(const FontFeature.tabularFigures()));
    final save = find.byType(MediaSaveButton);
    expect(save.hitTestable(), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(tester.getCenter(save).dy,
        tester.getCenter(find.byTooltip('More options')).dy);
    await tester.tapAt(tester.getCenter(_canvas));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(save.hitTestable(), findsNothing);
    expect(find.byTooltip('More options').hitTestable(), findsNothing);
    await tester.tapAt(tester.getCenter(_canvas));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.dragFrom(tester.getCenter(_canvas), const Offset(-650, 0));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('Live Photo'), findsOneWidget);
    expect(find.text('Cached'), findsNothing);
    expect(find.text('2×2'), findsNothing);
    gate.complete();
    await _waitForDecodedImage(tester, url: _live, page: find.text('2 / 2'));
  });

  networkImageTest(
      'long pressing a still image opens save and share with hidden HUD',
      (tester) async {
    await _open(tester);
    await tester.tapAt(tester.getCenter(_canvas));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    await tester.longPressAt(tester.getCenter(_canvas));
    await tester.pumpAndSettle();
    expect(find.text('Save to photos'), findsOneWidget);
    expect(find.text('Share image'), findsOneWidget);
  });

  networkImageTest(
      'Live Photo pre-warms on active page, plays on 250ms hold, and releases on swipe',
      (tester) async {
    final previous = VideoPlayerPlatform.instance;
    final player = _LivePlayer();
    VideoPlayerPlatform.instance = player;
    addTearDown(() async {
      VideoPlayerPlatform.instance = previous;
      for (final stream in player.streams.values) {
        await stream.close();
      }
    });

    await _open(tester);
    // Page 0 is a regular image: no decoder created yet.
    expect(player.sources, isEmpty);

    // Swipe to page 1 (Live Photo): background pre-warming creates 1 decoder.
    await tester.dragFrom(tester.getCenter(_canvas), const Offset(-650, 0));
    await _waitForDecodedImage(tester, url: _live, page: find.text('2 / 2'));
    expect(player.sources, hasLength(1));
    expect(player.plays, isEmpty);
    expect(find.byKey(const ValueKey('live-clip-label')), findsOneWidget);
    expect(find.byType(LiveClipPill), findsOneWidget);
    expect(find.byKey(const ValueKey('live-clip-progress')), findsNothing);

    // 250ms long press starts playback immediately on the pre-warmed controller.
    final finger = await tester.startGesture(tester.getCenter(_canvas));
    await tester.pump(const Duration(milliseconds: 260));
    expect(player.plays, hasLength(1));
    await tester.pump(const Duration(milliseconds: 100));
    final videoOpacity = tester
        .widget<Opacity>(find
            .ancestor(
                of: find.byType(VideoPlayer), matching: find.byType(Opacity))
            .first)
        .opacity;
    expect(videoOpacity, 1);

    // Releasing pauses + seeks to 0 without disposing the controller.
    await finger.up();
    await tester.pump(const Duration(milliseconds: 20));
    expect(player.pauses, isNotEmpty);
    expect(player.seeks, contains(Duration.zero));
    expect(player.disposed, isEmpty);

    // Swiping back to page 0 disposes the decoder cleanly.
    await tester.dragFrom(tester.getCenter(_canvas), const Offset(650, 0));
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(player.disposed, contains(1));
  });

  testWidgets(
      'corner LiveClipPill shows a loading spinner and quiet ready state',
      (tester) async {
    Future<void> show(bool loading, bool visible) =>
        tester.pumpWidget(Directionality(
            textDirection: TextDirection.ltr,
            child: LiveClipPill(loading: loading, visible: visible)));

    final spinner = find.byKey(const ValueKey('live-clip-progress'));
    await show(true, true);
    expect(spinner, findsOneWidget);
    expect(tester.getSize(spinner), const Size(12, 12));
    expect(tester.widget<CircularProgressIndicator>(spinner).value, isNull);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.ancestor(of: spinner, matching: find.byType(IgnorePointer)),
        findsWidgets);

    await show(false, true);
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(find.text('LIVE'), findsOneWidget);
  });

  group('ultra-tall long image viewing', () {
    test(
        'helpers compute full-width scale, dynamic maxScale, and top alignment',
        () {
      const viewport = Size(400, 800);
      // Normal 1:1 and 9:16 images do not auto-zoom.
      expect(isUltraTallImage(const Size(1000, 1000), viewport), isFalse);
      expect(isUltraTallImage(const Size(1080, 1920), viewport), isFalse);
      expect(imageMaxScale(const Size(1000, 1000), viewport), 4.0);

      // 1:12 long image needs 6.0x scale to fill viewport width.
      const longSize = Size(100, 1200);
      expect(isUltraTallImage(longSize, viewport), isTrue);
      expect(imageFitWidthScale(longSize, viewport), closeTo(6.0, .001));
      expect(imageMaxScale(longSize, viewport), closeTo(15.0, .001));

      final matrix = buildFitWidthTopTransform(longSize, viewport);
      expect(matrix.getMaxScaleOnAxis(), closeTo(6.0, .001));
      // Fitted rect inside 400x800 is 66.667x800 centered at x=166.667, y=0.
      // Scaled top-left maps (bounds.left, 0) -> (0, 0).
      final topLeft =
          MatrixUtils.transformPoint(matrix, Offset((400 - 800 / 12) / 2, 0));
      expect(topLeft.dx, closeTo(0, .01));
      expect(topLeft.dy, closeTo(0, .01));

      // Extreme 1:30 long image needs 15.0x scale (far beyond old maxScale: 4).
      const extremeSize = Size(100, 3000);
      expect(isUltraTallImage(extremeSize, viewport), isTrue);
      expect(imageFitWidthScale(extremeSize, viewport), closeTo(15.0, .001));
      expect(imageMaxScale(extremeSize, viewport), closeTo(37.5, .001));

      // At fit-width scale (15.0x), horizontal panning is locked and tx stays centered.
      expect(imageCanPanHorizontally(15.0, extremeSize, viewport), isFalse);
      final clampedFit = clampImageTransform(
        Matrix4.identity()
          ..translateByDouble(-2700.0, 20.0, 0, 1)
          ..scaleByDouble(15.0, 15.0, 1, 1),
        extremeSize,
        viewport,
      );
      expect(clampedFit.getTranslation().x, closeTo(-2800.0, .01));
      expect(clampedFit.getTranslation().y, closeTo(0.0, .01));

      final clampedBottom = clampImageTransform(
        Matrix4.identity()
          ..translateByDouble(-2900.0, -12000.0, 0, 1)
          ..scaleByDouble(15.0, 15.0, 1, 1),
        extremeSize,
        viewport,
      );
      expect(clampedBottom.getTranslation().x, closeTo(-2800.0, .01));
      expect(clampedBottom.getTranslation().y, closeTo(-11200.0, .01));

      // Zooming deeper beyond fit-width unlocks bounded horizontal panning.
      expect(imageCanPanHorizontally(20.0, extremeSize, viewport), isTrue);
      final deepFittedLeft = (viewport.width -
              applyBoxFit(BoxFit.contain, extremeSize, viewport)
                  .destination
                  .width) /
          2;
      final deepFittedRight = viewport.width - deepFittedLeft;
      final minTx = viewport.width - deepFittedRight * 20.0;
      final maxTx = -deepFittedLeft * 20.0;
      final clampedDeep = clampImageTransform(
        Matrix4.identity()
          ..translateByDouble(minTx - 50.0, 0, 0, 1)
          ..scaleByDouble(20.0, 20.0, 1, 1),
        extremeSize,
        viewport,
      );
      expect(clampedDeep.getTranslation().x, closeTo(minTx, .01));
      final clampedDeepRight = clampImageTransform(
        Matrix4.identity()
          ..translateByDouble(maxTx + 50.0, 0, 0, 1)
          ..scaleByDouble(20.0, 20.0, 1, 1),
        extremeSize,
        viewport,
      );
      expect(clampedDeepRight.getTranslation().x, closeTo(maxTx, .01));
    });

    networkImageTest(
        'extreme long image opens zoomed to screen width aligned at top and toggles overview on double tap',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const longUrl = 'https://example.invalid/ultra-long.png';
      const longPostImage = PostImage(
        thumbnailUrl: longUrl,
        fullUrl: longUrl,
        width: 100,
        height: 3000,
      );
      final recorder = PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 100, 3000),
        Paint()..color = Colors.white,
      );
      final picture = recorder.endRecording();
      final decoded = picture.toImageSync(100, 3000);
      picture.dispose();
      addTearDown(decoded.dispose);

      debugNetworkImageHttpClientProvider = () => CoverImageClient();

      final provider = NetworkImage(longUrl);
      PaintingBinding.instance.imageCache.putIfAbsent(
        provider,
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: decoded.clone())),
        ),
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: const ImageViewer(images: [longPostImage], initialIndex: 0),
      ));
      await tester.pump();
      await tester.pumpAndSettle();

      final viewer = tester.widget<InteractiveViewer>(_canvas);
      final controller = viewer.transformationController!;
      expect(viewer.maxScale, closeTo(37.5, .01));
      expect(viewer.panEnabled, isTrue);
      expect(viewer.panAxis, PanAxis.vertical);
      expect(controller.value.getMaxScaleOnAxis(), closeTo(15.0, .01));
      expect(controller.value.getTranslation().x, closeTo(-2800.0, .01));
      expect(controller.value.getTranslation().y, closeTo(0, .01));

      // Horizontal drags at fit-width must not pan left or right.
      await tester.dragFrom(tester.getCenter(_canvas), const Offset(160, 0));
      await tester.pumpAndSettle();
      expect(controller.value.getTranslation().x, closeTo(-2800.0, .01));
      await tester.dragFrom(tester.getCenter(_canvas), const Offset(-160, 0));
      await tester.pumpAndSettle();
      expect(controller.value.getTranslation().x, closeTo(-2800.0, .01));

      // Diagonal drag only scrolls vertically while horizontal translation stays locked.
      await tester.dragFrom(tester.getCenter(_canvas), const Offset(100, -180));
      await tester.pumpAndSettle();
      expect(controller.value.getTranslation().x, closeTo(-2800.0, .01));
      expect(controller.value.getTranslation().y, lessThan(-50));

      // Zooming deeper beyond fit-width enables bounded horizontal panning.
      controller.value = Matrix4.identity()
        ..translateByDouble(-3800.0, 0, 0, 1)
        ..scaleByDouble(20.0, 20.0, 1, 1);
      await tester.pumpAndSettle();
      expect(tester.widget<InteractiveViewer>(_canvas).panAxis, PanAxis.free);
      final txBeforeHoriz = controller.value.getTranslation().x;
      await tester.dragFrom(tester.getCenter(_canvas), const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(controller.value.getTranslation().x,
          isNot(closeTo(txBeforeHoriz, 5)));

      // Double tap from zoomed view returns to overview (1.0), then second double tap returns to fit-width.
      await _doubleTap(tester, tester.getCenter(_canvas));
      await tester.pumpAndSettle();
      expect(controller.value.isIdentity(), isTrue);
      expect(tester.widget<InteractiveViewer>(_canvas).panEnabled, isFalse);

      await _doubleTap(tester, tester.getCenter(_canvas));
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(15.0, .01));
      expect(tester.widget<InteractiveViewer>(_canvas).panEnabled, isTrue);
      expect(
          tester.widget<InteractiveViewer>(_canvas).panAxis, PanAxis.vertical);
    });

    networkImageTest(
        'ultra-tall image in multi-image gallery keeps horizontal paging and top-edge dismiss',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const longUrl = 'https://example.invalid/ultra-long-gallery.png';
      const nextUrl = 'https://example.invalid/next-square.png';
      const gallery = [
        PostImage(
          thumbnailUrl: longUrl,
          fullUrl: longUrl,
          width: 100,
          height: 3000,
        ),
        PostImage(
          thumbnailUrl: nextUrl,
          fullUrl: nextUrl,
          width: 400,
          height: 400,
        ),
      ];

      final longRec = PictureRecorder();
      Canvas(longRec).drawRect(
        const Rect.fromLTWH(0, 0, 100, 3000),
        Paint()..color = Colors.white,
      );
      final longPic = longRec.endRecording();
      final longDecoded = longPic.toImageSync(100, 3000);
      longPic.dispose();
      addTearDown(longDecoded.dispose);

      final sqRec = PictureRecorder();
      Canvas(sqRec).drawRect(
        const Rect.fromLTWH(0, 0, 400, 400),
        Paint()..color = Colors.blue,
      );
      final sqPic = sqRec.endRecording();
      final sqDecoded = sqPic.toImageSync(400, 400);
      sqPic.dispose();
      addTearDown(sqDecoded.dispose);

      debugNetworkImageHttpClientProvider = () => CoverImageClient();

      PaintingBinding.instance.imageCache.putIfAbsent(
        const NetworkImage(longUrl),
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: longDecoded.clone())),
        ),
      );
      PaintingBinding.instance.imageCache.putIfAbsent(
        const NetworkImage(nextUrl),
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: sqDecoded.clone())),
        ),
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MediaViewerRoute<void>(
                  builder: (_) => const ImageViewer(
                    images: gallery,
                    initialIndex: 0,
                  ),
                ),
              ),
              child: const Text('Open gallery'),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('Open gallery'));
      await tester.pumpAndSettle();

      // Page 0 opens zoomed to fit-width at top edge, while PageView stays scrollable.
      expect(find.text('1 / 2'), findsOneWidget);
      var pageView = tester.widget<PageView>(find.byType(PageView));
      expect(pageView.physics, isNot(isA<NeverScrollableScrollPhysics>()));
      var controller = _transform(tester);
      expect(controller.value.getMaxScaleOnAxis(), closeTo(15.0, .01));
      expect(controller.value.getTranslation().y, closeTo(0.0, .01));

      // Even a fast single-step horizontal drag (> kPanSlop) reaches PageView
      // instead of getting swallowed by InteractiveViewer.
      final fastSwipe = await tester.startGesture(tester.getCenter(_canvas));
      await fastSwipe.moveBy(const Offset(-240, 0));
      await tester.pump();
      await fastSwipe.up();
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);

      // Swipe back to the ultra-tall slide.
      await tester.dragFrom(tester.getCenter(_canvas), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      controller = _transform(tester);
      expect(controller.value.getMaxScaleOnAxis(), closeTo(15.0, .01));
      expect(controller.value.getTranslation().y, closeTo(0.0, .01));

      // Scroll down vertically: ty drops below 0 and downward drag does NOT dismiss.
      await tester.timedDragFrom(
        tester.getCenter(_canvas),
        const Offset(0, -300),
        const Duration(milliseconds: 200),
      );
      await tester.pumpAndSettle();
      expect(controller.value.getTranslation().y, lessThan(-100));
      await tester.timedDragFrom(
        tester.getCenter(_canvas),
        const Offset(0, 120),
        const Duration(milliseconds: 160),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewer), findsOneWidget);

      // Still mid-scroll at fit-width: horizontal swipe still pages to slide 2.
      await tester.dragFrom(tester.getCenter(_canvas), const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);

      // Return to slide 1 (resets to fit-width top edge).
      await tester.dragFrom(tester.getCenter(_canvas), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      controller = _transform(tester);
      expect(controller.value.getTranslation().y, closeTo(0.0, .01));

      // Zooming deeper beyond fit-width unlocks horizontal pan and locks PageView.
      controller.value = Matrix4.identity()
        ..translateByDouble(-3800.0, 0, 0, 1)
        ..scaleByDouble(20.0, 20.0, 1, 1);
      await tester.pumpAndSettle();
      pageView = tester.widget<PageView>(find.byType(PageView));
      expect(pageView.physics, isA<NeverScrollableScrollPhysics>());

      // Returning to fit-width top unlocks PageView and top-edge swipe-to-dismiss.
      controller.value = buildFitWidthTopTransform(
        const Size(100, 3000),
        const Size(400, 800),
      );
      await tester.pumpAndSettle();
      pageView = tester.widget<PageView>(find.byType(PageView));
      expect(pageView.physics, isNot(isA<NeverScrollableScrollPhysics>()));

      await tester.dragFrom(tester.getCenter(_canvas), const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewer), findsNothing);
    });
  });
}
