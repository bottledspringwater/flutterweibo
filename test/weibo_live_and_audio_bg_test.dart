import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/feed/weibo_live_api.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/main.dart' show runWithCancelableLoading;
import 'package:material_ui/material_ui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'video_viewer_test.dart' show TestVideoPlatform;

class _RecordingVideoPlatform extends TestVideoPlatform {
  final volumes = <double>[];
  int pauseCount = 0;

  @override
  Future<void> setVolume(int playerId, double volume) async {
    volumes.add(volume);
  }

  @override
  Future<void> pause(int playerId) async {
    pauseCount++;
    await super.pause(playerId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RecordingVideoPlatform nativeVideo;
  late List<MethodCall> mediaCalls;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    VideoPlaybackSettings.resetForTest();
    FloatingVideoManager.instance.close();
    MediaSystemControl.isInPictureInPicture.value = false;
    nativeVideo = _RecordingVideoPlatform();
    VideoPlayerPlatform.instance = nativeVideo;
    mediaCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaSystemControl.channel, (call) async {
      mediaCalls.add(call);
      if (call.method == 'getScreenBrightness') return 0.5;
      if (call.method == 'getSystemVolume') return 0.5;
      if (call.method == 'setScreenBrightness' ||
          call.method == 'setSystemVolume' ||
          call.method == 'enterPictureInPicture') {
        return true;
      }
      return null;
    });
  });

  tearDown(() {
    FloatingVideoManager.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaSystemControl.channel, null);
  });

  Widget buildApp(Widget home, {GlobalKey<NavigatorState>? navKey}) {
    final key = navKey ?? GlobalKey<NavigatorState>();
    return MaterialApp(
      navigatorKey: key,
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) => FloatingVideoHost(
        navigatorKey: key,
        child: child!,
      ),
      home: home,
    );
  }

  test('weiboLiveIdFromUrl recognizes p/m/query live URLs and rejects invalid ones',
      () {
    expect(
      weiboLiveIdFromUrl(
          'https://weibo.com/l/wblive/p/show/1022:2321325373960371437702'),
      '1022:2321325373960371437702',
    );
    expect(
      weiboLiveIdFromUrl(
          'https://weibo.com/l/wblive/m/show/1022:2321325373960371437702?from=feed'),
      '1022:2321325373960371437702',
    );
    expect(
      weiboLiveIdFromUrl(
          'https://weibo.com/l/pc/anchor/live?live_id=1022:2321325373960371437702'),
      '1022:2321325373960371437702',
    );
    expect(
      weiboLiveIdFromUrl('https://evil.example/l/wblive/p/show/1022:123456'),
      isNull,
    );
  });

  test('WeiboLiveApi.fetchRoom resolves live, replay, restricted, and anchor fallback',
      () async {
    final liveApi = WeiboLiveApi(
      getDesktopJson: (uri) async {
        expect(uri.path, '/l/!/2/wblive/room/show_pc_live.json');
        return {
          'data': {
            'status': 1,
            'title': '深夜直播间',
            'cover': '//wx1.sinaimg.cn/large/live.jpg',
            'live_origin_hls_url': 'http://plwb20.live.weibo.com/stream.m3u8',
            'user': {'screenName': '主播A'},
          }
        };
      },
    );
    final liveRoom = await liveApi.fetchRoom('1022:111111');
    expect(liveRoom.state, WeiboLiveState.live);
    expect(liveRoom.canPlayNatively, isTrue);
    expect(liveRoom.streamUrl, 'https://plwb20.live.weibo.com/stream.m3u8');
    final postVideo = liveRoom.toPostVideo();
    expect(postVideo.isLive, isTrue);
    expect(postVideo.liveId, '1022:111111');

    final replayFallbackApi = WeiboLiveApi(
      getDesktopJson: (uri) async {
        if (uri.path == '/l/!/2/wblive/room/show_pc_live.json') {
          return {'data': {}};
        }
        return {
          'data': {
            'item': {
              'status': 3,
              'desc': '昨晚回放',
              'replay_origin_url': 'https://vod.weibo.com/replay.m3u8',
            },
            'user_info': {'screen_name': '主播B'},
          }
        };
      },
    );
    final replayRoom = await replayFallbackApi.fetchRoom('1022:222222');
    expect(replayRoom.state, WeiboLiveState.replay);
    expect(replayRoom.canPlayNatively, isTrue);
    expect(replayRoom.toPostVideo().isLive, isFalse);

    final restrictedApi = WeiboLiveApi(
      getDesktopJson: (_) async => {
        'data': {
          'status': 1,
          'watch_limit': 1,
          'pay_live_status': 0,
        }
      },
    );
    final restricted = await restrictedApi.fetchRoom('1022:333333');
    expect(restricted.state, WeiboLiveState.restricted);
    expect(restricted.canPlayNatively, isFalse);
  });

  testWidgets(
      'VideoViewer live mode hides seekbar/loop/speed and sends isLive metadata',
      (tester) async {
    var fallbackOpened = 0;
    const liveVideo = PostVideo(
      title: '测试直播间',
      pageUrl: 'https://weibo.com/l/wblive/p/show/1022:999999',
      streamUrl: 'https://plwb20.live.weibo.com/test.m3u8',
      isLive: true,
      liveId: '1022:999999',
    );

    await tester.pumpWidget(
      buildApp(
        VideoViewer(
          video: liveVideo,
          onOpenWebFallback: (_) async => fallbackOpened++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('video-live-badge')), findsOneWidget);
    expect(find.text('1.0x'), findsNothing);
    expect(find.byIcon(Icons.repeat_rounded), findsNothing);
    expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsNothing);
    expect(find.byIcon(Icons.picture_in_picture_rounded), findsNothing);
    expect(find.byIcon(Icons.headphones_rounded), findsNothing);
    expect(find.byIcon(Icons.touch_app_outlined), findsNothing);
    expect(find.byIcon(Icons.do_not_touch_outlined), findsNothing);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);

    final nowPlayingCalls =
        mediaCalls.where((c) => c.method == 'updateNowPlaying').toList();
    expect(nowPlayingCalls, isNotEmpty);
    expect(nowPlayingCalls.last.arguments['isLive'], isTrue);

    await tester.tap(find.byIcon(Icons.open_in_browser_rounded));
    await tester.pump();
    expect(fallbackOpened, 1);
  });

  testWidgets(
      'Audio-only mode keeps playback alive in background, suppresses autoPip, and hands off as audio pill',
      (tester) async {
    VideoPlaybackSettings.resetForTest(
      muteVideo: true,
      backgroundPlayback: false,
      autoPipOnBackground: true,
    );
    const vod = PostVideo(
      title: '电台视频',
      streamUrl: 'https://f.video.weibocdn.com/radio.mp4',
    );
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      buildApp(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: GestureDetector(
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => const VideoViewer(video: vod)),
                ),
                child: const Text('打开视频'),
              ),
            ),
          ),
        ),
        navKey: navKey,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开视频'));
    await tester.pumpAndSettle();

    // Configure audio-only on both background exit and page exit via the three-dot menu.
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('退出到后台：'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仅音频播放'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('退出到前一页：'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仅音频播放'));
    await tester.pumpAndSettle();

    expect(
      mediaCalls
          .where((c) => c.method == 'setBackgroundPlaybackEnabled')
          .last
          .arguments,
      isTrue,
    );
    expect(
      mediaCalls
          .where((c) => c.method == 'setAutoPip')
          .last
          .arguments['enabled'],
      isFalse,
    );

    final pausesBeforeBg = nativeVideo.pauseCount;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(nativeVideo.pauseCount, pausesBeforeBg);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    // Return to previous page -> hands off as the compact audio pill, unmutes,
    // and publishes Now Playing with background playback allowed.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(nativeVideo.volumes.last, 1.0);
    expect(find.byKey(const ValueKey('floating-audio-pill')), findsOneWidget);
    expect(
      mediaCalls
          .where((c) => c.method == 'updateNowPlaying')
          .last
          .arguments['backgroundAllowed'],
      isTrue,
    );

    FloatingVideoManager.instance.close();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  });

  testWidgets(
      'runWithCancelableLoading returns result on normal completion and null when user dismisses',
      (tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      buildApp(
        Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    final okFuture = runWithCancelableLoading<String>(
      captured,
      () async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return 'ready';
      },
      message: '加载中',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pumpAndSettle();
    expect(await okFuture, 'ready');

    final cancelledFuture = runWithCancelableLoading<String>(
      captured,
      () => Future<String>.delayed(
        const Duration(milliseconds: 200),
        () => 'late',
      ),
      message: '加载中',
    );
    await tester.pump();
    // Dismiss dialog before work completes -> must return null.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 220));
    expect(await cancelledFuture, isNull);
  });

  test(
      'VideoPlaybackSettings.recordQuickVideoMute prompts after 2 consecutive quick mutes and resets on unmuted streak',
      () {
    VideoPlaybackSettings.resetForTest();
    expect(VideoPlaybackSettings.showedMuteVideoHint, isFalse);

    expect(VideoPlaybackSettings.recordQuickVideoMute(), isFalse);
    VideoPlaybackSettings.resetQuickMuteStreak();
    expect(VideoPlaybackSettings.recordQuickVideoMute(), isFalse);
    expect(VideoPlaybackSettings.recordQuickVideoMute(), isTrue);
    expect(VideoPlaybackSettings.showedMuteVideoHint, isTrue);
    expect(VideoPlaybackSettings.recordQuickVideoMute(), isFalse);

    VideoPlaybackSettings.resetForTest(muteVideo: true);
    expect(VideoPlaybackSettings.recordQuickVideoMute(), isFalse);
    VideoPlaybackSettings.resetForTest();
  });
}
