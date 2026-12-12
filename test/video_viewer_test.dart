import 'dart:async';

import 'package:flutterweibo/ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestVideoPlatform platform;
  setUp(() {
    final previous = VideoPlayerPlatform.instance;
    platform = TestVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaSystemControl.channel, (_) async => null);
    addTearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MediaSystemControl.channel, null);
      VideoPlayerPlatform.instance = previous;
      for (final stream in platform.streams.values) {
        await stream.close();
      }
    });
  });

  const video = PostVideo(
      title: '作者的微博视频',
      pageUrl: 'https://video.weibo.com/show?fid=1034:1',
      streamUrl: 'https://f.video.weibocdn.com/sample.mp4?ssig=abc',
      duration: Duration(seconds: 90));

  for (final quoted in [false, true]) {
    testWidgets(
        'loads ${quoted ? "quoted" : "main"} video only on tap and releases it on back',
        (tester) async {
      final post = WeiboPost(
          id: '1',
          author: '作者',
          text: '正文',
          videos: quoted ? [] : [video],
          retweet: quoted
              ? const WeiboPost(
                  id: '2', author: '原作者', text: '原文', videos: [video])
              : null);
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
              body: SingleChildScrollView(child: PostCard(post: post)))));
      expect(find.text(video.title), findsNothing);
      expect(platform.sources, isEmpty,
          reason: 'Scrolling a card must not create or download its video');
      await tester.tap(find.byTooltip('播放视频'));
      await tester.pumpAndSettle();
      expect(find.byType(VideoPlayer), findsOneWidget);
      final controller =
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller;
      expect(controller.value.isPlaying, isTrue);
      expect(platform.sources.single.uri,
          'https://f.video.weibocdn.com/sample.mp4?ssig=abc');
      expect(platform.sources.single.httpHeaders['Referer'],
          'https://m.weibo.cn/');
      await tester.tap(find.byTooltip('暂停'));
      await tester.pump();
      expect(controller.value.isPlaying, isFalse);
      await tester.tap(find.byTooltip('播放'));
      await tester.pump();
      expect(controller.value.isPlaying, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(controller.value.isPlaying, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.tap(find.byType(GlassCircleButton));
      await tester.pumpAndSettle();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
      expect(find.byType(VideoPlayer), findsNothing);
      expect(platform.disposed, contains(1));
    });
  }

  testWidgets('a duplicated video stays in the quote with its playable stream',
      (tester) async {
    const post = WeiboPost(
      id: '1',
      author: '转发者',
      text: '转发',
      videos: [video],
      retweet: WeiboPost(
        id: '2',
        author: '原作者',
        text: '原文',
        videos: [
          PostVideo(
            title: '原视频',
            objectId: '1034:1',
            pageUrl: 'https://weibo.com/tv/show/1034:1',
          ),
        ],
      ),
    );
    await tester.pumpWidget(const MaterialApp(
      locale: Locale('zh'),
      supportedLocales: [Locale('zh')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: SingleChildScrollView(child: PostCard(post: post))),
    ));
    final play = find.byTooltip('播放视频');
    expect(play, findsOneWidget);
    expect(tester.getTopLeft(play).dy,
        greaterThan(tester.getBottomLeft(find.text('原文')).dy));
    await tester.tap(play);
    await tester.pumpAndSettle();
    expect(platform.sources.single.uri, video.streamUrl);
  });

  testWidgets('distinct videos with the same title have two previews in a row',
      (tester) async {
    const other = PostVideo(
      title: '作者的微博视频',
      pageUrl: 'https://video.weibo.com/show?fid=1034:2',
      duration: Duration(seconds: 6),
    );
    await tester.pumpWidget(const MaterialApp(
      locale: Locale('zh'),
      supportedLocales: [Locale('zh')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: SizedBox(
          width: 390,
          child: SingleChildScrollView(
            child: PostCard(
              post: WeiboPost(
                id: '1',
                author: '转发者',
                text: '转发',
                retweet: WeiboPost(
                  id: '2',
                  author: '原作者',
                  text: '原文',
                  videos: [video, other],
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    final play = find.byTooltip('播放视频');
    expect(play, findsNWidgets(2));
    expect(tester.getTopLeft(play.first).dy, tester.getTopLeft(play.last).dy);
    expect(find.text('01:30'), findsOneWidget);
    expect(find.text('00:06'), findsOneWidget);
  });

  testWidgets('failed native video offers retry and the original page',
      (tester) async {
    platform.fail = true;
    await tester.pumpWidget(const MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
            body: SingleChildScrollView(
                child: PostCard(
                    post: WeiboPost(
                        id: '1',
                        author: '作者',
                        text: '正文',
                        videos: [video]))))));
    await tester.tap(find.byTooltip('播放视频'));
    await tester.pumpAndSettle();
    expect(find.text('播放失败，请重试或打开原网页'), findsOneWidget);
    expect(find.text('打开原视频页面'), findsOneWidget);
    platform.fail = false;
    await tester.tap(find.text('重试'));
    // A fast second tap must not leave an extra native player behind.
    await tester.tap(find.text('重试'));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayer), findsOneWidget);
    expect(platform.sources, hasLength(2));
    expect(platform.disposed, contains(1));
    await tester.tap(find.byType(GlassCircleButton));
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
    expect(platform.disposed, contains(2));
  });
  testWidgets(
      'muted video mixes with other audio, skips Now Playing, and toggles loop control',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    VideoPlaybackSettings.resetForTest(muteVideo: true, loopVideo: false);
    final mediaCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      MediaSystemControl.channel,
      (call) async {
        mediaCalls.add(call);
        return null;
      },
    );
    addTearDown(() {
      VideoPlaybackSettings.resetForTest();
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(MediaSystemControl.channel, null);
    });

    const post = WeiboPost(
      id: '10',
      author: '作者',
      text: '静音循环测试',
      videos: [video],
    );
    await tester.pumpWidget(const MaterialApp(
      locale: Locale('zh'),
      supportedLocales: [Locale('zh')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: SingleChildScrollView(child: PostCard(post: post))),
    ));
    await tester.tap(find.byTooltip('播放视频'));
    await tester.pumpAndSettle();

    // Muted start must mix with music and must not hijack Now Playing.
    expect(platform.mixWithOthersCalls, contains(true));
    expect(
      mediaCalls
          .where((c) => c.method == 'setAudioMixWithOthers')
          .map((c) => c.arguments),
      contains(true),
    );
    expect(mediaCalls.where((c) => c.method == 'updateNowPlaying'), isEmpty);
    expect(platform.loopCalls.last, isFalse);

    // Toggling loop control persists and calls setLooping(true).
    await tester.tap(find.byTooltip('开启循环播放'));
    await tester.pumpAndSettle();
    expect(VideoPlaybackSettings.loopVideo.value, isTrue);
    expect(platform.loopCalls.last, isTrue);
    expect(find.byTooltip('关闭循环播放'), findsOneWidget);
    // Let the loop feedback toast dismiss before tapping controls below it.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    // Unmuting disables audio mixing and publishes Now Playing.
    await tester.tap(find.byTooltip('取消静音'));
    await tester.pumpAndSettle();
    expect(
      mediaCalls
          .where((c) => c.method == 'setAudioMixWithOthers')
          .map((c) => c.arguments)
          .last,
      isFalse,
    );
    expect(
        mediaCalls.where((c) => c.method == 'updateNowPlaying'), isNotEmpty);
  });
}

// Replace only the native player boundary; navigation and controllers are real.
class TestVideoPlatform extends VideoPlayerPlatform {
  final sources = <DataSource>[];
  final streams = <int, StreamController<VideoEvent>>{};
  final disposed = <int>[];
  final loopCalls = <bool>[];
  final mixWithOthersCalls = <bool>[];
  bool fail = false;

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    sources.add(options.dataSource);
    final id = sources.length;
    final stream = streams[id] = StreamController<VideoEvent>();
    if (fail) {
      stream
          .addError(PlatformException(code: 'VideoError', message: 'HTTP 403'));
    } else {
      stream.add(VideoEvent(
          eventType: VideoEventType.initialized,
          size: const Size(640, 360),
          duration: const Duration(seconds: 90)));
    }
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => streams[playerId]!.stream;
  @override
  Future<void> dispose(int playerId) async {
    disposed.add(playerId);
  }

  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> setLooping(int playerId, bool looping) async {
    loopCalls.add(looping);
  }

  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {
    mixWithOthersCalls.add(mixWithOthers);
  }
  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
      int playerId, bool preventsDisplaySleepDuringVideoPlayback) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}
