import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart'
    show VideoPlayer, VideoPlayerController;
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/image_viewer.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/post_videos.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/messages/chat_media_bubbles.dart';
import 'package:flutterweibo/reading/media_cache.dart';

import 'video_viewer_test.dart' show TestVideoPlatform;

class _RecordingVideoPlatform extends TestVideoPlatform {
  final volumes = <double>[];
  final events = <String>[];

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {
    await super.setMixWithOthers(mixWithOthers);
    events.add('mix:$mixWithOthers');
  }

  final speeds = <double>[];
  final seeks = <Duration>[];
  final _positions = <int, Duration>{};
  int pauseCount = 0;
  int playCount = 0;
  int disposeCount = 0;

  @override
  Future<void> setVolume(int playerId, double volume) async {
    volumes.add(volume);
    events.add('volume:$volume');
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {
    speeds.add(speed);
  }

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    _positions[playerId] = position;
    seeks.add(position);
    await super.seekTo(playerId, position);
  }

  @override
  Future<Duration> getPosition(int playerId) async =>
      _positions[playerId] ?? Duration.zero;

  @override
  Future<void> play(int playerId) async {
    playCount++;
    events.add('play');
    await super.play(playerId);
  }

  @override
  Future<void> pause(int playerId) async {
    pauseCount++;
    await super.pause(playerId);
  }

