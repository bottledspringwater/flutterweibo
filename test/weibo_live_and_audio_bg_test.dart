import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/live_stream_badge.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/feed/weibo_live_api.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/main.dart'
    show runWithCancelableLoading, showUnplayableLinkDialog;
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart'
    show VideoPlayer, VideoPlayerController;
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

  test(
      'weiboLiveIdFromUrl recognizes p/m/query live URLs and rejects invalid ones',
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

  test('recognizes replay links and identifies malformed Weibo live links', () {
    const id = '1022:123456';
    for (final url in [
      'https://weibo.com/l/wblive/replay/$id/',
      'https://m.weibo.cn/l/wblive/m/replay/$id',
      'https://zhibo.weibo.com/room/view?live_id=$id',
      'https://zhibo.weibo.com/?id=$id',
      'https://zhibo.weibo.com/$id',
      'sinaweibo://wblive?live_id=$id',
    ]) {
      expect(weiboLiveIdFromUrl(url), id, reason: url);
      expect(isWeiboLiveUri(Uri.parse(url)), isTrue, reason: url);
    }

    for (final url in [
      'https://weibo.com/l/wblive/p/replay/',
      'https://www.weibo.com/l/wblive/m/show/bad.id',
      'https://weibo.com/l/pc/anchor/live',
      'https://live.weibo.com/',
      'https://zhibo.weibo.com/',
      'sinaweibo://wblive',
    ]) {
      expect(weiboLiveIdFromUrl(url), isNull, reason: url);
      expect(isWeiboLiveUri(Uri.parse(url)), isTrue, reason: url);
    }

    for (final url in [
      'https://weibo.com:444/l/wblive/replay/$id',
      'https://user@zhibo.weibo.com/$id',
      'https://plwb20.live.weibo.com/stream.m3u8',
      'https://weibo.com/u/123456',
    ]) {
      expect(weiboLiveIdFromUrl(url), isNull, reason: url);
      expect(isWeiboLiveUri(Uri.parse(url)), isFalse, reason: url);
    }
    expect(isWeiboLiveUri(null), isFalse);
  });

  test(
      'WeiboLiveApi.fetchRoom resolves live, replay, restricted, and anchor fallback',
      () async {
    final liveApi = WeiboLiveApi(
      getDesktopJson: (uri) async {
        if (uri.path == '/l/pc/anchor/live') return {'data': {}};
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

  group('live room fallback', () {
    final uri = Uri.parse('https://weibo.com/l/wblive/p/replay/1022:123456');

    Future<WeiboLiveRoom> fetch(
      Map<String, dynamic> pc,
      Map<String, dynamic> anchor,
    ) =>
        WeiboLiveApi(
          getDesktopJson: (request) async =>
              request.path == '/l/pc/anchor/live' ? anchor : pc,
        ).fetchRoom('1022:123456', originalUri: uri);

    test('keeps the top-level ended message when replay is unavailable',
        () async {
      final room = await fetch(
        {'ok': 0, 'msg': '直播已结束'},
        {'error_code': 123, 'error_msg': '无法访问'},
      );
      expect(room.state, WeiboLiveState.ended);
      expect(room.message, '直播已结束');
      expect(room.pageUrl, uri.toString());
      expect(room.canPlayNatively, isFalse);
    });

    for (final replay in [
      '',
      'https://www.weibo.com/l/wblive/p/replay/1022:123456',
      'https://m.weibo.cn/l/wblive/invalid',
      'https://live.weibo.com/rooms/replay.HTML',
      'https://zhibo.weibo.com/room?live_id=1022:123456',
    ]) {
      test('status 2 without a media URL is ended ($replay)', () async {
        final room = await fetch(
          {'ok': 0, 'msg': '无法访问'},
          {
            'data': {
              'item': {'status': 2, 'replay_url': replay, 'notice': '暂无回放'},
            },
          },
        );
        expect(room.state, WeiboLiveState.ended);
        expect(room.message, '暂无回放');
        expect(room.streamUrl, isNull);
        expect(room.streamCandidates, isEmpty);
      });
    }

    test('uses an anchor message to break a tie only when PC has none',
        () async {
      final anchor = {'ok': 0, 'message': 'Replay EXPIRED'};
      final room = await fetch({
        'data': {'status': 2},
      }, anchor);
      expect(room.message, 'Replay EXPIRED');

      final pcWithMessage = await fetch({
        'data': {'status': 2, 'msg': '直播已结束'},
      }, anchor);
      expect(pcWithMessage.message, '直播已结束');
    });

    test('a playable anchor replay wins over a restricted PC result', () async {
      final room = await fetch({
        'data': {'status': 1, 'watch_limit': 1},
      }, {
        'data': {
          'item': {'replay_url': 'https://vod.weibo.com/replay.m3u8'},
        },
      });
      expect(room.canPlayNatively, isTrue);
      expect(room.state, WeiboLiveState.replay);
    });
  });

  for (final (room, title, message) in <(WeiboLiveRoom?, String, String)>[
    (
      const WeiboLiveRoom(
        liveId: '1022:123456',
        state: WeiboLiveState.ended,
        title: '测试直播间',
        message: '暂无回放',
      ),
      '直播已结束',
      '「测试直播间」\n暂无回放',
    ),
    (
      const WeiboLiveRoom(liveId: '1022:123456', state: WeiboLiveState.ended),
      '直播已结束',
      '该直播已结束，暂无可播放的回放视频。',
    ),
    (
      const WeiboLiveRoom(
        liveId: '1022:123456',
        state: WeiboLiveState.restricted,
      ),
      '无法播放该直播',
      '该直播受观看权限或付费限制，暂不支持应用内播放。',
    ),
    (
      const WeiboLiveRoom(liveId: '', state: WeiboLiveState.unavailable),
      '无法打开该链接',
      '未能识别或解析该直播链接，可能已失效、无回放或暂不支持应用内打开。',
    ),
    (null, '无法打开该链接', '未能识别该链接内容，暂不支持在应用内直接打开。'),
  ]) {
    testWidgets(
        'link dialog offers cancel and browser for ${room?.state}: $message',
        (tester) async {
      final uri =
          Uri.parse('https://weibo.com/l/wblive/replay/?from=feed#room');
      final opened = <Uri>[];
      late BuildContext context;
      await tester.pumpWidget(buildApp(Scaffold(
        body: Builder(
          builder: (innerContext) {
            context = innerContext;
            return const SizedBox.shrink();
          },
        ),
      )));

      Future<void> show() => showUnplayableLinkDialog(
            context,
            uri: uri,
            liveRoom: room,
            openExternal: (target) async {
              opened.add(target);
              return true;
            },
          );

      final cancelled = show();
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await cancelled;
      expect(opened, isEmpty);

      final confirmed = show();
      await tester.pumpAndSettle();
      await tester.tap(find.text('在系统浏览器中打开'));
      await tester.pumpAndSettle();
      await confirmed;
      expect(opened.single, same(uri));
    });
  }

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

  for (final muted in [true, false]) {
    testWidgets(
        muted
            ? 'Muted video pauses in the background and stays muted on exit'
            : 'Audio-only mode keeps unmuted playback alive and hands off to the audio pill',
        (tester) async {
      VideoPlaybackSettings.resetForTest(
        muteVideo: muted,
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
                    MaterialPageRoute(
                        builder: (_) => const VideoViewer(video: vod)),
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
      expect(nativeVideo.pauseCount,
          muted ? greaterThan(pausesBeforeBg) : equals(pausesBeforeBg));
      expect(nativeVideo.volumes.last, muted ? 0.0 : 1.0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(nativeVideo.volumes.last, muted ? 0.0 : 1.0);
      expect(find.byKey(const ValueKey('floating-audio-pill')),
          muted ? findsNothing : findsOneWidget);
      if (!muted) {
        expect(
            mediaCalls
                .lastWhere((c) => c.method == 'updateNowPlaying')
                .arguments['backgroundAllowed'],
            isTrue);
      }

      FloatingVideoManager.instance.close();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    });
  }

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

  testWidgets(
      'Live stream starts unmuted even when muteVideo is true and never triggers video mute habit prompt',
      (tester) async {
    const liveVideo = PostVideo(
      title: '测试直播间',
      pageUrl: 'https://weibo.com/l/wblive/p/show/1022:999999',
      streamUrl: 'https://plwb20.live.weibo.com/test.m3u8',
      isLive: true,
      liveId: '1022:999999',
    );
    VideoPlaybackSettings.resetForTest(muteVideo: true);
    expect(VideoPlaybackSettings.muteLiveStream.value, isFalse);

    await tester.pumpWidget(buildApp(const VideoViewer(video: liveVideo)));
    await tester.pumpAndSettle();

    expect(nativeVideo.volumes.last, 1.0);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    expect(
      mediaCalls
          .lastWhere((c) => c.method == 'setAudioMixWithOthers')
          .arguments,
      isFalse,
    );
    expect(
        mediaCalls.where((c) => c.method == 'updateNowPlaying'), isNotEmpty);

    await tester.tap(find.byIcon(Icons.volume_up_rounded));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

    await tester
        .pumpWidget(buildApp(const SizedBox.shrink(), navKey: GlobalKey()));
    await tester.pump();
    await tester.pumpWidget(
      buildApp(const VideoViewer(key: ValueKey('live-2'), video: liveVideo)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.volume_up_rounded));
    await tester.pumpAndSettle();
    expect(find.text('已连续静音播放？可开启“视频默认静音播放”'), findsNothing);
    expect(VideoPlaybackSettings.showedMuteVideoHint, isFalse);
  });

  testWidgets(
      'muteLiveStream mutes live streams independently and can be toggled in live more options',
      (tester) async {
    const vod = PostVideo(
      title: '普通视频',
      streamUrl: 'https://f.video.weibocdn.com/sample.mp4',
    );
    const liveVideo = PostVideo(
      title: '测试直播间',
      pageUrl: 'https://weibo.com/l/wblive/p/show/1022:999999',
      streamUrl: 'https://plwb20.live.weibo.com/test.m3u8',
      isLive: true,
      liveId: '1022:999999',
    );
    VideoPlaybackSettings.resetForTest(muteVideo: false, muteLiveStream: true);

    await tester.pumpWidget(buildApp(const VideoViewer(video: vod)));
    await tester.pumpAndSettle();
    expect(nativeVideo.volumes.last, 1.0);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);

    await tester.pumpWidget(
      buildApp(const VideoViewer(key: ValueKey('live-muted'), video: liveVideo)),
    );
    await tester.pumpAndSettle();
    expect(nativeVideo.volumes.last, 0.0);
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    expect(find.text('直播默认静音：已开启'), findsOneWidget);
    await tester.tap(find.text('直播默认静音：已开启'));
    await tester.pumpAndSettle();

    expect(VideoPlaybackSettings.muteLiveStream.value, isFalse);
    expect(find.text('已关闭直播默认静音（默认打开声音）'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    expect(find.text('直播默认静音：已关闭'), findsOneWidget);
  });

  testWidgets(
      'live replay follows muteVideo while active broadcast follows muteLiveStream',
      (tester) async {
    final replayVideo = const WeiboLiveRoom(
      liveId: '1022:1',
      state: WeiboLiveState.replay,
      streamUrl: 'https://vod.weibo.com/replay.m3u8',
    ).toPostVideo();
    final liveBroadcast = const WeiboLiveRoom(
      liveId: '1022:2',
      state: WeiboLiveState.live,
      streamUrl: 'https://plwb20.live.weibo.com/live.m3u8',
    ).toPostVideo();
    VideoPlaybackSettings.resetForTest(muteVideo: true, muteLiveStream: false);

    await tester.pumpWidget(buildApp(VideoViewer(video: replayVideo)));
    await tester.pumpAndSettle();
    expect(nativeVideo.volumes.last, 0.0);
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

    await tester.pumpWidget(
      buildApp(VideoViewer(key: const ValueKey('live-on'), video: liveBroadcast)),
    );
    await tester.pumpAndSettle();
    expect(nativeVideo.volumes.last, 1.0);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
  });

  testWidgets(
      'live stream playback auto-hides top and bottom chrome after 5s and reveals on tap',
      (tester) async {
    const liveVideo = PostVideo(
      title: '自动隐藏直播间',
      pageUrl: 'https://weibo.com/l/wblive/p/show/1022:999999',
      streamUrl: 'https://plwb20.live.weibo.com/test.m3u8',
      isLive: true,
      liveId: '1022:999999',
    );
    await tester.pumpWidget(buildApp(const VideoViewer(video: liveVideo)));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.more_horiz).hitTestable(), findsOneWidget);
    expect(
        find.byKey(const ValueKey('video-live-badge')).hitTestable(),
        findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byIcon(Icons.more_horiz).hitTestable(), findsNothing);
    expect(
        find.byKey(const ValueKey('video-live-badge')).hitTestable(),
        findsNothing);
    expect(find.byType(GlassCircleButton).hitTestable(), findsNothing);
    expect(
      tester
          .widget<VideoPlayer>(find.byType(VideoPlayer))
          .controller
          .value
          .isPlaying,
      isTrue,
    );

    await tester.tapAt(tester.getCenter(find.byType(VideoPlayer)));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.more_horiz).hitTestable(), findsOneWidget);
    expect(
        find.byKey(const ValueKey('video-live-badge')).hitTestable(),
        findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byIcon(Icons.more_horiz).hitTestable(), findsNothing);
    expect(
        find.byKey(const ValueKey('video-live-badge')).hitTestable(),
        findsNothing);
  });

  testWidgets(
      'floating live video window auto-hides controls after 3s on minimize and shows compact LIVE badge',
      (tester) async {
    const liveVideo = PostVideo(
      title: '小窗直播间',
      pageUrl: 'https://weibo.com/l/wblive/p/show/1022:888888',
      streamUrl: 'https://plwb20.live.weibo.com/floating.m3u8',
      isLive: true,
      liveId: '1022:888888',
    );
    await tester.pumpWidget(buildApp(const Scaffold()));
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(liveVideo.streamUrl!),
    );
    await controller.initialize();
    await controller.play();
    FloatingVideoManager.instance.minimize(FloatingVideoSession(
      video: liveVideo,
      controller: controller,
      audioOnly: false,
    ));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(find.byType(LiveStreamBadge), findsNothing);

    await tester.pump(const Duration(seconds: 3, milliseconds: 100));
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    expect(find.byType(LiveStreamBadge), findsOneWidget);

    FloatingVideoManager.instance.close();
    await tester.pumpAndSettle();
  });
}
