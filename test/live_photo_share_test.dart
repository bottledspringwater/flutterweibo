import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/sharing/media_share_menu.dart';
import 'package:flutterweibo/sharing/share_menu.dart';

const _still = 'https://attachment.api.weibo.com/2/mss/msget?fid=still';
const _motion = 'https://attachment.api.weibo.com/2/mss/msget?fid=motion';
const _jpeg = [255, 216, 255, 217];
const _mp4 = [0, 0, 0, 12, 102, 116, 121, 112, 105, 115, 111, 109];

void main() {
  const gallery = MethodChannel('weibo/media_save');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  late Directory root;
  late ReadingStore store;
  late List<ShareParams> shares;
  late List<String> fetched;
  late List<Directory> exports;
  late Completer<void> sharing;
  late int nativeCalls;
  late List<String> released;
  late bool viewerClosing;

  Future<void> mount(
    WidgetTester tester, {
    List<String> names = const ['Live Photo.JPG', 'Live Photo.MOV'],
    String? nativeError,
    bool failDownload = false,
    Completer<void>? nativeGate,
  }) async {
    root = (await tester
        .runAsync(() => Directory.systemTemp.createTemp('live-share-test-')))!;
    shares = [];
    fetched = [];
    exports = [];
    nativeCalls = 0;
    released = [];
    viewerClosing = false;
    sharing = Completer<void>();
    store = ReadingStore(
      directory: () async => root,
      attachmentFetch: (uri, owner) async {
        final id = uri.queryParameters['fid']!;
        fetched.add(id);
        final video = id == 'motion';
        if (video && failDownload) throw const HttpException('Fixture failure');
        final bytes = video ? _mp4 : _jpeg;
        return MediaResponse(
            bytes: Stream.value(bytes),
            contentType: video ? 'video/mp4' : 'image/jpeg',
            length: bytes.length);
      },
    )..owner.value = '1';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    messenger.setMockMethodCallHandler(gallery, (call) async {
      final args = call.arguments as Map;
      if (call.method == 'releaseLivePhoto') {
        released.add(args['directory'] as String);
        return null;
      }
      final image = File(args['imagePath'] as String);
      final video = File(args['videoPath'] as String);
      if (call.method == 'shareLivePhoto') {
        expect(image.existsSync() && video.existsSync(), isTrue);
        final origin = args['origin'] as Map;
        shares.add(ShareParams(
          files: [
            XFile(image.path, mimeType: 'image/jpeg'),
            XFile(video.path, mimeType: 'video/quicktime'),
          ],
          sharePositionOrigin: Rect.fromLTWH(
              origin['x'] as double,
              origin['y'] as double,
              origin['width'] as double,
              origin['height'] as double),
        ));
        await sharing.future;
        return null;
      }
      nativeCalls++;
      expect(call.method, 'prepareLivePhoto');
      expect(image.readAsBytesSync(), _jpeg);
      expect(video.readAsBytesSync(), _mp4);
      expect(video.parent.path, image.parent.path);
      exports.add(image.parent);
      if (nativeGate != null) await nativeGate.future;
      if (nativeError != null) throw PlatformException(code: nativeError);
      final output = [
        for (final name in names)
          (File('${image.parent.path}/$name')..writeAsBytesSync(_jpeg)).path,
      ];
      return {
        'kind': names.singleOrNull?.endsWith('.MP.jpg') == true
            ? 'motionPhoto'
            : 'livePhoto',
        'imagePath': output.first,
        if (output.length > 1) 'videoPath': output[1],
      };
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(gallery, null);
      store.dispose();
      await root.delete(recursive: true);
    });
    await tester.pumpWidget(ReadingScope(
      store: store,
      child: ShareScope(
        systemShare: (params) async {
          expect(params.files!.every((file) => File(file.path).existsSync()),
              isTrue);
          shares.add(params);
          await sharing.future;
          return const ShareResult('', ShareResultStatus.dismissed);
        },
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: MediaShareMenu(
              url: _still,
              livePhotoVideoUrl: _motion,
              isActive: () => !viewerClosing,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester,
      [String label = 'Share Live Photo']) async {
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pump();
  }

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(done(), isTrue);
  }

  for (final (platform, names, mimes) in [
    (
      'iOS',
      ['Live Photo.JPG', 'Live Photo.MOV'],
      ['image/jpeg', 'video/quicktime']
    ),
    ('Android', ['Live Photo.MP.jpg'], ['image/jpeg']),
  ]) {
    testWidgets('$platform shares the complete export and then removes it',
        (tester) async {
      await mount(tester, names: names);
      await select(tester);
      await waitFor(tester, () => shares.isNotEmpty);
      final files = shares.single.files!;
      expect(files.map((file) => file.path.split('/').last), names);
      expect(files.map((file) => file.mimeType), mimes);
      expect(shares.single.sharePositionOrigin?.isEmpty, isFalse);
      expect(exports.single.existsSync(), isTrue);
      sharing.complete();
      await waitFor(tester, () => !exports.single.existsSync());
      expect(released, [exports.single.path]);
    });
  }

  for (final error in [
    'download',
    'live_photo_unsupported',
    'live_photo_failed'
  ]) {
    testWidgets('$error shows an error without sharing a still',
        (tester) async {
      await mount(tester,
          failDownload: error == 'download',
          nativeError: error == 'download' ? null : error);
      await select(tester);
      await waitFor(tester,
          () => find.text('Couldn’t share Live Photo').evaluate().isNotEmpty);
      expect(shares, isEmpty);
      expect(nativeCalls, error == 'download' ? 0 : 1);
      expect(exports.every((dir) => !dir.existsSync()), isTrue);
    });
  }

  testWidgets('an incomplete native export is rejected', (tester) async {
    await mount(tester, names: ['Live Photo.JPG']);
    await select(tester);
    await waitFor(tester,
        () => find.text('Couldn’t share Live Photo').evaluate().isNotEmpty);
    expect(shares, isEmpty);
    expect(exports.single.existsSync(), isFalse);
  });

  testWidgets('explicit still sharing skips video and native pairing',
      (tester) async {
    await mount(tester);
    await select(tester, 'Share still image only');
    await waitFor(tester, () => shares.isNotEmpty);
    final file = shares.single.files!.single;
    expect(file.mimeType, 'image/jpeg');
    expect(fetched, ['still']);
    expect(nativeCalls, 0);
    sharing.complete();
    await waitFor(tester, () => !File(file.path).existsSync());
  });

  for (final exit in ['account switch', 'viewer closing', 'viewer disposal']) {
    testWidgets('$exit discards results of an in-flight export',
        (tester) async {
      final nativeGate = Completer<void>();
      await mount(tester, nativeGate: nativeGate);
      await select(tester);
      await waitFor(tester, () => exports.isNotEmpty);
      if (exit == 'account switch') {
        store.owner.value = '2';
        store.owner.value = '1';
      } else if (exit == 'viewer closing') {
        viewerClosing = true;
      } else {
        await tester.pumpWidget(const SizedBox());
      }
      nativeGate.complete();
      await waitFor(tester, () => !exports.single.existsSync());
      expect(shares, isEmpty);
    });
  }
}