  @override
  Future<void> dispose(int playerId) async {
    disposeCount++;
    await super.dispose(playerId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const video = PostVideo(
    title: '测试视频',
    streamUrl: 'https://f.video.weibocdn.com/test-controls.mp4',
  );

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
      if (call.method == 'setAudioMixWithOthers') {
        nativeVideo.events.add('session:${call.arguments}');
      } else if (call.method == 'updateNowPlaying' ||
          call.method == 'clearNowPlaying') {
        nativeVideo.events.add(call.method);
      }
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

  Widget buildApp(Widget home, {GlobalKey<NavigatorState>? navKey}) =>
      MaterialApp(
        navigatorKey: navKey,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => FloatingVideoHost(
          navigatorKey: navKey ?? GlobalKey<NavigatorState>(),
          child: child!,
        ),
        home: home,
      );

  Future<VideoPlayerController> startFloating({
    required bool audioOnly,
  }) async {
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(video.streamUrl!),
    );
    await controller.initialize();
    await controller.play();
    FloatingVideoManager.instance.minimize(FloatingVideoSession(
      video: video,
      controller: controller,
      audioOnly: audioOnly,
    ));
    return controller;
  }

  Future<VideoPlayerController> openFloating(
    WidgetTester tester, {
    required bool audioOnly,
  }) async {
    final controller = await startFloating(audioOnly: audioOnly);
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('a fullscreen video closes the floating session during build',
      (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    const next = PostVideo(
      title: '新视频',
      streamUrl: 'https://f.video.weibocdn.com/next.mp4',
    );
    await tester.pumpWidget(
      buildApp(const Scaffold(), navKey: navigator),
    );
    await openFloating(tester, audioOnly: true);
    expect(find.byKey(const ValueKey('floating-audio-pill')), findsOneWidget);

    unawaited(navigator.currentState!.push<void>(MaterialPageRoute(
      builder: (_) => const VideoViewer(video: next),
    )));
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();

    expect(FloatingVideoManager.instance.session, isNull);
    expect(nativeVideo.disposed, [1]);
    expect(nativeVideo.sources.last.uri, next.streamUrl);
    expect(find.byKey(const ValueKey('floating-audio-pill')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a post video closes floating audio before route build',
      (tester) async {
    const next = PostVideo(
      title: '新视频',
      streamUrl: 'https://f.video.weibocdn.com/next.mp4',
    );
    await tester.pumpWidget(buildApp(
      const Scaffold(body: Center(child: PostVideos(videos: [next]))),
    ));
    await openFloating(tester, audioOnly: true);
    await tester.tap(find.byType(PostVideoCover));

    expect(FloatingVideoManager.instance.session, isNull);
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
    expect(find.byType(VideoViewer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('activating a video slide closes the floating window',
      (tester) async {
    final active = ValueNotifier(false);
    addTearDown(active.dispose);
    const next = PostVideo(
      title: '混合图库视频',
      streamUrl: 'https://f.video.weibocdn.com/gallery.mp4',
    );
    await tester.pumpWidget(buildApp(ValueListenableBuilder<bool>(
      valueListenable: active,
      builder: (_, value, __) => MediaVideoPlayback(video: next, active: value),
    )));
    await openFloating(tester, audioOnly: false);
    expect(find.byKey(const ValueKey('floating-video-window')), findsOneWidget);

    active.value = true;
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();

    expect(FloatingVideoManager.instance.session, isNull);
    expect(nativeVideo.disposed, [1]);
    expect(nativeVideo.sources.last.uri, next.streamUrl);
    expect(tester.takeException(), isNull);
  });

  test('starting and resuming chat voice close floating audio', () async {
    final floating = FloatingVideoManager.instance;
    final voice = ChatVoicePlayback();
    Future<void> toggle() => voice.toggle(
          'voice',
          store: null,
          current: () => true,
          load: (_) async => MediaFileLease(File('/tmp/test-voice.m4a'), () {}),
        );
    try {
      await startFloating(audioOnly: true);
      expect(floating.isActive, isTrue);
      await toggle();
      expect(floating.session, isNull);
      expect(voice.isPlaying('voice'), isTrue);

      await toggle();
      expect(voice.isPlaying('voice'), isFalse);
      await startFloating(audioOnly: true);
      expect(floating.isActive, isTrue);
      await toggle();
      expect(floating.session, isNull);
      expect(voice.isPlaying('voice'), isTrue);
      expect(
        nativeVideo.sources
            .where((source) => source.sourceType == DataSourceType.file),
        hasLength(1),
      );
    } finally {
      await voice.stop();
      voice.dispose();
    }
  });

  for (final autoPlay in [true, false]) {
    testWidgets('muted video configures audio before play (autoPlay=$autoPlay)',
        (tester) async {
      VideoPlaybackSettings.resetForTest(
          muteVideo: true, autoPlayVideo: autoPlay);
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      expect(nativeVideo.mixWithOthersCalls, [true]);
      expect(
          nativeVideo.events,
          containsAllInOrder([
            'session:true',
            'mix:true',
            'volume:0.0',
            'session:true',
          ]));
      expect(nativeVideo.playCount, autoPlay ? 1 : 0);
      if (!autoPlay) {
        await tester
            .tap(find.byKey(const ValueKey('video-center-play-button')));
        await tester.pumpAndSettle();
      }
      expect(nativeVideo.playCount, 1);
      expect(
          nativeVideo.events,
          containsAllInOrder([
            'volume:0.0',
            'session:true',
            'play',
          ]));
      expect(nativeVideo.volumes.last, 0.0);
      expect(mediaCalls.where((c) => c.method == 'updateNowPlaying'), isEmpty);
    });
  }

  testWidgets('mute button synchronizes volume, mixing and Now Playing',
      (tester) async {
    VideoPlaybackSettings.resetForTest(muteVideo: true);
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();

    expect(nativeVideo.volumes, contains(0.0));
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.volume_off_rounded));
    await tester.pumpAndSettle();

    expect(nativeVideo.volumes.last, 1.0);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    expect(
        nativeVideo.events,
        containsAllInOrder([
          'mix:false',
          'session:false',
          'volume:1.0',
          'updateNowPlaying',
        ]));

    nativeVideo.events.clear();
    await tester.tap(find.byIcon(Icons.volume_up_rounded));
    await tester.pumpAndSettle();
    expect(nativeVideo.mixWithOthersCalls, [true, false, true]);
    expect(
        nativeVideo.events,
        containsAllInOrder([
          'volume:0.0',
          'mix:true',
          'session:true',
          'clearNowPlaying',
        ]));
    expect(nativeVideo.events, isNot(contains('updateNowPlaying')));
  });

  testWidgets('raising the right-edge volume restores audio and Now Playing',
      (tester) async {
    VideoPlaybackSettings.resetForTest(muteVideo: true);
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();
    nativeVideo.events.clear();

    final rect =
        tester.getRect(find.byKey(const ValueKey('video-gesture-surface')));
    final drag = await tester.startGesture(
      Offset(rect.right - rect.width * .15, rect.center.dy),
    );
    await drag.moveBy(const Offset(0, -30));
    await drag.moveBy(const Offset(0, -50));
    await drag.up();
    await tester.pumpAndSettle();

    expect(
        nativeVideo.events,
        containsAllInOrder([
          'mix:false',
          'session:false',
          'volume:1.0',
          'updateNowPlaying',
        ]));
    expect(nativeVideo.mixWithOthersCalls, [true, false]);
  });

  testWidgets('disabling gesture controls blocks edge drags and 2x boost',
      (tester) async {
    VideoPlaybackSettings.resetForTest(gesturesEnabled: false);
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();

    final surface = find.byKey(const ValueKey('video-gesture-surface'));
    final rect = tester.getRect(surface);

    // Edge drag should NOT trigger system brightness/volume changes.
    final drag = await tester
        .startGesture(Offset(rect.left + rect.width * .15, rect.top + 80));
    await drag.moveBy(const Offset(0, 140));
    await drag.up();
    await tester.pump();
    expect(
      mediaCalls.where((c) =>
          c.method == 'setScreenBrightness' || c.method == 'setSystemVolume'),
      isEmpty,
    );

    // Long press should NOT trigger 2x speed boost.
    final press = await tester.startGesture(rect.center);
    await tester.pump(const Duration(milliseconds: 650));
    expect(find.text('2.0x 倍速播放中'), findsNothing);
    expect(find.byIcon(Icons.fast_forward_rounded), findsNothing);
    await press.cancel();
    await tester.pump();

    // Player chrome should NOT expose standalone PiP, floating, audio-only,
    // or gesture toggle buttons.
    expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsNothing);
    expect(find.byIcon(Icons.picture_in_picture_rounded), findsNothing);
    expect(find.byIcon(Icons.headphones_rounded), findsNothing);
    expect(find.byIcon(Icons.touch_app_outlined), findsNothing);
    expect(find.byIcon(Icons.do_not_touch_outlined), findsNothing);

    // Tapping the gesture option inside the three-dot menu re-enables gestures.
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.text('手势控制：已关闭'));
    await tester.pumpAndSettle();
    expect(VideoPlaybackSettings.gesturesEnabled.value, isTrue);
    expect(find.byIcon(Icons.touch_app_outlined), findsNothing);
  });

  testWidgets(
      'selecting auto floating on exit page hands off without disposing on pop',
      (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      buildApp(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: GestureDetector(
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => const VideoViewer(video: video)),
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

    expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsNothing);
    expect(find.byIcon(Icons.picture_in_picture_rounded), findsNothing);
    expect(find.byIcon(Icons.headphones_rounded), findsNothing);

    // Configure page-exit behavior via the three-dot menu.
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('退出到前一页：'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自动悬浮窗播放'));
    await tester.pumpAndSettle();
    expect(VideoPlaybackSettings.pageExitBehavior.value,
        VideoExitBehavior.floatingWindow);

    // Returning to the previous page hands off into the in-app floating window.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(FloatingVideoManager.instance.isActive, isTrue);
    expect(find.byKey(const ValueKey('floating-video-window')), findsOneWidget);
    expect(find.byIcon(Icons.open_in_full_rounded), findsNothing);
    expect(find.byIcon(Icons.headphones_rounded), findsNothing);
    expect(find.byIcon(Icons.picture_in_picture_rounded), findsNothing);
    // Controller was handed off, NOT disposed!
    expect(nativeVideo.disposeCount, 0);

    // Close the floating window cleanly.
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
    expect(FloatingVideoManager.instance.isActive, isFalse);
    expect(find.byKey(const ValueKey('floating-video-window')), findsNothing);
    expect(nativeVideo.disposeCount, 1);
  });

  testWidgets(
      'background exit audio-only keeps playback alive while off pauses on backgrounding',
      (tester) async {
    VideoPlaybackSettings.resetForTest(
        backgroundExitBehavior: VideoExitBehavior.audioOnly);
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();

    final pausesBefore = nativeVideo.pauseCount;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(nativeVideo.pauseCount, pausesBefore);

    // When disabled, going to background pauses playback.
    await VideoPlaybackSettings.setBackgroundExitBehavior(VideoExitBehavior.off);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(nativeVideo.pauseCount, greaterThan(pausesBefore));
  });

  testWidgets(
      'selecting background auto floating via three-dot syncs setAutoPip and pauses if PiP closes while backgrounded',
      (tester) async {
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('退出到后台：'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自动悬浮窗播放'));
    await tester.pumpAndSettle();

    expect(VideoPlaybackSettings.backgroundExitBehavior.value,
        VideoExitBehavior.floatingWindow);
    final autoPipCalls =
        mediaCalls.where((c) => c.method == 'setAutoPip').toList();
    expect(autoPipCalls, isNotEmpty);
    expect(autoPipCalls.last.arguments['enabled'], isTrue);
    expect(autoPipCalls.last.arguments['isPlaying'], isTrue);

    final pausesBefore = nativeVideo.pauseCount;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(nativeVideo.pauseCount, pausesBefore);

    // Simulating OS PiP starting and user closing PiP while still backgrounded
    // pauses playback cleanly.
    MediaSystemControl.isInPictureInPicture.value = true;
    await tester.pump();
    MediaSystemControl.isInPictureInPicture.value = false;
    await tester.pump();
    expect(nativeVideo.pauseCount, greaterThan(pausesBefore));
  });

  testWidgets(
      'default autoPlayVideo plays on open and hides center play button',
      (tester) async {
    VideoPlaybackSettings.resetForTest();
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();

    expect(nativeVideo.playCount, 1);
    expect(find.byKey(const ValueKey('video-center-play-button')), findsNothing);
  });

  testWidgets(
      'disabling autoPlayVideo waits for manual play without hijacking audio',
      (tester) async {
    VideoPlaybackSettings.resetForTest(autoPlayVideo: false);
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();

    expect(nativeVideo.playCount, 0);
    expect(nativeVideo.mixWithOthersCalls, [true]);
    expect(
      mediaCalls.where((c) =>
          c.method == 'updateNowPlaying' ||
          c.method == 'setAudioMixWithOthers'),
      isEmpty,
    );
    final centerPlay = find.byKey(const ValueKey('video-center-play-button'));
    expect(centerPlay, findsOneWidget);

    await tester.tap(centerPlay);
    await tester.pumpAndSettle();

    expect(nativeVideo.playCount, 1);
    expect(centerPlay, findsNothing);
    expect(nativeVideo.mixWithOthersCalls, [true, false]);
    expect(
        nativeVideo.events,
        containsAllInOrder([
          'mix:true',
          'mix:false',
          'session:false',
          'play',
        ]));
    expect(
      mediaCalls.where((c) => c.method == 'setAudioMixWithOthers'),
      isNotEmpty,
    );
    expect(
      mediaCalls.where((c) => c.method == 'updateNowPlaying'),
      isNotEmpty,
    );
  });

  testWidgets(
      'FloatingVideoHost keeps InheritedWidget dependents mounted across minimize, audio-only, and expand transitions',
      (tester) async {
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navKey,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => FloatingVideoHost(
          navigatorKey: navKey,
          child: _ProbeInheritedScope(child: child!),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              _ProbeInheritedScope.of(context);
              return Center(
                child: GestureDetector(
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => const VideoViewer(video: video),
                    ),
                  ),
                  child: const Text('打开视频'),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开视频'));
    await tester.pumpAndSettle();

    // Select audio-only on page exit and pop back to verify handoff into
    // the compact audio pill, then expand back to fullscreen video.
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('退出到前一页：'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仅音频播放'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(FloatingVideoManager.instance.isActive, isTrue);
    expect(find.byKey(const ValueKey('floating-audio-pill')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap audio pill to expand back to fullscreen video.
    final controller = FloatingVideoManager.instance.session!.controller;
    await tester.tap(find.byKey(const ValueKey('floating-audio-pill')));
    await tester.pumpAndSettle();
    expect(FloatingVideoManager.instance.isActive, isFalse);
    expect(find.byType(VideoViewer), findsOneWidget);
    expect(find.byType(VideoPlayer), findsOneWidget);
    expect(tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
        same(controller));
    expect(nativeVideo.disposed, isEmpty);
    expect(tester.takeException(), isNull);

    // Switch page exit to auto floating window, pop back, and close cleanly.
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('退出到前一页：'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自动悬浮窗播放'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(FloatingVideoManager.instance.isActive, isTrue);
    expect(find.byKey(const ValueKey('floating-video-window')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(FloatingVideoManager.instance.isActive, isFalse);
    expect(tester.takeException(), isNull);
  });

  for (final audioOnly in [false, true]) {
    final player = audioOnly ? 'audio pill' : 'video window';
    testWidgets('floating $player defaults to bottom-left and collapses',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(buildApp(const Scaffold(), navKey: navKey));
      final controller = await openFloating(tester, audioOnly: audioOnly);
      final window = find.byKey(const ValueKey('floating-video-window'));
      final handle = find.byKey(const ValueKey('floating-collapsed-handle'));
      final screen = tester.getSize(find.byType(FloatingVideoHost));
      final pauses = nativeVideo.pauseCount;

      expect(tester.getRect(window).left, 12);
      expect(tester.getRect(window).bottom, screen.height - 76);
      expect(find.byIcon(Icons.open_in_full_rounded), findsNothing);

      await tester.tap(find.byKey(const ValueKey('floating-collapse-button')));
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(tester.getRect(handle).left, 0);
      expect(nativeVideo.disposeCount, 0);
      expect(nativeVideo.pauseCount, pauses);
      expect(controller.value.isPlaying, isTrue);
      expect(find.byType(VideoPlayer, skipOffstage: false),
          audioOnly ? findsNothing : findsOneWidget);

      await tester.tap(handle);
      await tester.pumpAndSettle();
      expect(handle, findsNothing);
      expect(tester.getRect(window).left, 12);
      expect(nativeVideo.disposeCount, 0);
      expect(nativeVideo.pauseCount, pauses);

      await tester.tap(window);
      await tester.pumpAndSettle();
      expect(find.byType(VideoViewer), findsOneWidget);
      expect(FloatingVideoManager.instance.isActive, isFalse);
    });
  }

  testWidgets('dragged audio pill restores its top-right dock after reload',
      (tester) async {
    await tester.pumpWidget(buildApp(const Scaffold()));
    await openFloating(tester, audioOnly: true);
    final pill = find.byKey(const ValueKey('floating-audio-pill'));
    final screen = tester.getSize(find.byType(FloatingVideoHost));

    final drag = await tester.startGesture(tester.getCenter(pill));
    await drag.moveBy(const Offset(24, -24));
    await drag.moveTo(const Offset(670, 95));
    await drag.up();
    await tester.pumpAndSettle();

    final docked = tester.getRect(pill);
    expect(docked.right, screen.width - 12);
    final saved = VideoPlaybackSettings.floatingPosition.value;
    expect(saved.dockedLeft, isFalse);
    expect(saved.verticalFraction, lessThan(.5));

    FloatingVideoManager.instance.close();
    await tester.pumpAndSettle();
    VideoPlaybackSettings.resetForTest();
    await VideoPlaybackSettings.load();
    expect(VideoPlaybackSettings.floatingPosition.value.dockedLeft, isFalse);
    expect(VideoPlaybackSettings.floatingPosition.value.verticalFraction,
        closeTo(saved.verticalFraction, .00005));

    await openFloating(tester, audioOnly: true);
    expect(tester.getRect(pill).right, screen.width - 12);
    expect(tester.getRect(pill).top, closeTo(docked.top, .05));
    FloatingVideoManager.instance.close();
    await tester.pumpAndSettle();
  });

  testWidgets(
      'skips redundant 1.0x setPlaybackSpeed on startup and applies non-default speeds',
      (tester) async {
    VideoPlaybackSettings.resetForTest(autoPlayVideo: false);
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();

    expect(nativeVideo.playCount, 0);
    expect(nativeVideo.speeds, isEmpty);

    await tester.tap(find.byKey(const ValueKey('video-center-play-button')));
    await tester.pumpAndSettle();

    expect(nativeVideo.playCount, 1);
    expect(nativeVideo.speeds, [1.0]);

    await tester.tap(find.text('1.0x'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.5x'));
    await tester.pumpAndSettle();

    expect(nativeVideo.speeds, [1.0, 1.5]);
  });

  testWidgets(
      'awaits setAudioMixWithOthers before creating or starting native playback',
      (tester) async {
    Completer<void>? mixGate = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MediaSystemControl.channel, (call) async {
      mediaCalls.add(call);
      final gate = mixGate;
      if (call.method == 'setAudioMixWithOthers' &&
          gate != null &&
          !gate.isCompleted) {
        await gate.future;
      }
      if (call.method == 'getScreenBrightness') return 0.5;
      if (call.method == 'getSystemVolume') return 0.5;
      if (call.method == 'setScreenBrightness' ||
          call.method == 'setSystemVolume' ||
          call.method == 'enterPictureInPicture') {
        return true;
      }
      return null;
    });

    VideoPlaybackSettings.resetForTest(autoPlayVideo: true);
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pump();

    expect(
      mediaCalls.where((c) => c.method == 'setAudioMixWithOthers'),
      hasLength(1),
    );
    expect(nativeVideo.sources, isEmpty);
    expect(nativeVideo.playCount, 0);

    mixGate.complete();
    mixGate = null;
    await tester.pumpAndSettle();

    expect(nativeVideo.sources, hasLength(1));
    expect(nativeVideo.playCount, 1);

    // Manual start must also await setAudioMixWithOthers before calling play().
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    mediaCalls.clear();
    nativeVideo.playCount = 0;

    VideoPlaybackSettings.resetForTest(autoPlayVideo: false);
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();
    expect(nativeVideo.playCount, 0);

    mixGate = Completer<void>();
    await tester.tap(find.byKey(const ValueKey('video-center-play-button')));
    await tester.pump();

    expect(
      mediaCalls.where((c) => c.method == 'setAudioMixWithOthers'),
      hasLength(1),
    );
    expect(nativeVideo.playCount, 0);

    mixGate.complete();
    mixGate = null;
    await tester.pumpAndSettle();

    expect(nativeVideo.playCount, 1);
  });

  testWidgets(
      'FloatingVideoManager.close notifies host before disposing controller',
      (tester) async {
    await tester.pumpWidget(buildApp(const Scaffold()));
    await openFloating(tester, audioOnly: false);
    expect(find.byKey(const ValueKey('floating-video-window')), findsOneWidget);

    final disposedBeforeClose = nativeVideo.disposeCount;
    FloatingVideoManager.instance.close();
    expect(nativeVideo.disposeCount, disposedBeforeClose);
    await tester.pump();
    expect(find.byKey(const ValueKey('floating-video-window')), findsNothing);
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
    expect(nativeVideo.disposeCount, greaterThan(disposedBeforeClose));
    expect(tester.takeException(), isNull);
  });

  group('Long-press 2.0x slide-up lock', () {
    List<String> recordHaptics() {
      final haptics = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments as String);
        }
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      return haptics;
    }

    testWidgets('sliding up past threshold and releasing locks 2.0x playback',
        (tester) async {
      final haptics = recordHaptics();
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();
      expect(find.text('1.0x'), findsOneWidget);

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final press = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('2.0x 倍速播放中'), findsOneWidget);
      expect(find.text('上滑锁定倍速'), findsOneWidget);
      expect(find.byIcon(Icons.keyboard_arrow_up_rounded), findsOneWidget);
      expect(nativeVideo.speeds.last, 2.0);
      expect(haptics.last, 'HapticFeedbackType.mediumImpact');

      // Drag upward past _boostLockDistance (56px) to arm the lock.
      await press.moveBy(const Offset(0, -70));
      await tester.pump();
      expect(find.text('松手锁定 2.0x 倍速'), findsOneWidget);
      expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
      expect(haptics.last, 'HapticFeedbackType.selectionClick');

      // Releasing while armed locks 2.0x and shows transient locked HUD.
      await press.up();
      await tester.pump();
      expect(nativeVideo.speeds.last, 2.0);
      expect(find.text('2.0x 倍速播放中'), findsNothing);
      expect(find.text('已锁定 2.0x 倍速'), findsOneWidget);
      expect(find.byKey(const ValueKey('video-boost-locked-hud')), findsOneWidget);
      expect(find.text('2.0x'), findsOneWidget);
      expect(haptics.last, 'HapticFeedbackType.lightImpact');

      // Locked HUD auto-dismisses after 1.4s while playback remains locked at 2.0x.
      await tester.pump(const Duration(milliseconds: 1450));
      expect(find.text('已锁定 2.0x 倍速'), findsNothing);
      expect(find.text('2.0x'), findsOneWidget);
      expect(nativeVideo.speeds.last, 2.0);

      // Selecting 1.0x from speed sheet unlocks back to 1.0x.
      await tester.tap(find.text('2.0x'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.0x').last);
      await tester.pumpAndSettle();
      expect(nativeVideo.speeds.last, 1.0);
      expect(find.text('1.0x'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'sliding up then sliding back down disarms lock and restores base speed',
        (tester) async {
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      // Switch base speed to 1.25x first.
      await tester.tap(find.text('1.0x'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.25x'));
      await tester.pumpAndSettle();
      expect(nativeVideo.speeds.last, 1.25);

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final press = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 600));
      await press.moveBy(const Offset(0, -70));
      await tester.pump();
      expect(find.text('松手锁定 2.0x 倍速'), findsOneWidget);

      // Slide back down below _boostLockReleaseDistance (36px).
      await press.moveBy(const Offset(0, 50));
      await tester.pump();
      expect(find.text('上滑锁定倍速'), findsOneWidget);
      expect(find.text('松手锁定 2.0x 倍速'), findsNothing);

      await press.up();
      await tester.pump();
      expect(nativeVideo.speeds.last, 1.25);
      expect(find.text('1.25x'), findsOneWidget);
      expect(find.text('已锁定 2.0x 倍速'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancelling a long-press while armed does not lock 2.0x speed',
        (tester) async {
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final press = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 600));
      await press.moveBy(const Offset(0, -70));
      await tester.pump();
      expect(find.text('松手锁定 2.0x 倍速'), findsOneWidget);

      await press.cancel();
      await tester.pump();
      expect(nativeVideo.speeds.last, 1.0);
      expect(find.text('1.0x'), findsOneWidget);
      expect(find.text('已锁定 2.0x 倍速'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides slide-up lock hint when base speed is already 2.0x',
        (tester) async {
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('1.0x'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2.0x'));
      await tester.pumpAndSettle();
      expect(nativeVideo.speeds.last, 2.0);

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final press = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('2.0x 倍速播放中'), findsOneWidget);
      expect(find.text('上滑锁定倍速'), findsNothing);
      expect(find.byKey(const ValueKey('video-boost-lock-hint')), findsNothing);

      await press.moveBy(const Offset(0, -70));
      await tester.pump();
      expect(find.text('松手锁定 2.0x 倍速'), findsNothing);

      await press.up();
      await tester.pump();
      expect(nativeVideo.speeds.last, 2.0);
      expect(find.text('已锁定 2.0x 倍速'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'largely horizontal drag while holding does not falsely arm 2.0x lock',
        (tester) async {
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final press = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 600));
      await press.moveBy(const Offset(140, -60));
      await tester.pump();
      expect(find.text('上滑锁定倍速'), findsOneWidget);
      expect(find.text('松手锁定 2.0x 倍速'), findsNothing);

      await press.up();
      await tester.pump();
      expect(nativeVideo.speeds.last, 1.0);
      expect(find.text('1.0x'), findsOneWidget);
      expect(find.text('已锁定 2.0x 倍速'), findsNothing);
      expect(tester.takeException(), isNull);
    });
    testWidgets(
        'auto-hides controls after 5s, resets on interaction, and stays visible when paused',
        (tester) async {
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      expect(find.text('1.0x').hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('1.0x').hitTestable(), findsOneWidget);

      // Control interaction resets the 5s auto-hide countdown.
      await tester.tap(find.byIcon(Icons.volume_up_rounded));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('1.0x').hitTestable(), findsOneWidget);

      await tester.pump(const Duration(seconds: 2, milliseconds: 200));
      expect(find.text('1.0x').hitTestable(), findsNothing);
      expect(find.byIcon(Icons.more_horiz).hitTestable(), findsNothing);

      // Tapping reveals controls; pausing cancels auto-hide indefinitely.
      await tester.tapAt(tester.getCenter(find.byType(VideoPlayer)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byTooltip('暂停').hitTestable(), findsOneWidget);

      await tester.tap(find.byTooltip('暂停'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
      expect(find.byTooltip('播放').hitTestable(), findsOneWidget);
      expect(find.text('1.0x').hitTestable(), findsOneWidget);

      // Resuming re-arms the 5s auto-hide timer.
      await tester.tap(find.byTooltip('播放'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5, milliseconds: 200));
      expect(find.text('1.0x').hitTestable(), findsNothing);
    });

    testWidgets(
        'mixed gallery video auto-hides playback chrome and cancels timer when swiping away',
        (tester) async {
      await tester.pumpWidget(
        buildApp(
          const ImageViewer.mixed(
            media: [
              PostMediaVideo(video),
              PostMediaVideo(PostVideo(
                  title: '视频2',
                  streamUrl: 'https://f.video.weibocdn.com/second.mp4')),
            ],
            initialIndex: 0,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1.0x').hitTestable(), findsOneWidget);

      await tester.pump(const Duration(seconds: 5, milliseconds: 200));
      expect(find.text('1.0x').hitTestable(), findsNothing);
      expect(find.text('1 / 2').hitTestable(), findsNothing);
    });
  });

  group('Refined video long-press & multi-tap seek gestures', () {
    testWidgets(
        'accumulates +10s/+20s/+30s and -10s/-20s on continuous taps without flickering controls',
        (tester) async {
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final rect = tester.getRect(surface);
      final right = Offset(rect.left + rect.width * .82, rect.center.dy);
      final left = Offset(rect.left + rect.width * .18, rect.center.dy);

      expect(find.text('1.0x').hitTestable(), findsOneWidget);

      // Double-tap right -> +10s without hiding controls.
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(right);
      await tester.pump();
      expect(nativeVideo.seeks.last, const Duration(seconds: 10));
      expect(find.text('+10 秒'), findsOneWidget);
      expect(find.byIcon(Icons.fast_forward_rounded), findsOneWidget);
      expect(find.text('1.0x').hitTestable(), findsOneWidget);

      // Single 3rd tap within 650ms immediately accumulates to +20s.
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tapAt(right);
      await tester.pump();
      expect(nativeVideo.seeks.last, const Duration(seconds: 20));
      expect(find.text('+20 秒'), findsOneWidget);

      // Single 4th tap accumulates to +30s.
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tapAt(right);
      await tester.pump();
      expect(nativeVideo.seeks.last, const Duration(seconds: 30));
      expect(find.text('+30 秒'), findsOneWidget);

      // Tapping left resets right streak cleanly instead of jumping on 1 tap.
      final seeksAfterRightStreak = nativeVideo.seeks.length;
      await tester.tapAt(left);
      await tester.pump(const Duration(milliseconds: 70));
      expect(find.text('+30 秒'), findsNothing);
      expect(nativeVideo.seeks.length, seeksAfterRightStreak);
      await tester.tapAt(left);
      await tester.pump();
      final player =
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller;
      await player.seekTo(const Duration(seconds: 40));
      // Expire right streak and test continuous left -10s -> -20s.
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tapAt(left);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(left);
      await tester.pump();
      expect(nativeVideo.seeks.last, const Duration(seconds: 30));
      expect(find.text('−10 秒'), findsOneWidget);
      expect(find.byIcon(Icons.fast_rewind_rounded), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 120));
      await tester.tapAt(left);
      await tester.pump();
      expect(nativeVideo.seeks.last, const Duration(seconds: 20));
      expect(find.text('−20 秒'), findsOneWidget);

      // Idle 700ms clears streak HUD.
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('−20 秒'), findsNothing);
    });

    testWidgets(
        'long-press at 320ms clears visible controls and restores visibility state on release',
        (tester) async {
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      expect(find.text('1.0x').hitTestable(), findsOneWidget);

      // Holding for 350ms activates 2.0x boost and hides controls.
      final press1 = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('2.0x 倍速播放中'), findsOneWidget);
      expect(find.text('1.0x').hitTestable(), findsNothing);

      // Releasing restores previously visible controls.
      await press1.up();
      await tester.pumpAndSettle();
      expect(find.text('2.0x 倍速播放中'), findsNothing);
      expect(find.text('1.0x').hitTestable(), findsOneWidget);

      // Wait 5.2s for auto-hide so controls are hidden, then long-press again.
      await tester.pump(const Duration(seconds: 5, milliseconds: 200));
      expect(find.text('1.0x').hitTestable(), findsNothing);

      final press2 = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('2.0x 倍速播放中'), findsOneWidget);
      await press2.up();
      await tester.pumpAndSettle();
      expect(find.text('1.0x').hitTestable(), findsNothing);
    });

    testWidgets(
        'paused long-press previews at 2.0x, pauses on release, or keeps playing if locked',
        (tester) async {
      VideoPlaybackSettings.resetForTest(autoPlayVideo: false);
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      final player =
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller;
      final initialPauses = nativeVideo.pauseCount;
      expect(nativeVideo.playCount, 0);
      expect(player.value.isPlaying, isFalse);
      expect(find.byKey(const ValueKey('video-center-play-button')),
          findsOneWidget);

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final preview = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('2.0x 倍速播放中'), findsOneWidget);
      expect(nativeVideo.playCount, 1);
      expect(player.value.isPlaying, isTrue);
      expect(nativeVideo.speeds.last, 2.0);
      expect(find.byKey(const ValueKey('video-center-play-button')),
          findsNothing);

      // Releasing without locking restores paused state.
      await preview.up();
      await tester.pumpAndSettle();
      expect(nativeVideo.pauseCount, initialPauses + 1);
      expect(player.value.isPlaying, isFalse);
      expect(nativeVideo.speeds.last, 1.0);
      expect(find.byKey(const ValueKey('video-center-play-button')),
          findsOneWidget);

      // Long-press, slide up to lock, and release continues playing at 2.0x.
      final lockHold = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 350));
      await lockHold.moveBy(const Offset(0, -70));
      await tester.pump();
      await lockHold.up();
      await tester.pump();
      expect(nativeVideo.playCount, 2);
      expect(nativeVideo.pauseCount, initialPauses + 1);
      expect(player.value.isPlaying, isTrue);
      expect(nativeVideo.speeds.last, 2.0);
      expect(find.text('已锁定 2.0x 倍速'), findsOneWidget);
      expect(find.byKey(const ValueKey('video-center-play-button')),
          findsNothing);
    });

    testWidgets(
        'one-tap restore pill resets locked 2.0x back to pre-lock speed',
        (tester) async {
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('1.0x'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.25x'));
      await tester.pumpAndSettle();
      expect(nativeVideo.speeds.last, 1.25);

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final hold = await tester.startGesture(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 350));
      await hold.moveBy(const Offset(0, -70));
      await tester.pump();
      await hold.up();
      await tester.pump();
      expect(find.text('已锁定 2.0x 倍速'), findsOneWidget);

      // After locked HUD fades, restore pill appears while controls are visible.
      await tester.pump(const Duration(milliseconds: 1450));
      expect(find.text('已锁定 2.0x 倍速'), findsNothing);
      final restorePill = find.byKey(const ValueKey('video-boost-restore-pill'));
      expect(restorePill, findsOneWidget);
      expect(find.text('恢复 1.25x'), findsOneWidget);

      await tester.tap(restorePill);
      await tester.pumpAndSettle();
      expect(nativeVideo.speeds.last, 1.25);
      expect(restorePill, findsNothing);
      expect(find.text('1.25x'), findsOneWidget);
    });

    testWidgets(
        'center double-tap still pauses when gesturesEnabled is false while edge seek stays blocked',
        (tester) async {
      VideoPlaybackSettings.resetForTest(gesturesEnabled: false);
      await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
      await tester.pumpAndSettle();

      final surface = find.byKey(const ValueKey('video-gesture-surface'));
      final rect = tester.getRect(surface);
      final right = Offset(rect.left + rect.width * .82, rect.center.dy);

      // Edge double-tap must not seek when gestures are disabled.
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 250));
      expect(nativeVideo.seeks, isEmpty);
      expect(find.text('+10 秒'), findsNothing);

      // Center double-tap still toggles play/pause.
      final player =
          tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller;
      final pausesBefore = nativeVideo.pauseCount;
      await tester.tapAt(rect.center);
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(rect.center);
      await tester.pump();
      expect(nativeVideo.pauseCount, pausesBefore + 1);
      expect(player.value.isPlaying, isFalse);
    });
  });
}

class _ProbeInheritedScope extends InheritedWidget {
  const _ProbeInheritedScope({required super.child});

  static _ProbeInheritedScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ProbeInheritedScope>();

  @override
  bool updateShouldNotify(_ProbeInheritedScope oldWidget) => false;
}
