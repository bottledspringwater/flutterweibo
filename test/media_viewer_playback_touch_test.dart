import 'dart:async';
import 'dart:io';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/feed/media_viewer_surface.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'support/cover_image_client.dart';
import 'video_viewer_test.dart' show TestVideoPlatform;

class _Player extends TestVideoPlatform {
  Completer<void>? initialization;

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    final events = super.videoEventsFor(playerId);
    final pending = initialization;
    return pending == null
        ? events
        : Stream<void>.fromFuture(pending.future).asyncExpand((_) => events);
  }

  final seeks = <Duration>[], plays = <int>[], pauses = <int>[];
  @override
  Future<void> play(int playerId) async => plays.add(playerId);
  @override
  Future<void> pause(int playerId) async => pauses.add(playerId);
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    seeks.add(position);
  }
}

class _PendingStore extends ReadingStore {
  final ready = Completer<File?>();
  @override
  Future<File?> cachedMedia(String uid, String url,
      {void Function(File)? onFound}) async {
    final file = await ready.future;
    if (file != null) onFound?.call(file);
    return file;
  }
}

const _video = PostVideo(
    title: 'Video', streamUrl: 'https://f.video.weibocdn.com/movie.mp4');
Future<void> _open(WidgetTester tester, Widget viewer,
    {ReadingStore? store, bool waitReady = true}) async {
  await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) =>
          store == null ? child! : ReadingScope(store: store, child: child!),
      home: Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context)
                      .push(MediaViewerRoute<void>(builder: (_) => viewer)),
                  child: const Text('open'))))));
  await tester.tap(find.text('open'));
  if (waitReady) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }
  addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
}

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

  TestWidgetsFlutterBinding.ensureInitialized();
  late _Player player;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    final previous = VideoPlayerPlatform.instance;
    player = _Player();
    VideoPlayerPlatform.instance = player;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            MediaSystemControl.channel, (_) async => null);
    addTearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MediaSystemControl.channel, null);
      VideoPlayerPlatform.instance = previous;
      for (final stream in player.streams.values) {
        await stream.close();
      }
    });
  });
  testWidgets(
      'a short drag keeps rebounding when video initialization completes',
      (tester) async {
    final store = _PendingStore()..owner.value = '1';
    addTearDown(store.dispose);
    await _open(tester, const VideoViewer(video: _video),
        store: store, waitReady: false);
    final region = find.byType(MediaViewerGestureRegion);
    final finger = await tester.startGesture(tester.getCenter(region));
    await finger.moveBy(const Offset(0, 40));
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    store.ready.complete(null);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<MediaViewerScaffold>(find.byType(MediaViewerScaffold))
            .controller
            .dragOffset,
        0);
    expect(find.byType(GlassCircleButton).hitTestable(), findsOneWidget);
  });
  testWidgets(
      'video tap toggles chrome and downward close stops playback before transition ends',
      (tester) async {
    await _open(tester, const VideoViewer(video: _video));
    final controller =
        tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller;
    final center = tester.getCenter(find.byType(VideoPlayer));
    await tester.tapAt(center);
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byType(GlassCircleButton).hitTestable(), findsNothing);
    expect(controller.value.isPlaying, true);
    await tester.tapAt(center);
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byType(GlassCircleButton).hitTestable(), findsOneWidget);
    final finger = await tester.startGesture(center);
    await finger.moveBy(const Offset(0, 220));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
        tester
            .widget<MediaViewerScaffold>(find.byType(MediaViewerScaffold))
            .controller
            .dragOffset,
        greaterThan(180));
    await finger.up();
    await tester.pump();
    expect(
        tester
            .widget<MediaViewerScaffold>(find.byType(MediaViewerScaffold))
            .controller
            .closing,
        true);
    expect(controller.value.isPlaying, false);
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    expect(find.byType(VideoViewer), findsNothing);
    expect(player.disposed, contains(1));
  });
  testWidgets(
      'dragging a failed video retry button does not dismiss and retry still works',
      (tester) async {
    player.fail = true;
    await _open(tester, const VideoViewer(video: _video));
    await tester.drag(find.text('重试'), const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(find.byType(VideoViewer), findsOneWidget);
    player.fail = false;
    await tester.tap(find.text('重试'));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayer), findsOneWidget);
  });
  testWidgets('dragging an image retry button does not dismiss the viewer',
      (tester) async {
    await _open(
        tester,
        const ImageViewer(images: [
          PostImage(
              thumbnailUrl: 'https://example.invalid/fail.jpg',
              fullUrl: 'https://example.invalid/fail.jpg')
        ], initialIndex: 0));
    await tester.drag(find.text('图片加载失败，轻点重试'), const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
  });
  testWidgets(
      'video scrubbing stays in the viewer and system back works with hidden chrome',
      (tester) async {
    await _open(tester, const VideoViewer(video: _video));
    await tester.drag(find.byType(VideoProgressIndicator), const Offset(90, 0));
    await tester.pump();
    expect(player.seeks.any((p) => p > Duration.zero), true);
    expect(find.byType(VideoViewer), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.byType(VideoPlayer)));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byType(GlassCircleButton).hitTestable(), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(VideoViewer), findsNothing);
  });

  testWidgets(
      'mixed gallery starts at the chosen video and releases it on swipe',
      (tester) async {
    const still = PostMediaImage(PostImage(
        thumbnailUrl: 'https://example.invalid/mixed.jpg',
        fullUrl: 'https://example.invalid/mixed.jpg'));
    await _open(
        tester,
        const ImageViewer.mixed(
            media: [still, PostMediaVideo(_video), still], initialIndex: 1));
    expect(find.text('2 / 3'), findsOneWidget);
    final controller =
        tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller;
    expect(controller.value.isPlaying, isTrue);
    expect(player.sources.single.uri, _video.streamUrl);

    final page = find.byType(PageView);
    await tester.tapAt(tester.getCenter(page));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byType(VideoProgressIndicator).hitTestable(), findsNothing);
    expect(find.text('2 / 3').hitTestable(), findsNothing);
    await tester.tapAt(tester.getCenter(page));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.byType(VideoProgressIndicator).hitTestable(), findsOneWidget);

    await tester.dragFrom(tester.getCenter(page), const Offset(-640, 0));
    await tester.pumpAndSettle();
    expect(find.text('3 / 3'), findsOneWidget);
    expect(controller.value.isPlaying, isFalse);
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
    expect(player.disposed, contains(1));
    expect(find.byType(VideoPlayer), findsNothing);
  });

  networkImageTest('holding Live Photo and moving a finger does not dismiss it',
      (tester) async {
    const image = PostImage(
        thumbnailUrl: 'https://example.invalid/live.jpg',
        fullUrl: 'https://example.invalid/live.jpg',
        liveVideoUrl: 'https://f.video.weibocdn.com/live.mp4',
        mediaType: 'livephoto');
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                    MediaViewerRoute<void>(
                        builder: (_) => const ImageViewer(
                            images: [image], initialIndex: 0))),
                child: const Text('open')))));
    await tester.runAsync(() => precacheImage(
        const NetworkImage('https://example.invalid/live.jpg'),
        tester.element(find.text('open'))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final finger = await tester
        .startGesture(tester.getCenter(find.byType(InteractiveViewer)));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayer), findsOneWidget);
    await finger.moveBy(const Offset(0, 220));
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.byType(ImageViewer), findsOneWidget);
    expect(_motionOpacity(tester), 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  networkImageTest(
      'a Live Photo is pre-warmed on its active page and replays without reloading',
      (tester) async {
    await _openLive(tester);
    // Pre-warmed before any touch: one decoder, hidden, quiet LIVE tag.
    expect(player.sources, hasLength(1));
    expect(find.byType(VideoPlayer), findsOneWidget);
    expect(_motionOpacity(tester), 0);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-clip-progress')), findsNothing);
    expect(player.plays, isEmpty);

    final finger = await tester
        .startGesture(tester.getCenter(find.byType(InteractiveViewer)));
    // The shortened 250 ms trigger plays long before the old 500 ms one.
    await tester.pump(const Duration(milliseconds: 260));
    expect(player.plays, hasLength(1));
    expect(_motionOpacity(tester), 0,
        reason: 'photo stays until a frame plays');
    await tester.pump(const Duration(milliseconds: 100));
    expect(_motionOpacity(tester), 1);
    await finger.up();
    await tester.pump();
    expect(_motionOpacity(tester), 0);
    await tester.pump(const Duration(milliseconds: 20));
    expect(player.pauses, isNotEmpty);
    expect(player.seeks, contains(Duration.zero));
    expect(player.disposed, isEmpty);

    final again = await tester
        .startGesture(tester.getCenter(find.byType(InteractiveViewer)));
    await tester.pump(const Duration(milliseconds: 260));
    expect(player.plays, hasLength(2));
    expect(player.sources, hasLength(1), reason: 'no second decoder');
    await again.up();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    expect(player.disposed, [1]);
  });

  networkImageTest('a quick tap does not start Live Photo playback',
      (tester) async {
    await _openLive(tester);
    await tester.tapAt(tester.getCenter(find.byType(InteractiveViewer)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(player.plays, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  networkImageTest('the corner pill spins while the network player initializes',
      (tester) async {
    player.initialization = Completer<void>();
    await _openLive(tester);
    final spinner = find.byKey(const ValueKey('live-clip-progress'));
    expect(spinner, findsOneWidget);
    expect(tester.getSize(spinner), const Size(12, 12));
    expect(tester.widget<CircularProgressIndicator>(spinner).value, isNull);
    expect(find.byKey(const ValueKey('live-clip-label')), findsOneWidget);
    expect(find.ancestor(of: spinner, matching: find.byType(IgnorePointer)),
        findsWidgets);
    expect(player.sources.single.sourceType, DataSourceType.network);
    expect(find.byType(VideoPlayer), findsNothing);
    player.initialization!.complete();
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(find.byType(VideoPlayer), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 110));
  });

  testWidgets('LiveClipPill shows a quiet LIVE label once ready',
      (tester) async {
    Future<void> show(bool loading, bool visible) =>
        tester.pumpWidget(Directionality(
            textDirection: TextDirection.ltr,
            child: LiveClipPill(loading: loading, visible: visible)));
    final spinner = find.byKey(const ValueKey('live-clip-progress'));
    await show(true, true);
    expect(find.text('LIVE'), findsOneWidget);
    expect(tester.widget<CircularProgressIndicator>(spinner).value, isNull);
    await show(false, true);
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(find.text('LIVE'), findsOneWidget);
    expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        lessThan(.9));
    await show(false, false);
    expect(tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        0);
  });
}

double _motionOpacity(WidgetTester tester) => tester
    .widget<Opacity>(find
        .ancestor(of: find.byType(VideoPlayer), matching: find.byType(Opacity))
        .first)
    .opacity;

Future<void> _openLive(WidgetTester tester) async {
  const image = PostImage(
      thumbnailUrl: 'https://example.invalid/live.jpg',
      fullUrl: 'https://example.invalid/live.jpg',
      liveVideoUrl: 'https://f.video.weibocdn.com/live.mp4',
      mediaType: 'livephoto');
  await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                  MediaViewerRoute<void>(
                      builder: (_) =>
                          const ImageViewer(images: [image], initialIndex: 0))),
              child: const Text('open')))));
  await tester.runAsync(() => precacheImage(
      const NetworkImage('https://example.invalid/live.jpg'),
      tester.element(find.text('open'))));
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  await tester.pump();
}
