import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'video_viewer_test.dart' show TestVideoPlatform;

class _SizedVideoPlatform extends TestVideoPlatform {
  _SizedVideoPlatform(this.size);
  final Size size;

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    sources.add(options.dataSource);
    final id = sources.length;
    streams[id] = StreamController<VideoEvent>()
      ..add(VideoEvent(
          eventType: VideoEventType.initialized,
          size: size,
          duration: const Duration(seconds: 90)));
    return id;
  }
}

Widget _app(GlobalKey<NavigatorState> navKey) => MaterialApp(
      navigatorKey: navKey,
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: const Scaffold(body: Text('home')),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late VideoPlayerPlatform previousPlatform;

  List<Map<Object?, Object?>> fullscreenCalls() => [
        for (final c in calls)
          if (c.method == 'setVideoFullscreenOrientation')
            Map<Object?, Object?>.from(c.arguments as Map),
      ];

  Future<void> sensor(WidgetTester tester, String orientation,
      {bool? locked}) async {
    await messenger.handlePlatformMessage(
      MediaSystemControl.channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(
        'onPhysicalOrientationChanged',
        {
          'orientation': orientation,
          if (locked != null) 'systemRotationLocked': locked,
        },
      )),
      (_) {},
    );
    await tester.pump();
  }

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(MediaSystemControl.channel,
        (call) async {
      calls.add(call);
      return null;
    });
    previousPlatform = VideoPlayerPlatform.instance;
    MediaSystemControl.isInPictureInPicture.value = false;
    FloatingVideoManager.instance.close();
    VideoPlaybackSettings.resetForTest();
    MediaSystemControl.resetKeepScreenOnForTest();
  });

  tearDown(() {
    FloatingVideoManager.instance.close();
    VideoPlayerPlatform.instance = previousPlatform;
    VideoPlaybackSettings.resetForTest();
    messenger.setMockMethodCallHandler(MediaSystemControl.channel, null);
    MediaSystemControl.resetKeepScreenOnForTest();
  });

  Future<GlobalKey<NavigatorState>> open(WidgetTester tester,
      {Size size = const Size(1280, 720),
      Size window = const Size(400, 800)}) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    VideoPlayerPlatform.instance = _SizedVideoPlatform(size);
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_app(navKey));
    unawaited(navKey.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => const VideoViewer(
        video: PostVideo(
            title: 'Video', streamUrl: 'https://f.video.weibocdn.com/a.mp4'),
      ),
    )));
    await tester.pumpAndSettle();
    return navKey;
  }

  final fullscreenButton =
      find.byKey(const ValueKey('video-fullscreen-button'));
  final pill = find.byKey(const ValueKey('video-rotate-prompt-pill'));

  testWidgets('fullscreen button enters landscape and exits to default',
      (tester) async {
    await open(tester);
    expect(fullscreenButton, findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);

    await tester.tap(fullscreenButton);
    await tester.pump();
    await tester.idle();
    expect(fullscreenCalls().last, {'mode': 'landscape', 'immersive': true});
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);

    await tester.tap(fullscreenButton);
    await tester.pump();
    await tester.idle();
    expect(fullscreenCalls().last, {'mode': 'default', 'immersive': false});
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    expect(calls.any((c) => c.method == 'startOrientationSensor'), isTrue);
  });

  testWidgets('sensor prompt pill shows for 16:9 and auto-hides',
      (tester) async {
    await open(tester);
    await sensor(tester, 'landscapeReverse', locked: true);
    expect(pill, findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    expect(pill, findsOneWidget);
    expect(find.text('点击横屏'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 3600));
    expect(pill, findsNothing);
  });

  testWidgets('sensor prompt pill does not show for vertical video',
      (tester) async {
    await open(tester, size: const Size(720, 1280));
    await sensor(tester, 'landscapeReverse', locked: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(pill, findsNothing);
  });

  testWidgets('tapping the pill enters landscapeReverse fullscreen',
      (tester) async {
    await open(tester);
    await sensor(tester, 'landscapeReverse', locked: true);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(pill);
    await tester.pump();
    await tester.idle();
    expect(fullscreenCalls().last,
        {'mode': 'landscapeReverse', 'immersive': true});
    expect(pill, findsNothing);
  });

  testWidgets('sensor flips 180 degrees while in landscape fullscreen',
      (tester) async {
    await open(tester);
    await tester.tap(fullscreenButton);
    await tester.pump();
    await sensor(tester, 'landscapeReverse', locked: false);
    expect(fullscreenCalls().last,
        {'mode': 'landscapeReverse', 'immersive': true});
  });

  testWidgets('back exits fullscreen first, then pops the route',
      (tester) async {
    final navKey = await open(tester);
    await tester.tap(fullscreenButton);
    await tester.pump();

    expect(await navKey.currentState!.maybePop(), isTrue);
    await tester.pumpAndSettle();
    await tester.idle();
    expect(find.byType(VideoViewer), findsOneWidget);
    expect(fullscreenCalls().last, {'mode': 'default', 'immersive': false});
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);

    await navKey.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(VideoViewer), findsNothing);
  });

  testWidgets('closing the viewer in fullscreen resets orientation and sensor',
      (tester) async {
    final navKey = await open(tester);
    await tester.tap(fullscreenButton);
    await tester.pump();
    calls.clear();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.idle();
    expect(navKey.currentState, isNull);
    expect(fullscreenCalls().last, {'mode': 'default', 'immersive': false});
    expect(calls.any((c) => c.method == 'stopOrientationSensor'), isTrue);
  });

  testWidgets(
      'wide 800x600 window does not lock Back until explicit fullscreen',
      (tester) async {
    var navKey = await open(tester, window: const Size(800, 600));
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    await sensor(tester, 'landscape', locked: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(pill, findsNothing);
    expect(await navKey.currentState!.maybePop(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(VideoViewer), findsNothing);

    navKey = await open(tester, window: const Size(800, 600));
    await tester.tap(fullscreenButton);
    await tester.pump();
    await tester.idle();
    expect(fullscreenCalls().last, {'mode': 'landscape', 'immersive': true});
    await navKey.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(VideoViewer), findsOneWidget);
    await navKey.currentState!.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(VideoViewer), findsNothing);
  });

  testWidgets(
      'compact phone auto-rotation enters fullscreen and Back pins portrait',
      (tester) async {
    final navKey = await open(tester);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);

    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();
    await tester.idle();
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
    expect(fullscreenCalls().last, {'mode': 'default', 'immersive': true});

    await navKey.currentState!.maybePop();
    await tester.pumpAndSettle();
    await tester.idle();
    expect(find.byType(VideoViewer), findsOneWidget);
    expect(fullscreenCalls().last, {'mode': 'portrait', 'immersive': false});
  });
}
