import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'video_viewer_test.dart' show TestVideoPlatform;

class _MemoryStore extends ReadingStore {
  Completer<File?>? pending;
  int temporaryRequests = 0;
  @override
  Future<File?> cachedMedia(String uid, String url,
      {void Function(File)? onFound}) async {
    final file = await pending?.future;
    if (file != null) onFound?.call(file);
    return file;
  }

  @override
  Future<File> temporaryMedia(String uid, String job, int generation) async {
    temporaryRequests++;
    throw const HttpException('offline memory store');
  }

  @override
  Future<void> releaseMedia(String job, File? temporary) async {}
}

class _TrackingVideoPlatform extends TestVideoPlatform {
  final plays = <int>[];
  @override
  Future<void> play(int playerId) async => plays.add(playerId);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _MemoryStore store;
  late _TrackingVideoPlatform platform;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    store = _MemoryStore()..owner.value = '1';
    platform = _TrackingVideoPlatform();
    final old = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaSystemControl.channel, (_) async => null);
    addTearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MediaSystemControl.channel, null);
      store.dispose();
      VideoPlayerPlatform.instance = old;
      for (final stream in platform.streams.values) await stream.close();
    });
  });
  Widget app(Widget page) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: ReadingScope(store: store, child: page));
  const image = PostImage(
      thumbnailUrl: 'https://example.invalid/live.jpg',
      fullUrl: 'https://example.invalid/live.jpg',
      liveVideoUrl: 'https://f.video.weibocdn.com/live.mp4',
      mediaType: 'livephoto');
  testWidgets('a failed signed video address can refresh its source once',
      (tester) async {
    var refreshes = 0;
    platform.fail = true;
    await tester.pumpWidget(app(VideoViewer(
        video: const PostVideo(
            title: 'video', streamUrl: 'https://f.video.weibocdn.com/old.mp4'),
        refresh: () async {
          refreshes++;
          platform.fail = false;
          return const PostVideo(
              title: 'video',
              streamUrl: 'https://f.video.weibocdn.com/new.mp4');
        })));
    await tester.pump();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(refreshes, 1);
    expect(platform.sources.last.uri, 'https://f.video.weibocdn.com/new.mp4');
    expect(find.byType(VideoPlayer), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  Future<TestGesture> press(WidgetTester tester) async {
    final target = find.byType(InteractiveViewer);
    final gesture = await tester.startGesture(tester.getCenter(target.first));
    await tester.pump(const Duration(milliseconds: 300));
    return gesture;
  }

  testWidgets('changing owner stops and hides an already playing video',
      (tester) async {
    await tester.pumpWidget(app(const VideoViewer(
        video: PostVideo(
            title: 'video',
            streamUrl: 'https://f.video.weibocdn.com/video.mp4'))));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayer), findsOneWidget);
    store.owner.value = '2';
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayer), findsNothing);
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
    expect(platform.disposed, contains(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'an uncached Live Photo initializes a network player without a download',
      (tester) async {
    await tester
        .pumpWidget(app(const ImageViewer(images: [image], initialIndex: 0)));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 110));
    expect(platform.sources.single.sourceType, DataSourceType.network);
    expect(platform.sources.single.uri, image.liveVideoUrl);
    expect(
        platform.sources.single.httpHeaders['Referer'], 'https://m.weibo.cn/');
    expect(store.temporaryRequests, 0);
  });

  testWidgets('a cached Live Photo initializes a local file player',
      (tester) async {
    final file = File('/cached/live.mp4');
    store.pending = Completer<File?>()..complete(file);
    await tester
        .pumpWidget(app(const ImageViewer(images: [image], initialIndex: 0)));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 110));
    expect(platform.sources.single.sourceType, DataSourceType.file);
    expect(platform.sources.single.uri, file.uri.toString());
    expect(store.temporaryRequests, 0);
  });

  testWidgets('changing owner stops live photo motion too', (tester) async {
    await tester
        .pumpWidget(app(const ImageViewer(images: [image], initialIndex: 0)));
    await tester.pumpAndSettle();
    final gesture = await press(tester);
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayer), findsOneWidget);
    store.owner.value = '2';
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayer), findsNothing);
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
    expect(platform.disposed, contains(1));
    await gesture.up();
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('releasing during cache lookup never starts motion later',
      (tester) async {
    store.pending = Completer<File?>();
    await tester
        .pumpWidget(app(const ImageViewer(images: [image], initialIndex: 0)));
    await tester.pump();
    await tester.pump();
    final gesture = await press(tester);
    await gesture.up();
    store.pending!.complete(null);
    await tester.pumpAndSettle();
    expect(platform.plays, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
