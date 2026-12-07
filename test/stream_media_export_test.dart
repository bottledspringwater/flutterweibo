import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutterweibo/feed/media_save_button.dart';
import 'package:flutterweibo/feed/media_saver.dart';
import 'package:flutterweibo/feed/stream_transfer.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/sharing/media_share_menu.dart';
import 'package:flutterweibo/sharing/share_menu.dart';

const _url = 'https://f.video.weibocdn.com/stream.m3u8?sign=fixture';
const _manifest = '#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST\n';
const _mp4 = [0, 0, 0, 24, 102, 116, 121, 112, 105, 115, 111, 109];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const gallery = MethodChannel('weibo/media_save');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  late Directory directory;
  late ReadingStore store;
  late StreamTransfer transfer;
  late int requests, saved, shared;
  Completer<void>? segmentGate, muxGate, galleryGate;

  Future<void> setup() async {
    directory = await Directory.systemTemp.createTemp('stream-media-export-');
    requests = saved = shared = 0;
    transfer = StreamTransfer(fetch: (_, __) async {
      requests++;
      await segmentGate?.future;
      return StreamTransferResponse(
          bytes: Stream.value([1, 2, 3]), contentType: 'video/mp2t');
    }, mux: (inputs, output, duration,
        {isActive,
        onProgress,
        required expectAudio,
        required expectVideo,
        maxOutputBytes}) async {
      onProgress?.call(.5);
      await muxGate?.future;
      await output.writeAsBytes(_mp4);
    });
    store = ReadingStore(
        directory: () async => directory,
        streamTransfer: transfer,
        mediaFetch: (_) async => MediaResponse(
            bytes: Stream.value(utf8.encode(_manifest)),
            contentType: 'application/vnd.apple.mpegurl'))
      ..owner.value = '1';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, (_) async => directory.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gallery, (call) async {
      final args = call.arguments as Map;
      expect(args['mime'], 'video/mp4');
      expect(await File(args['path']).readAsBytes(), _mp4);
      saved++;
      await galleryGate?.future;
      return null;
    });
  }

  Future<void> cleanup() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gallery, null);
    store.dispose();
    await directory.delete(recursive: true);
    segmentGate = muxGate = galleryGate = null;
  }

  Future<void> mount(WidgetTester tester) async {
    await tester.runAsync(setup);
    addTearDown(cleanup);
    await tester.pumpWidget(ReadingScope(
        store: store,
        child: ShareScope(
            systemShare: (params) async {
              expect(params.files!.single.mimeType, 'video/mp4');
              expect(await File(params.files!.single.path).readAsBytes(), _mp4);
              shared++;
              return const ShareResult('', ShareResultStatus.dismissed);
            },
            child: MaterialApp(
                locale: const Locale('en'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates
                ],
                home: const Scaffold(
                    body: Row(children: [
                  MediaSaveButton(url: _url, video: true),
                  MediaShareMenu(url: _url, video: true)
                ]))))));
    await tester.pumpAndSettle();
  }

  Future<void> drain(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(done(), true);
  }

  testWidgets(
      'stream save exposes mux progress and sharing reuses its complete owner cache',
      (tester) async {
    muxGate = Completer<void>();
    await mount(tester);
    await tester.tap(find.byIcon(Icons.download_rounded));
    await drain(tester, () {
      final indicators = find.byType(CircularProgressIndicator);
      return indicators.evaluate().isNotEmpty &&
          (tester.widget<CircularProgressIndicator>(indicators).value ?? 0) >
              .8;
    });
    final value = tester
        .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator))
        .value!;
    expect(value, closeTo(.895, .001));
    expect(find.byTooltip('Cancel'), findsOneWidget);
    muxGate!.complete();
    await drain(
        tester,
        () =>
            saved == 1 &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty);
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share video'));
    await drain(tester, () => shared == 1);
    expect(requests, 1);
    expect(
        await tester.runAsync(() => store.media.cached('1', _url)), isNotNull);
  });
  testWidgets(
      'cancelled stream save publishes nothing and a later tap can retry',
      (tester) async {
    segmentGate = Completer<void>();
    await mount(tester);
    await tester.tap(find.byIcon(Icons.download_rounded));
    await drain(tester, () => requests == 1);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pump();
    expect(find.byIcon(Icons.download_rounded), findsOneWidget);
    segmentGate!.complete();
    final cacheLookup = store.media.cached('1', _url);
    var lookupDone = false;
    cacheLookup.then((_) => lookupDone = true);
    await drain(tester, () => lookupDone);
    expect(saved, 0);
    expect(await cacheLookup, isNull);
    await tester.tap(find.byIcon(Icons.download_rounded));
    await drain(tester, () => saved == 1);
    expect(requests, 2);
  });
  testWidgets(
      'gallery publication disables cancellation until the system save finishes',
      (tester) async {
    galleryGate = Completer<void>();
    await mount(tester);
    await tester.tap(find.byIcon(Icons.download_rounded));
    await drain(tester, () => saved == 1);
    expect(
        tester
            .widget<IconButton>(find.descendant(
                of: find.byType(MediaSaveButton),
                matching: find.byType(IconButton)))
            .onPressed,
        isNull);
    expect(find.byTooltip('Cancel'), findsNothing);
    galleryGate!.complete();
    await drain(tester,
        () => find.byType(CircularProgressIndicator).evaluate().isEmpty);
  });

  test('a cache-backed share leases a copy through cache eviction', () async {
    await setup();
    addTearDown(cleanup);
    await store.initializeStorage();
    final saver = MediaSaver(store: store, directory: () async => directory);
    File? leased;
    await saver.withDownloadedFile(_url, (file, mime) async {
      leased = file;
      final cached = await store.media.cached('1', _url);
      expect(file.path, isNot(cached!.path));
      await cached.delete();
      expect(await file.readAsBytes(), _mp4);
    }, video: true);
    expect(await leased!.exists(), false);
  });
}
