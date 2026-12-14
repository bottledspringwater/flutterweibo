import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/floating_video_overlay.dart';
import 'package:flutterweibo/feed/media_save_button.dart';
import 'package:flutterweibo/feed/media_saver.dart';
import 'package:flutterweibo/feed/media_system_control.dart';
import 'package:flutterweibo/feed/media_viewer_surface.dart';
import 'package:flutterweibo/feed/stream_downloader.dart';
import 'package:flutterweibo/feed/stream_manifest.dart';
import 'package:flutterweibo/feed/stream_muxer.dart';
import 'package:flutterweibo/feed/stream_transfer.dart';
import 'package:flutterweibo/feed/video_playback_settings.dart';
import 'package:flutterweibo/feed/video_viewer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'video_viewer_test.dart' show TestVideoPlatform;

const _video = PostVideo(
  title: 'Audit video',
  streamUrl: 'https://f.video.weibocdn.com/audit.mp4',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final duringLaunch in [true, false]) {
    test(
        'mux cancels and waits if the activity guard throws '
        '${duringLaunch ? 'during native launch' : 'during polling'}',
        () async {
      final directory = await Directory.systemTemp.createTemp('audit-mux-');
      addTearDown(() => directory.delete(recursive: true));
      final input = await File('${directory.path}/input.mp4').writeAsBytes([1]);
      final output = File('${directory.path}/output.mp4');
      final runner = _PendingMuxRunner(output);
      final firstCheck = Completer<void>();
      var active = true;
      final mux = StreamMuxer(runner: runner).mux(
        [input.path],
        output,
        const Duration(seconds: 2),
        expectAudio: false,
        expectVideo: true,
        isActive: () {
          if (!active) throw const MediaCacheCancelled();
          if (runner.launch.isCompleted && !firstCheck.isCompleted) {
            firstCheck.complete();
          }
          return true;
        },
      );
      final assertion = expectLater(mux, throwsA(isA<StreamMuxCancelled>()));
      await runner.started.future;
      if (duringLaunch) active = false;
      runner.launch.complete();
      if (!duringLaunch) {
        await firstCheck.future;
        active = false;
      }
      try {
        expect(
          await runner.cancelled.future.timeout(const Duration(seconds: 2)),
          42,
        );
        expect(await output.exists(), isTrue);
      } finally {
        runner.completed.complete(const StreamNativeResult(255, ''));
      }
      await assertion;
      expect(await output.exists(), isFalse);
    });
  }

  test('untrusted redirect abandons its body before closing the client',
      () async {
    final body = _HttpBody(
      HttpStatus.found,
      HttpHeaders.locationHeader,
      'https://external.test/video.mp4',
    );
    final client = _HttpClient(body);
    await expectLater(
      StreamTransfer(client: () => client).fetch(Uri.parse(_video.streamUrl!)),
      throwsFormatException,
    );
    expect(body.cancelled, isTrue);
    expect(client.bodyCancelledAtClose, isTrue);
  });

  test('a cancelled gallery export gives the muxer a false activity result',
      () async {
    final directory = await Directory.systemTemp.createTemp('audit-export-');
    addTearDown(() => directory.delete(recursive: true));
    var active = true;
    bool? activeAtMux;
    final transfer = StreamTransfer(
      fetch: (uri, _) async => StreamTransferResponse(
        bytes: Stream.value(uri.path.endsWith('.m3u8')
            ? utf8.encode('#EXTM3U\n#EXTINF:2,\nclip.ts\n#EXT-X-ENDLIST\n')
            : [1, 2, 3]),
        contentType: 'application/octet-stream',
      ),
      mux: (_, __, ___,
          {isActive,
          onProgress,
          required expectAudio,
          required expectVideo,
          maxOutputBytes}) async {
        active = false;
        activeAtMux = isActive?.call();
        throw const StreamMuxCancelled();
      },
    );
    final saver = MediaSaver(
      directory: () async => directory,
      streamTransfer: transfer,
      isActive: () => active,
    );
    await expectLater(
      saver.save('https://f.video.weibocdn.com/clip.m3u8', video: true),
      throwsA(isA<MediaCacheCancelled>()),
    );
    expect(activeAtMux, isFalse);
    expect(await directory.list().isEmpty, isTrue);
  });

  test('rejecting a MIME type cancels its unread controlled response',
      () async {
    final directory = await Directory.systemTemp.createTemp('audit-save-');
    addTearDown(() => directory.delete(recursive: true));
    final body =
        _HttpBody(HttpStatus.ok, HttpHeaders.contentTypeHeader, 'text/html');
    final client = _HttpClient(body);
    final saver = MediaSaver(
      client: () => client,
      directory: () async => directory,
      streamTransfer: StreamTransfer(client: () => client),
    );
    await expectLater(
      saver.save('https://f.video.weibocdn.com/opaque', video: true),
      throwsA(isA<PlatformException>().having(
        (error) => error.code,
        'code',
        'unsupported_format',
      )),
    );
    expect(body.cancelled, isTrue);
  });

  test('failed reservation cancels an unread segment and removes staging',
      () async {
    final directory = await Directory.systemTemp.createTemp('audit-reserve-');
    addTearDown(() => directory.delete(recursive: true));
    final body =
        _HttpBody(HttpStatus.ok, HttpHeaders.contentTypeHeader, 'video/mp2t');
    final url = Uri.parse('https://f.video.weibocdn.com/segment.ts');
    const duration = Duration(seconds: 2);
    final plan = StreamDownloadPlan(
      tracks: [
        StreamTrackPlan(
          kind: StreamTrackKind.muxed,
          segments: [StreamSegment(url, duration: duration)],
        ),
      ],
      duration: duration,
      expectsAudio: false,
      expectsVideo: true,
    );
    final downloader = StreamDownloader(
      validateUri: StreamTransfer.validate,
      fetch: (_, __) async => StreamFetchResponse(bytes: body, length: 64),
    );
    await expectLater(
      downloader.download(plan, directory, reserveBytes: (_) async {
        throw const FileSystemException('Storage unavailable');
      }),
      throwsA(isA<FileSystemException>()),
    );
    expect(body.cancelled, isTrue);
    expect(await directory.list().isEmpty, isTrue);
  });

  testWidgets('a saved callback can run after its button unmounts',
      (tester) async {
    final key = GlobalKey<MediaSaveButtonState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: MediaSaveButton(key: key, url: _video.streamUrl!)),
    ));
    final save = key.currentState!.save;
    await tester.pumpWidget(const SizedBox.shrink());
    await save();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a replaced resource starts saving while the old attempt unwinds',
      (tester) async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    final pendingPaths = <Completer<String?>>[];
    messenger.setMockMethodCallHandler(channel, (_) {
      final pending = Completer<String?>();
      pendingPaths.add(pending);
      return pending.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final key = GlobalKey<MediaSaveButtonState>();
    Widget saveButton(String url) => MaterialApp(
          home: Scaffold(body: MediaSaveButton(key: key, url: url)),
        );
    await tester.pumpWidget(saveButton(_video.streamUrl!));
    final first = key.currentState!.save();
    await tester.pump();
    expect(pendingPaths, hasLength(1));

    await tester
        .pumpWidget(saveButton('https://f.video.weibocdn.com/other.mp4'));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final second = key.currentState!.save();
    await tester.pump();
    expect(pendingPaths, hasLength(2));
    pendingPaths.first.complete(null);
    await first;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    pendingPaths.last.complete(null);
    await second;
  });

  group('video handoff', () {
    late _VideoPlatform player;
    final manager = FloatingVideoManager.instance;

    setUp(() {
      final previousPlatform = VideoPlayerPlatform.instance;
      player = _VideoPlatform();
      VideoPlayerPlatform.instance = player;
      manager.close();
      manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
      VideoPlaybackSettings.resetForTest();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          MediaSystemControl.channel, (_) async => null);
      addTearDown(() {
        manager.close();
        manager.didChangeAppLifecycleState(AppLifecycleState.resumed);
        VideoPlaybackSettings.resetForTest();
        messenger.setMockMethodCallHandler(MediaSystemControl.channel, null);
        VideoPlayerPlatform.instance = previousPlatform;
      });
    });

    for (final switchAccount in [true, false]) {
      testWidgets(
          '${switchAccount ? 'An account switch' : 'A cache generation change'}'
          ' closes floating playback and releases its lease', (tester) async {
        final store = ReadingStore(
          directory: () async => throw const FileSystemException('Unavailable'),
        )..owner.value = '1';
        addTearDown(store.dispose);
        final navigatorKey = GlobalKey<NavigatorState>();
        await tester
            .pumpWidget(_app(const SizedBox(), navigatorKey, store: store));
        final controller =
            VideoPlayerController.networkUrl(Uri.parse(_video.streamUrl!));
        await controller.initialize();
        await controller.play();
        var releases = 0;
        manager.minimize(FloatingVideoSession(
          video: _video,
          controller: controller,
          mediaOwner: store.owner.value,
          mediaGeneration: store.generation,
          localLease: MediaFileLease(File('/audit.mp4'), () => releases++),
        ));
        await tester.pumpAndSettle();
        expect(manager.isActive, isTrue);
        if (switchAccount) {
          store.owner.value = '2';
        } else {
          await expectLater(
            store.clearAccount('1'),
            throwsA(isA<FileSystemException>()),
          );
          expect(store.owner.value, '1');
        }
        await tester.pumpAndSettle();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
        expect(manager.isActive, isFalse);
        expect(player.disposed, [1]);
        expect(releases, 1);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('fullscreen rejects a handoff from an older generation',
        (tester) async {
      final store = ReadingStore()..owner.value = '1';
      addTearDown(store.dispose);
      final controller =
          VideoPlayerController.networkUrl(Uri.parse(_video.streamUrl!));
      await controller.initialize();
      var releases = 0;
      final session = FloatingVideoSession(
        video: _video,
        controller: controller,
        mediaOwner: store.owner.value,
        mediaGeneration: store.generation - 1,
        localLease: MediaFileLease(File('/audit.mp4'), () => releases++),
      );
      await tester.pumpWidget(_app(
        VideoViewer(video: _video, initialSession: session),
        GlobalKey<NavigatorState>(),
        store: store,
      ));
      await tester.pumpAndSettle();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
      expect(find.byType(VideoPlayer), findsNothing);
      expect(player.disposed, [1]);
      expect(releases, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'drag dismissal preserves local audio, saving, and retry on expand',
        (tester) async {
      VideoPlaybackSettings.resetForTest(
          pageExitBehavior: VideoExitBehavior.audioOnly);
      final navigatorKey = GlobalKey<NavigatorState>();
      var saves = 0;
      await tester.pumpWidget(_app(const Text('Previous page'), navigatorKey));
      unawaited(navigatorKey.currentState!.push<void>(MediaViewerRoute(
        builder: (_) => VideoViewerPage(
          video: const PostVideo(title: 'Local video'),
          localSource: (_) async => MediaFileLease(File('/audit.mp4'), () {}),
          onSave: (_) async {
            saves++;
          },
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.byType(VideoPlayer), findsOneWidget);
      await tester.dragFrom(
        tester.getCenter(find.byType(VideoPlayer)),
        const Offset(0, 240),
      );
      await tester.pumpAndSettle();
      expect(find.text('Previous page'), findsOneWidget);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      final pill = find.byKey(const ValueKey('floating-audio-pill'));
      expect(pill, findsOneWidget);
      await tester.tap(pill);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save file'));
      expect(saves, 1);
      expect(player.sources, hasLength(1));
      player.streams[1]!
          .addError(PlatformException(code: 'VideoError', message: 'broken'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(
        player.sources.map((source) => source.sourceType),
        [DataSourceType.file, DataSourceType.file],
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'floating recovery prepares a fallback without playing in the background',
        (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_app(const SizedBox(), navigatorKey));
      final controller =
          VideoPlayerController.networkUrl(Uri.parse(_video.streamUrl!));
      await controller.initialize();
      await controller.play();
      manager.minimize(FloatingVideoSession(
        video: _video,
        controller: controller,
        refresh: () async => const PostVideo(
          title: 'Refreshed video',
          streamUrl: 'https://f.video.weibocdn.com/fallback.mp4',
        ),
      ));
      manager.didChangeAppLifecycleState(AppLifecycleState.paused);
      player.streams[1]!
          .addError(PlatformException(code: 'VideoError', message: 'broken'));
      await tester.pumpAndSettle();
      expect(player.sources, hasLength(2));
      expect(player.plays, [1]);
      expect(manager.session!.controller.value.isPlaying, isFalse);
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
      expect(player.disposed, [1]);
      manager.close();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}

Widget _app(Widget home, GlobalKey<NavigatorState> key,
        {ReadingStore? store}) =>
    MaterialApp(
      navigatorKey: key,
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (_, child) {
        final host = FloatingVideoHost(navigatorKey: key, child: child!);
        return store == null ? host : ReadingScope(store: store, child: host);
      },
      home: home,
    );

class _VideoPlatform extends TestVideoPlatform {
  final plays = <int>[];

  @override
  Future<void> play(int playerId) async => plays.add(playerId);
}

class _PendingMuxRunner implements StreamNativeRunner {
  _PendingMuxRunner(this.output);
  final File output;
  final started = Completer<void>();
  final launch = Completer<void>();
  final cancelled = Completer<int>();
  final completed = Completer<StreamNativeResult>();

  @override
  Future<StreamNativeSession> start(List<String> arguments,
      {required bool probe, void Function(int)? onTime}) async {
    await output.writeAsBytes([1]);
    started.complete();
    await launch.future;
    return StreamNativeSession(42, completed.future);
  }

  @override
  Future<void> cancel(int id) async => cancelled.complete(id);
}

class _HttpBody extends Stream<List<int>> implements HttpClientResponse {
  _HttpBody(this.statusCode, String header, String value)
      : headers = _HttpHeaders(header, value) {
    _body = StreamController<List<int>>(onCancel: () {
      cancelled = true;
    });
  }
  late final StreamController<List<int>> _body;
  bool cancelled = false;
  @override
  final int statusCode;
  @override
  final HttpHeaders headers;
  @override
  int get contentLength => -1;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _body.stream.listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HttpHeaders implements HttpHeaders {
  _HttpHeaders([this._name, this._value]);
  final String? _name, _value;
  @override
  String? value(String name) => name == _name ? _value : null;
  @override
  ContentType? get contentType => _name == HttpHeaders.contentTypeHeader
      ? ContentType.parse(_value!)
      : null;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HttpRequest implements HttpClientRequest {
  _HttpRequest(this.response);
  final _HttpBody response;
  @override
  final HttpHeaders headers = _HttpHeaders();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HttpClient implements HttpClient {
  _HttpClient(this.response);
  final _HttpBody response;
  bool? bodyCancelledAtClose;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _HttpRequest(response);
  @override
  void close({bool force = false}) => bodyCancelledAtClose = response.cancelled;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
