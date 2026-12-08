import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/media_saver.dart';
import 'package:flutterweibo/feed/stream_transfer.dart';
import 'package:flutterweibo/reading/media_cache.dart';

class _Headers implements HttpHeaders {
  _Headers([this.contentType]);
  @override
  ContentType? contentType;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.statusCode, String mime, this.bytes)
      : headers = _Headers(ContentType.parse(mime));
  @override
  final int statusCode;
  @override
  final HttpHeaders headers;
  final List<int> bytes;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(bytes).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.response);
  final _Response response;
  @override
  final HttpHeaders headers = _Headers();
  @override
  Future<HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements HttpClient {
  _Client({this.failVideo = false, this.gif = false});
  final bool failVideo, gif;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> getUrl(Uri uri) async => _Request(uri.path
          .endsWith('.mp4')
      ? _Response(failVideo ? 403 : 200, 'video/mp4', [0, 1, 2, 3])
      : _Response(200, gif ? 'image/gif' : 'image/jpeg', [255, 216, 255, 217]));
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('weibo/media_save');
  late Directory directory;
  setUp(() async =>
      directory = await Directory.systemTemp.createTemp('media-save-test-'));
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await directory.delete(recursive: true);
  });
  test(
      'media sharing keeps the downloaded file until the system operation completes',
      () async {
    final started = Completer<File>(), release = Completer<void>();
    final saver =
        MediaSaver(client: () => _Client(), directory: () async => directory);
    final pending = saver.withDownloadedFile(
        'https://wx1.sinaimg.cn/large/image.jpg', (file, mime) async {
      expect(mime, 'image/jpeg');
      expect(await file.readAsBytes(), [255, 216, 255, 217]);
      started.complete(file);
      await release.future;
    });
    final file = await started.future;
    expect(await file.exists(), isTrue);
    release.complete();
    await pending;
    expect(await file.exists(), isFalse);
    expect(await directory.list().toList(), isEmpty);
  });
  test('live photo sharing retains the prepared pair until sharing completes',
      () async {
    final started = Completer<File>(), release = Completer<void>();
    final methods = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method == 'releaseLivePhoto') return null;
      if (call.method == 'shareLivePhoto') {
        final args = call.arguments as Map;
        expect(args['imagePath'], endsWith('/paired.jpg'));
        expect(args['videoPath'], endsWith('/paired.mov'));
        expect(args['origin'],
            {'x': 1.0, 'y': 2.0, 'width': 30.0, 'height': 40.0});
        return null;
      }
      final args = call.arguments as Map;
      expect(await File(args['imagePath']).readAsBytes(), [255, 216, 255, 217]);
      expect(await File(args['videoPath']).readAsBytes(), [0, 1, 2, 3]);
      final directory = File(args['imagePath']).parent;
      final image =
          await File('${directory.path}/paired.jpg').writeAsBytes([1, 2]);
      final video =
          await File('${directory.path}/paired.mov').writeAsBytes([3, 4]);
      return {
        'kind': 'livePhoto',
        'imagePath': image.path,
        'videoPath': video.path
      };
    });
    final pending =
        MediaSaver(client: () => _Client(), directory: () async => directory)
            .withDownloadedLivePhoto(
                'https://img.test/a.jpg', 'https://img.test/a.mp4',
                (asset) async {
      expect(asset.kind, MediaSaveResult.livePhoto);
      expect(await asset.video!.readAsBytes(), [3, 4]);
      started.complete(asset.image);
      await release.future;
      await asset
          .shareNative(origin: {'x': 1, 'y': 2, 'width': 30, 'height': 40});
    });
    final image = await started.future;
    expect(await image.exists(), isTrue);
    release.complete();
    await pending;
    expect(methods, ['prepareLivePhoto', 'shareLivePhoto', 'releaseLivePhoto']);
    expect(await directory.list().toList(), isEmpty);
  });
  test('failed paired share preparation cannot offer a still to sharing',
      () async {
    var shared = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel,
            (_) async => throw PlatformException(code: 'live_photo_failed'));
    final saver =
        MediaSaver(client: () => _Client(), directory: () async => directory);
    await expectLater(
        saver.withDownloadedLivePhoto(
            'https://img.test/a.jpg', 'https://img.test/a.mp4', (_) async {
          shared = true;
        }),
        throwsA(isA<PlatformException>()));
    expect(shared, isFalse);
    expect(await directory.list().toList(), isEmpty);
  });
  test('cancel during pair preparation prevents opening the share sheet',
      () async {
    var active = true, shared = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'releaseLivePhoto') return null;
      active = false;
      final args = call.arguments as Map;
      return {'kind': 'motionPhoto', 'imagePath': args['imagePath']};
    });
    final saver = MediaSaver(
        client: () => _Client(),
        directory: () async => directory,
        isActive: () => active);
    await expectLater(
        saver.withDownloadedLivePhoto(
            'https://img.test/a.jpg', 'https://img.test/a.mp4', (_) async {
          shared = true;
        }),
        throwsA(isA<MediaCacheCancelled>()));
    expect(shared, isFalse);
    expect(await directory.list().toList(), isEmpty);
  });
  test(
      'Android paired sharing offers the prepared motion container as one file',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'releaseLivePhoto') return null;
      final args = call.arguments as Map;
      final motion =
          await File('${File(args['imagePath']).parent.path}/paired.MP.jpg')
              .writeAsBytes([255, 216, 255, 217, 0, 1, 2, 3]);
      return {'kind': 'motionPhoto', 'imagePath': motion.path};
    });
    await MediaSaver(client: () => _Client(), directory: () async => directory)
        .withDownloadedLivePhoto(
            'https://img.test/a.jpg', 'https://img.test/a.mp4', (asset) async {
      expect(asset.kind, MediaSaveResult.motionPhoto);
      expect(asset.video, isNull);
      expect(asset.image.path, endsWith('MP.jpg'));
      expect(await asset.image.readAsBytes(), [255, 216, 255, 217, 0, 1, 2, 3]);
    });
    expect(await directory.list().toList(), isEmpty);
  });
  test('failed motion download never prepares or shares a still', () async {
    final methods = <String>[];
    var shared = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return null;
    });
    await expectLater(
        MediaSaver(
                client: () => _Client(failVideo: true),
                directory: () async => directory)
            .withDownloadedLivePhoto(
                'https://img.test/a.jpg', 'https://img.test/a.mp4', (_) async {
          shared = true;
        }),
        throwsA(isA<HttpException>()));
    expect(shared, isFalse);
    expect(methods, isNot(contains('prepareLivePhoto')));
    expect(await directory.list().toList(), isEmpty);
  });
  test('a malformed native pair cannot be shared as a Live Photo', () async {
    var shared = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'releaseLivePhoto') return null;
      return {
        'kind': 'livePhoto',
        'imagePath': (call.arguments as Map)['imagePath']
      };
    });
    await expectLater(
        MediaSaver(client: () => _Client(), directory: () async => directory)
            .withDownloadedLivePhoto(
                'https://img.test/a.jpg', 'https://img.test/a.mp4', (_) async {
          shared = true;
        }),
        throwsA(isA<PlatformException>()));
    expect(shared, isFalse);
    expect(await directory.list().toList(), isEmpty);
  });
  test(
      'live photo saving passes both completed resources to one native pair operation',
      () async {
    final methods = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      final args = Map<String, dynamic>.from(call.arguments as Map);
      expect(await File(args['imagePath']).readAsBytes(), [255, 216, 255, 217]);
      expect(await File(args['videoPath']).readAsBytes(), [0, 1, 2, 3]);
      return 'motionPhoto';
    });
    final saver =
        MediaSaver(client: () => _Client(), directory: () async => directory);
    expect(
        await saver.save('https://img.test/a.jpg',
            livePhotoVideoUrl: 'https://img.test/a.mp4'),
        MediaSaveResult.motionPhoto);
    expect(methods, ['saveLivePhoto']);
    expect(await directory.list().toList(), isEmpty);
  });
  test('a failed paired video download never saves only the still', () async {
    var writes = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
      writes++;
      return null;
    });
    final saver = MediaSaver(
        client: () => _Client(failVideo: true),
        directory: () async => directory);
    await expectLater(
        saver.save('https://img.test/a.jpg',
            livePhotoVideoUrl: 'https://img.test/a.mp4'),
        throwsA(isA<HttpException>()));
    expect(writes, 0);
    expect(await directory.list().toList(), isEmpty);
  });
  test(
      'GIF saving keeps its original animation format instead of pairing a movie',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'save');
      final args = call.arguments as Map;
      expect(args['mime'], 'image/gif');
      expect(args['path'], endsWith('.gif'));
      return null;
    });
    final saver = MediaSaver(
        client: () => _Client(gif: true), directory: () async => directory);
    expect(
        await saver.save('https://img.test/a.gif'), MediaSaveResult.standard);
  });
  test(
      'native pair rejection is propagated and temporary resources are removed',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel,
            (_) async => throw PlatformException(code: 'live_photo_failed'));
    final saver =
        MediaSaver(client: () => _Client(), directory: () async => directory);
    await expectLater(
        saver.save('https://img.test/a.jpg',
            livePhotoVideoUrl: 'https://img.test/a.mp4'),
        throwsA(isA<PlatformException>()));
    expect(await directory.list().toList(), isEmpty);
  });
  test(
      'Live Photo video with empty Content-Type or proxy URL resolves from magic bytes',
      () async {
    final movBytes = <int>[
      0, 0, 0, 20, // box size
      0x66, 0x74, 0x79, 0x70, // 'ftyp'
      0x71, 0x74, 0x20, 0x20, // 'qt  '
      0, 0, 0, 0, 0, 0, 0, 0,
    ];
    String? savedVideoPath;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'saveLivePhoto');
      final args = Map<String, dynamic>.from(call.arguments as Map);
      savedVideoPath = args['videoPath'] as String?;
      expect(await File(savedVideoPath!).readAsBytes(), movBytes);
      return 'livePhoto';
    });
    final streams = StreamTransfer(
      fetch: (uri, _) async => StreamTransferResponse(
        bytes: Stream.value(movBytes),
        contentType: '', // Missing Content-Type from Sina CDN
        uri: Uri.parse('https://us.sinaimg.cn/live_clip_no_ext'),
      ),
    );
    final saver = MediaSaver(
      client: () => _Client(),
      directory: () async => directory,
      streamTransfer: streams,
    );
    final result = await saver.save(
      'https://img.test/a.jpg',
      livePhotoVideoUrl:
          'https://video.weibo.com/media/play?livephoto=https%3A%2F%2Fus.sinaimg.cn%2Fabc.mov',
    );
    expect(result, MediaSaveResult.livePhoto);
    expect(savedVideoPath, endsWith('.mov'));
    expect(await directory.list().toList(), isEmpty);
  });
  test(
      'Live Photo video falls back to direct HttpClient when StreamTransfer rejects edge CDN redirect',
      () async {
    String? savedVideoPath;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'saveLivePhoto');
      final args = Map<String, dynamic>.from(call.arguments as Map);
      savedVideoPath = args['videoPath'] as String?;
      return 'motionPhoto';
    });
    final streams = StreamTransfer(
      fetch: (_, __) async =>
          throw const FormatException('Unsupported stream URL'),
    );
    final saver = MediaSaver(
      client: () => _Client(),
      directory: () async => directory,
      streamTransfer: streams,
    );
    final result = await saver.save(
      'https://wx1.sinaimg.cn/large/a.jpg',
      livePhotoVideoUrl: 'https://livephoto.us.sinaimg.cn/002clip.mp4',
    );
    expect(result, MediaSaveResult.motionPhoto);
    expect(savedVideoPath, endsWith('.mp4'));
    expect(await directory.list().toList(), isEmpty);
  });
}
