import 'package:flutterweibo/feed/stream_transfer.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/media_saver.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const gallery = MethodChannel('weibo/media_save');
  const url = 'https://attachment.api.weibo.com/2/mss/msget?fid=binary';
  const png = [137, 80, 78, 71, 13, 10, 26, 10];
  late Directory directory;
  late ReadingStore store;
  late MediaSaver saver;
  var writes = 0, shares = 0;
  var bytes = png;
  var reject = false;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('private-save-unit-');
    bytes = png;
    reject = false;
    writes = shares = 0;
    store = ReadingStore(
        directory: () async => directory,
        attachmentFetch: (_, __) async {
          if (reject)
            throw const HttpException('Private attachment unavailable');
          return MediaResponse(
              bytes: Stream.value(bytes),
              contentType: 'application/octet-stream',
              length: bytes.length);
        })
      ..owner.value = '1';
    saver = MediaSaver(store: store, directory: () async => directory);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gallery, (call) async {
      writes++;
      expect((call.arguments as Map)['mime'], 'image/png');
      expect(await File((call.arguments as Map)['path']).readAsBytes(), png);
      return null;
    });
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gallery, null);
    store.dispose();
    await directory.delete(recursive: true);
  });
  test('owner export reuses the probed playlist', () async {
    final paths = <String>[];
    // Stop before native FFmpeg remuxing, which is unavailable on the host.
    const stop = FormatException('segment reached');
    final streams = StreamTransfer(fetch: (uri, _) async {
      paths.add(uri.path);
      if (uri.path == '/part.mp4') throw stop;
      return StreamTransferResponse(
          uri: uri,
          contentType: 'application/vnd.apple.mpegurl',
          bytes: Stream.value(
              '#EXTM3U\n#EXTINF:1,\npart.mp4\n#EXT-X-ENDLIST\n'.codeUnits));
    });
    await expectLater(
        MediaSaver(
                store: store,
                directory: () async => directory,
                streamTransfer: streams)
            .withDownloadedFile('https://us.sinaimg.cn/clip.mp4',
                (file, mime) async {
          fail('Incomplete export');
        }, video: true),
        throwsA(same(stop)));
    expect(paths, ['/clip.mp4', '/part.mp4']);
  });
  test('private octet-stream image uses its signature for native save',
      () async {
    expect(await saver.save(url), MediaSaveResult.standard);
    expect(writes, 1);
  });
  test('a cached binary image is copied until system share completes',
      () async {
    final cached = await store.media.obtain('1', url, attachment: true);
    String? leased;
    await saver.withDownloadedFile(url, (file, mime) async {
      leased = file.path;
      expect(mime, 'image/png');
      expect(file.path, endsWith('.png'));
      expect(file.path, isNot(cached!.path));
      await cached.delete();
      expect(await file.readAsBytes(), png);
      shares++;
    });
    expect(shares, 1);
    expect(await File(leased!).exists(), isFalse);
  });
  for (final failure in ['authentication', 'html']) {
    test('$failure failure never reaches gallery or native share', () async {
      reject = failure == 'authentication';
      if (failure == 'html') bytes = '<html>Login required</html>'.codeUnits;
      await expectLater(saver.save(url), throwsA(anything));
      await expectLater(
          saver.withDownloadedFile(url, (_, __) async {
            shares++;
          }),
          throwsA(anything));
      expect(writes, 0);
      expect(shares, 0);
    });
  }
  test('paired export also rejects a revoked private attachment owner',
      () async {
    await store.media.obtain('1', url, attachment: true);
    store.owner.value = '2';
    store.owner.value = '1';
    await expectLater(
        saver.withDownloadedLivePhoto(url, 'https://img.test/a.mp4', (_) async {
          shares++;
        }),
        throwsA(isA<MediaCacheCancelled>()));
    expect(writes, 0);
    expect(shares, 0);
  });
  test('cached private files cannot be exported after owner epoch changes',
      () async {
    await store.media.obtain('1', url, attachment: true);
    store.owner.value = '2';
    store.owner.value = '1';
    await expectLater(saver.save(url), throwsA(isA<MediaCacheCancelled>()));
    await expectLater(
        saver.withDownloadedFile(url, (_, __) async {
          shares++;
        }),
        throwsA(isA<MediaCacheCancelled>()));
    expect(writes, 0);
    expect(shares, 0);
  });
}
