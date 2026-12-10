import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

import 'video_viewer_test.dart' show TestVideoPlatform;

class _RecordingVideoPlatform extends TestVideoPlatform {
  final volumes = <double>[];
  final speeds = <double>[];
  final seeks = <Duration>[];
  int pauseCount = 0;
  int playCount = 0;
  int disposeCount = 0;

  @override
  Future<void> setVolume(int playerId, double volume) async {
    volumes.add(volume);
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {
    speeds.add(speed);
  }

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    seeks.add(position);
    await super.seekTo(playerId, position);
  }

  @override
  Future<void> play(int playerId) async {
    playCount++;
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

  testWidgets('default mute setting mutes video and mute button toggles volume',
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
    expect(find.text('⏩ 2.0x 倍速播放中'), findsNothing);
    await press.cancel();
    await tester.pump();

    // Tapping the gesture toggle re-enables gestures.
    await tester.tap(find.byIcon(Icons.do_not_touch_outlined));
    await tester.pumpAndSettle();
    expect(VideoPlaybackSettings.gesturesEnabled.value, isTrue);
    expect(find.byIcon(Icons.touch_app_outlined), findsOneWidget);
  });

  testWidgets('in-app floating window hands off playback without disposing',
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

    // Minimize into in-app floating window.
    await tester.tap(find.byIcon(Icons.picture_in_picture_alt_rounded));
    await tester.pumpAndSettle();

    expect(FloatingVideoManager.instance.isActive, isTrue);
    expect(find.byKey(const ValueKey('floating-video-window')), findsOneWidget);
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

  testWidgets('background playback setting prevents pause on backgrounding',
      (tester) async {
    VideoPlaybackSettings.resetForTest(backgroundPlayback: true);
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();

    final pausesBefore = nativeVideo.pauseCount;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(nativeVideo.pauseCount, pausesBefore);

    // When disabled, going to background pauses playback.
    await VideoPlaybackSettings.setBackgroundPlayback(false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(nativeVideo.pauseCount, greaterThan(pausesBefore));
  });

  testWidgets('system PiP button invokes native enterPictureInPicture',
      (tester) async {
    await tester.pumpWidget(buildApp(const VideoViewer(video: video)));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.picture_in_picture_rounded));
    await tester.pumpAndSettle();

    final pipCalls =
        mediaCalls.where((c) => c.method == 'enterPictureInPicture').toList();
    expect(pipCalls, hasLength(1));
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

    // Minimize to floating window.
    await tester.tap(find.byIcon(Icons.picture_in_picture_alt_rounded));
    await tester.pumpAndSettle();
    expect(FloatingVideoManager.instance.isActive, isTrue);
    expect(tester.takeException(), isNull);

    // Toggle audio-only pill inside floating window.
    await tester.tap(find.byIcon(Icons.headphones_rounded));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('floating-audio-pill')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap audio pill to expand back to fullscreen.
    await tester.tap(find.byKey(const ValueKey('floating-audio-pill')));
    await tester.pumpAndSettle();
    expect(FloatingVideoManager.instance.isActive, isFalse);
    expect(find.byType(VideoViewer), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Minimize again and close cleanly.
    await tester.tap(find.byIcon(Icons.picture_in_picture_alt_rounded));
    await tester.pumpAndSettle();
    expect(FloatingVideoManager.instance.isActive, isTrue);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(FloatingVideoManager.instance.isActive, isFalse);
    expect(tester.takeException(), isNull);
  });
}

class _ProbeInheritedScope extends InheritedWidget {
  const _ProbeInheritedScope({required super.child});

  static _ProbeInheritedScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ProbeInheritedScope>();

  @override
  bool updateShouldNotify(_ProbeInheritedScope oldWidget) => false;
}
