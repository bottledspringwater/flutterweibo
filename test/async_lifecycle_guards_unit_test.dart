import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/video/video_playback_controller.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/messages/chat/chat_thread_controller.dart';
import 'package:flutterweibo/messages/chat/chat_thread_navigation.dart';
import 'package:flutterweibo/messages/chat_api.dart';
import 'package:video_player/video_player.dart';

const _video = PostVideo(title: 'clip', streamUrl: 'https://example.org/a.mp4');

class _Player extends VideoPlayerController {
  _Player({bool playing = true})
      : super.networkUrl(Uri.parse(_video.streamUrl!)) {
    value = VideoPlayerValue(
      duration: const Duration(seconds: 1),
      position: const Duration(seconds: 1),
      isInitialized: true,
      isPlaying: playing,
    );
  }

  final seek = Completer<void>();
  int pauses = 0, plays = 0, disposals = 0;

  @override
  Future<void> pause() {
    pauses++;
    if (pauses == 1) throw StateError('disposed');
    return Future.error(PlatformException(code: 'gone'));
  }

  @override
  Future<void> seekTo(Duration position) => seek.future;

  @override
  Future<void> play() async {
    plays++;
    throw MissingPluginException();
  }

  @override
  Future<void> dispose() async {
    disposals++;
    await super.dispose();
    throw StateError('already disposed');
  }
}

class _Api extends Fake implements ChatApi {}

class _Thread extends Fake implements ChatThreadController {
  @override
  bool get mounted => true;
  @override
  bool get current => true;
  @override
  final threadIdentity = (_Api(), 'chat', false, false, 1);
  int reads = 0;
  @override
  Map<String, GlobalKey> get messageRowKeys {
    reads++;
    throw StateError('rows detached');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MediaSystemControl.channel;
  final manager = FloatingVideoManager.instance;

  tearDown(() {
    manager.close();
    MediaSystemControl.isInPictureInPicture.value = false;
    VideoPlaybackSettings.resetForTest();
    messenger.setMockMethodCallHandler(channel, null);
    MediaSystemControl.resetKeepScreenOnForTest();
  });

  testWidgets('PiP exit and background pause tolerate sync and async errors',
      (tester) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    VideoPlaybackSettings.resetForTest(
        backgroundExitBehavior: VideoExitBehavior.floatingWindow);
    final player = _Player();
    final viewer = VideoPlaybackController(
      () => const MediaVideoPlayback(video: _video),
      () => context,
    )..attach();
    viewer.playerController = player;
    viewer.foreground = false;
    MediaSystemControl.isInPictureInPicture.value = true;
    MediaSystemControl.isInPictureInPicture.value = false;
    expect(player.pauses, 1);
    VideoPlaybackSettings.resetForTest(
        backgroundExitBehavior: VideoExitBehavior.off);
    viewer.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(player.pauses, 2);
    viewer.dispose();
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('handoff during rewind prevents stale play and PiP completion',
      () async {
    final pip = Completer<bool>();
    messenger.setMockMethodCallHandler(
        channel,
        (call) async =>
            call.method == 'enterPictureInPicture' ? await pip.future : null);
    final player = _Player(playing: false);
    final session = FloatingVideoSession(video: _video, controller: player);
    manager.minimize(session);
    final toggle = manager.togglePlayPause();
    final enter = manager.enterSystemPip();
    expect(manager.takeSession(), same(session));
    manager.minimize(session);
    player.seek.complete();
    pip.complete(true);
    await toggle;
    expect(player.plays, 0);
    expect(await enter, isFalse);
  });

  test('floating teardown catches synchronous and asynchronous failures',
      () async {
    final player = _Player();
    manager.minimize(FloatingVideoSession(video: _video, controller: player));
    manager.close();
    manager.disposeAfterOverlayUpdate(() => throw StateError('released'));
    manager
        .disposeAfterOverlayUpdate(() async => throw MissingPluginException());
    await Future<void>.delayed(Duration.zero);
    expect(player.pauses, 1);
    expect(player.disposals, 1);
  });

  test('remote commands tolerate malformed payloads and player failures',
      () async {
    final player = _Player();
    manager.minimize(FloatingVideoSession(video: _video, controller: player));
    for (final args in [
      {'action': 42},
      {'action': 'play', 'positionMs': double.nan, 'isPlaying': 1},
      {'action': 'pause'},
    ]) {
      final reply = Completer<ByteData?>();
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('onRemoteCommand', args)),
        reply.complete,
      );
      expect(channel.codec.decodeEnvelope((await reply.future)!), isNull);
    }
    await Future<void>.delayed(Duration.zero);
    expect(player.plays, 1);
    expect(player.pauses, 1);
  });

  test('media channel failures return fallbacks and allow screen retry',
      () async {
    for (final error in [
      MissingPluginException(),
      PlatformException(code: 'gone')
    ]) {
      messenger.setMockMethodCallHandler(channel, (_) async => throw error);
      expect(await MediaSystemControl.enterPictureInPicture(), isFalse);
      expect(await MediaSystemControl.getSystemVolume(), isNull);
      await MediaSystemControl.clearNowPlaying();
      await MediaSystemControl.setAutoPip(enabled: false);
      await MediaSystemControl.setKeepScreenOnFor('test', true);
      final calls = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.arguments);
        return null;
      });
      await MediaSystemControl.resyncKeepScreenOn();
      expect(calls, [true]);
      await MediaSystemControl.setKeepScreenOnFor('test', false);
    }
  });

  testWidgets('queued chat jumps stop when the context unmounts',
      (tester) async {
    await tester.pumpWidget(const SizedBox());
    final thread = _Thread();
    final nav = ChatThreadNavigation(tester.element(find.byType(SizedBox)),
        thread, () => fail('highlight after teardown'));
    nav.scrollToMessage('0');
    await tester.pump();
    expect(thread.reads, 1);
    final pending = nav.locateAfterSearch('1');
    nav.reset();
    await tester.pumpWidget(const SizedBox.shrink(key: ValueKey('other')));
    await pending;
    nav.scrollToMessage('2');
    await tester.pump();
    expect(nav.mounted, isFalse);
    expect(thread.reads, 1);
  });
}
