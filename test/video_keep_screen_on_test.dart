import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'video_viewer_test.dart' show TestVideoPlatform;

class _TrackingVideoPlatform extends TestVideoPlatform {
  final pauses = <int>[];

  @override
  Future<void> pause(int playerId) async {
    pauses.add(playerId);
    await super.pause(playerId);
  }
}

Widget _viewerApp(Widget home, {GlobalKey<NavigatorState>? navKey}) =>
    MaterialApp(
      navigatorKey: navKey,
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <bool>[];
  final allCalls = <MethodCall>[];

  setUp(() {
    messenger.setMockMethodCallHandler(MediaSystemControl.channel,
        (call) async {
      allCalls.add(call);
      if (call.method == 'setKeepScreenOn') calls.add(call.arguments as bool);
      return null;
    });
    MediaSystemControl.isInPictureInPicture.value = false;
    FloatingVideoManager.instance.close();
    FloatingVideoManager.instance
        .didChangeAppLifecycleState(AppLifecycleState.resumed);
    VideoPlaybackSettings.resetForTest();
    MediaSystemControl.resetKeepScreenOnForTest();
    calls.clear();
    allCalls.clear();
  });

  tearDown(() {
    FloatingVideoManager.instance.close();
    FloatingVideoManager.instance
        .didChangeAppLifecycleState(AppLifecycleState.resumed);
    MediaSystemControl.isInPictureInPicture.value = false;
    VideoPlaybackSettings.resetForTest();
    messenger.setMockMethodCallHandler(MediaSystemControl.channel, null);
    MediaSystemControl.resetKeepScreenOnForTest();
  });

  test('only the first owner and last release change the platform lock',
      () async {
    final set = MediaSystemControl.setKeepScreenOnFor;
    await set('viewer:1', true);
    await set('viewer:1', true);
    await set('floating', true);
    await set('viewer:1', false);
    expect(MediaSystemControl.isKeepScreenOn, isTrue);
    expect(calls, [true]);
    await set('floating', false);
    await set('floating', false);
    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    expect(calls, [true, false]);
  });

  test('setKeepScreenOnFor recovers from channel errors and resyncs on resume',
      () async {
    var shouldThrow = true;
    messenger.setMockMethodCallHandler(MediaSystemControl.channel,
        (call) async {
      if (call.method == 'setKeepScreenOn') {
        final enabled = call.arguments as bool;
        if (shouldThrow) {
          throw PlatformException(code: 'transient', message: 'recreating');
        }
        calls.add(enabled);
      }
      return null;
    });

    await MediaSystemControl.setKeepScreenOnFor('viewer:1', true);
    expect(MediaSystemControl.isKeepScreenOn, isTrue);
    expect(calls, isEmpty);

    // Next attempt (or resync) must retry because _lastKeepScreenOn was cleared.
    shouldThrow = false;
    await MediaSystemControl.setKeepScreenOnFor('viewer:1', true);
    expect(calls, [true]);

    // Activity recreation resync re-sends true even when already cached true.
    await MediaSystemControl.resyncKeepScreenOn();
    expect(calls, [true, true]);

    // Failure on release marks dirty so resyncKeepScreenOn pushes false later.
    shouldThrow = true;
    await MediaSystemControl.setKeepScreenOnFor('viewer:1', false);
    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    expect(calls, [true, true]);

    shouldThrow = false;
    await MediaSystemControl.resyncKeepScreenOn();
    expect(calls, [true, true, false]);

    // Once cleanly false and idle, resyncKeepScreenOn is a no-op.
    await MediaSystemControl.resyncKeepScreenOn();
    expect(calls, [true, true, false]);
  });

  test(
      'setKeepScreenOnFor monotonic revision settles on latest desired state across in-flight awaits',
      () async {
    final firstGate = Completer<void>();
    messenger.setMockMethodCallHandler(MediaSystemControl.channel,
        (call) async {
      if (call.method == 'setKeepScreenOn') {
        final enabled = call.arguments as bool;
        calls.add(enabled);
        if (calls.length == 1) {
          await firstGate.future;
        }
      }
      return null;
    });

    final enableFuture =
        MediaSystemControl.setKeepScreenOnFor('viewer:1', true);
    final disableFuture =
        MediaSystemControl.setKeepScreenOnFor('viewer:1', false);
    firstGate.complete();
    await Future.wait([enableFuture, disableFuture]);

    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    expect(calls, [true, false]);
  });

  test('playback control owner tokens prevent older viewer clobbering newer',
      () async {
    await MediaSystemControl.setAutoPip(
      enabled: true,
      isPlaying: true,
      owner: 'viewer:1',
    );
    await MediaSystemControl.updateNowPlaying(
      title: 'Video 1',
      isPlaying: true,
      position: Duration.zero,
      duration: const Duration(seconds: 30),
      owner: 'viewer:1',
    );
    expect(MediaSystemControl.autoPipOwnerForTest, 'viewer:1');
    expect(MediaSystemControl.nowPlayingOwnerForTest, 'viewer:1');

    // Newer viewer takes over both Auto-PiP and Now Playing.
    await MediaSystemControl.setAutoPip(
      enabled: true,
      isPlaying: true,
      owner: 'viewer:2',
    );
    await MediaSystemControl.updateNowPlaying(
      title: 'Video 2',
      isPlaying: true,
      position: Duration.zero,
      duration: const Duration(seconds: 60),
      owner: 'viewer:2',
    );
    allCalls.clear();

    // Older viewer stops and attempts to clear; must be ignored.
    await MediaSystemControl.setAutoPip(enabled: false, owner: 'viewer:1');
    await MediaSystemControl.clearNowPlaying(owner: 'viewer:1');
    expect(allCalls, isEmpty);
    expect(MediaSystemControl.autoPipOwnerForTest, 'viewer:2');
    expect(MediaSystemControl.nowPlayingOwnerForTest, 'viewer:2');

    // Active owner stopping succeeds and clears both tokens.
    await MediaSystemControl.setAutoPip(enabled: false, owner: 'viewer:2');
    await MediaSystemControl.clearNowPlaying(owner: 'viewer:2');
    expect(
      allCalls.map((c) => c.method),
      ['setAutoPip', 'clearNowPlaying'],
    );
    expect(MediaSystemControl.autoPipOwnerForTest, isNull);
    expect(MediaSystemControl.nowPlayingOwnerForTest, isNull);
  });

  for (final live in [false, true]) {
    testWidgets(
        'floating playback follows visibility and playback (live=$live)',
        (tester) async {
      final manager = FloatingVideoManager.instance;
      manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
      final previousPlatform = VideoPlayerPlatform.instance;
      final platform = TestVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      VideoPlaybackSettings.resetForTest(
          backgroundExitBehavior: VideoExitBehavior.audioOnly);
      addTearDown(() {
        manager.close();
        manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
        VideoPlaybackSettings.resetForTest();
        VideoPlayerPlatform.instance = previousPlatform;
      });

      const url = 'https://example.com/video';
      final player = VideoPlayerController.networkUrl(Uri.parse(url));
      await player.initialize();
      await player.play();
      final session = FloatingVideoSession(
        video: PostVideo(title: 'Video', streamUrl: url, isLive: live),
        controller: player,
      );
      manager.minimize(session);
      expect(MediaSystemControl.isKeepScreenOn, isTrue);
      await manager.toggleAudioOnly();
      expect(MediaSystemControl.isKeepScreenOn, isFalse);
      await manager.toggleAudioOnly();
      expect(MediaSystemControl.isKeepScreenOn, isTrue);
      manager.setCollapsed(true);
      expect(MediaSystemControl.isKeepScreenOn, isFalse);
      manager.setCollapsed(false);
      expect(MediaSystemControl.isKeepScreenOn, isTrue);
      await manager.togglePlayPause();
      expect(MediaSystemControl.isKeepScreenOn, isFalse);
      await manager.togglePlayPause();
      expect(MediaSystemControl.isKeepScreenOn, isTrue);
      manager.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(player.value.isPlaying, isTrue);
      expect(MediaSystemControl.isKeepScreenOn, isFalse);
      manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(MediaSystemControl.isKeepScreenOn, isTrue);
      await manager.toggleMute();
      expect(session.muted, isTrue);
      expect(MediaSystemControl.isKeepScreenOn, isTrue);
      if (!live) {
        platform.streams.values.single
            .add(VideoEvent(eventType: VideoEventType.completed));
        await tester.pump();
        expect(MediaSystemControl.isKeepScreenOn, isFalse);
        await manager.togglePlayPause();
        expect(MediaSystemControl.isKeepScreenOn, isTrue);
      }
      expect(manager.takeSession(), same(session));
      expect(MediaSystemControl.isKeepScreenOn, isFalse);
      manager.minimize(session);
      expect(MediaSystemControl.isKeepScreenOn, isTrue);
      manager.close();
      expect(MediaSystemControl.isKeepScreenOn, isFalse);
      await tester.pump();
    });
  }

  testWidgets(
      'floating visual System PiP keeps screen ON when backgrounded or collapsed and clears on audio-only or PiP exit',
      (tester) async {
    final manager = FloatingVideoManager.instance;
    final previousPlatform = VideoPlayerPlatform.instance;
    final platform = _TrackingVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    VideoPlaybackSettings.resetForTest(
      backgroundExitBehavior: VideoExitBehavior.floatingWindow,
    );
    addTearDown(() {
      manager.close();
      MediaSystemControl.isInPictureInPicture.value = false;
      VideoPlayerPlatform.instance = previousPlatform;
    });

    const url = 'https://f.video.weibocdn.com/pip-floating.mp4';
    final player = VideoPlayerController.networkUrl(Uri.parse(url));
    await player.initialize();
    await player.play();
    final session = FloatingVideoSession(
      video: const PostVideo(title: 'PiP Video', streamUrl: url),
      controller: player,
    );
    manager.minimize(session);
    expect(MediaSystemControl.isKeepScreenOn, isTrue);

    // Collapse floating overlay and move to background (as Android PiP pauses Activity).
    manager.setCollapsed(true);
    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    manager.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(MediaSystemControl.isKeepScreenOn, isFalse);

    // Entering visual System PiP re-acquires keep-screen-on even while backgrounded & collapsed.
    MediaSystemControl.isInPictureInPicture.value = true;
    await tester.pump();
    expect(MediaSystemControl.isKeepScreenOn, isTrue);

    // Resuming (e.g. Activity recreation) while already active re-syncs keep-screen-on.
    final callsBeforeResume = calls.length;
    manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(calls.length, greaterThan(callsBeforeResume));
    expect(calls.last, isTrue);

    // Audio-only must NOT keep screen on even if System PiP flag is set.
    manager.didChangeAppLifecycleState(AppLifecycleState.inactive);
    await manager.toggleAudioOnly();
    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    await manager.toggleAudioOnly();
    expect(MediaSystemControl.isKeepScreenOn, isTrue);

    // Exiting System PiP while still backgrounded pauses and releases keep-screen-on.
    MediaSystemControl.isInPictureInPicture.value = false;
    await tester.pump();
    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    expect(platform.pauses, isNotEmpty);
  });

  testWidgets(
      'floating permanent runtime error and switching to muted session release lock and media controls',
      (tester) async {
    final manager = FloatingVideoManager.instance;
    final previousPlatform = VideoPlayerPlatform.instance;
    final platform = _TrackingVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    VideoPlaybackSettings.resetForTest(
      backgroundExitBehavior: VideoExitBehavior.floatingWindow,
    );
    addTearDown(() {
      manager.close();
      VideoPlayerPlatform.instance = previousPlatform;
    });

    const url1 = 'https://f.video.weibocdn.com/err-floating-1.mp4';
    final player1 = VideoPlayerController.networkUrl(Uri.parse(url1));
    await player1.initialize();
    await player1.play();
    manager.minimize(FloatingVideoSession(
      video: const PostVideo(title: 'First', streamUrl: url1),
      controller: player1,
      localLease: MediaFileLease(File('/tmp/local.mp4'), () {}),
    ));
    await tester.pump();
    expect(MediaSystemControl.isKeepScreenOn, isTrue);
    expect(MediaSystemControl.nowPlayingOwnerForTest, 'floating');
    expect(MediaSystemControl.autoPipOwnerForTest, 'floating');

    allCalls.clear();
    platform.streams[1]!
        .addError(PlatformException(code: 'VideoError', message: 'fatal'));
    await tester.pumpAndSettle();

    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    expect(
      allCalls.where(
          (c) => c.method == 'setAutoPip' && c.arguments['enabled'] == false),
      isNotEmpty,
    );
    expect(
      allCalls.where((c) => c.method == 'clearNowPlaying'),
      isNotEmpty,
    );

    // Switching from an unmuted session to a muted session clears stale Now Playing.
    const url2 = 'https://f.video.weibocdn.com/unmuted.mp4';
    final player2 = VideoPlayerController.networkUrl(Uri.parse(url2));
    await player2.initialize();
    await player2.play();
    manager.minimize(FloatingVideoSession(
      video: const PostVideo(title: 'Unmuted', streamUrl: url2),
      controller: player2,
    ));
    await tester.pump();
    expect(MediaSystemControl.nowPlayingOwnerForTest, 'floating');

    allCalls.clear();
    const url3 = 'https://f.video.weibocdn.com/muted.mp4';
    final player3 = VideoPlayerController.networkUrl(Uri.parse(url3));
    await player3.initialize();
    await player3.play();
    manager.minimize(FloatingVideoSession(
      video: const PostVideo(title: 'Muted', streamUrl: url3),
      controller: player3,
      muted: true,
    ));
    await tester.pump();
    expect(allCalls.where((c) => c.method == 'clearNowPlaying'), isNotEmpty);
    expect(MediaSystemControl.isKeepScreenOn, isTrue);
    manager.close();
    await tester.pump();
  });

  testWidgets(
      'VideoViewer keeps screen ON during System PiP and releases on permanent error',
      (tester) async {
    final previousPlatform = VideoPlayerPlatform.instance;
    final platform = _TrackingVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    VideoPlaybackSettings.resetForTest(
      autoPlayVideo: true,
      backgroundExitBehavior: VideoExitBehavior.floatingWindow,
    );
    addTearDown(() {
      VideoPlayerPlatform.instance = previousPlatform;
    });

    await tester.pumpWidget(_viewerApp(VideoViewerPage(
      video: const PostVideo(title: 'Local clip'),
      localSource: (_) async => MediaFileLease(File('/tmp/local.mp4'), () {}),
    )));
    await tester.pumpAndSettle();
    expect(MediaSystemControl.isKeepScreenOn, isTrue);

    // Entering background clears keep-screen-on until PiP activates.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(MediaSystemControl.isKeepScreenOn, isFalse);

    MediaSystemControl.isInPictureInPicture.value = true;
    await tester.pump();
    expect(MediaSystemControl.isKeepScreenOn, isTrue);

    // Return to foreground and clear PiP.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    MediaSystemControl.isInPictureInPicture.value = false;
    await tester.pump();
    expect(MediaSystemControl.isKeepScreenOn, isTrue);

    // Permanent runtime error releases keep-screen-on, Auto-PiP, and Now Playing.
    allCalls.clear();
    platform.streams[1]!
        .addError(PlatformException(code: 'VideoError', message: 'broken'));
    await tester.pumpAndSettle();

    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    expect(
      allCalls.where(
          (c) => c.method == 'setAutoPip' && c.arguments['enabled'] == false),
      isNotEmpty,
    );
    expect(allCalls.where((c) => c.method == 'clearNowPlaying'), isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'VideoViewer pauses and releases keep-screen-on when covered by another route or web fallback',
      (tester) async {
    final previousPlatform = VideoPlayerPlatform.instance;
    final platform = _TrackingVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    VideoPlaybackSettings.resetForTest(autoPlayVideo: true);
    addTearDown(() {
      VideoPlayerPlatform.instance = previousPlatform;
    });

    final navKey = GlobalKey<NavigatorState>();
    final webFallbackGate = Completer<void>();
    await tester.pumpWidget(_viewerApp(
      VideoViewer(
        video: const PostVideo(
          title: 'Live room',
          streamUrl: 'https://pl.live.weibo.com/live.m3u8',
          pageUrl: 'https://weibo.com/l/wblive/p/show/1022:1',
          isLive: true,
        ),
        onOpenWebFallback: (ctx) async {
          await webFallbackGate.future;
          if (!ctx.mounted) return;
          await Navigator.of(ctx).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Web Room')),
            ),
          );
        },
      ),
      navKey: navKey,
    ));
    await tester.pumpAndSettle();
    expect(MediaSystemControl.isKeepScreenOn, isTrue);

    // Tapping open web fallback immediately pauses and releases keep-screen-on.
    await tester.tap(find.byIcon(Icons.open_in_browser_rounded));
    await tester.pump();
    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    expect(platform.pauses, contains(1));

    webFallbackGate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Web Room'), findsOneWidget);
    expect(MediaSystemControl.isKeepScreenOn, isFalse);

    // Popping web page and pushing an opaque route directly also pauses & releases lock.
    navKey.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-center-play-button')));
    await tester.pumpAndSettle();
    expect(MediaSystemControl.isKeepScreenOn, isTrue);

    final pausesBeforePush = platform.pauses.length;
    unawaited(navKey.currentState!.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Covering Page')),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Covering Page'), findsOneWidget);
    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    expect(platform.pauses.length, greaterThan(pausesBeforePush));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'stopping an older MediaVideoPlayback does not wipe a newer active viewers controls or Auto-PiP',
      (tester) async {
    final previousPlatform = VideoPlayerPlatform.instance;
    final platform = _TrackingVideoPlatform();
    VideoPlayerPlatform.instance = platform;
    VideoPlaybackSettings.resetForTest(
      autoPlayVideo: true,
      backgroundExitBehavior: VideoExitBehavior.floatingWindow,
    );
    addTearDown(() {
      VideoPlayerPlatform.instance = previousPlatform;
    });

    final active1 = ValueNotifier<bool>(true);
    final active2 = ValueNotifier<bool>(false);
    addTearDown(() {
      active1.dispose();
      active2.dispose();
    });

    await tester.pumpWidget(_viewerApp(
      Stack(children: [
        ValueListenableBuilder<bool>(
          valueListenable: active1,
          builder: (_, active, __) => MediaVideoPlayback(
            key: const ValueKey('viewer-1'),
            video: const PostVideo(
              title: 'First Video',
              streamUrl: 'https://f.video.weibocdn.com/first.mp4',
            ),
            active: active,
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: active2,
          builder: (_, active, __) => MediaVideoPlayback(
            key: const ValueKey('viewer-2'),
            video: const PostVideo(
              title: 'Second Video',
              streamUrl: 'https://f.video.weibocdn.com/second.mp4',
            ),
            active: active,
          ),
        ),
      ]),
    ));
    await tester.pumpAndSettle();
    final owner1 = MediaSystemControl.nowPlayingOwnerForTest;
    expect(owner1, isNotNull);
    expect(MediaSystemControl.autoPipOwnerForTest, owner1);
    expect(MediaSystemControl.isKeepScreenOn, isTrue);

    // Activate viewer 2 while viewer 1 is still active.
    active2.value = true;
    await tester.pumpAndSettle();
    final owner2 = MediaSystemControl.nowPlayingOwnerForTest;
    expect(owner2, isNotNull);
    expect(owner2, isNot(owner1));
    expect(MediaSystemControl.autoPipOwnerForTest, owner2);

    // Now deactivate viewer 1; viewer 2's controls, Auto-PiP, and wake lock must survive.
    allCalls.clear();
    active1.value = false;
    await tester.pumpAndSettle();

    expect(MediaSystemControl.isKeepScreenOn, isTrue);
    expect(MediaSystemControl.nowPlayingOwnerForTest, owner2);
    expect(MediaSystemControl.autoPipOwnerForTest, owner2);
    expect(allCalls.where((c) => c.method == 'clearNowPlaying'), isEmpty);
    expect(
      allCalls.where(
          (c) => c.method == 'setAutoPip' && c.arguments['enabled'] == false),
      isEmpty,
    );

    // Deactivating viewer 2 releases everything cleanly.
    active2.value = false;
    await tester.pumpAndSettle();
    expect(MediaSystemControl.isKeepScreenOn, isFalse);
    expect(MediaSystemControl.nowPlayingOwnerForTest, isNull);
    expect(MediaSystemControl.autoPipOwnerForTest, isNull);
    expect(allCalls.where((c) => c.method == 'clearNowPlaying'), isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
