import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/photo_upload_processor.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/session/weibo_site.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/settings/photo_exif_settings.dart';

import 'web_session_test.dart' show MemoryCookieStore;

final _jpeg = Uint8List.fromList([
  0xff,
  0xd8,
  0xff,
  0xda,
  0,
  6,
  1,
  2,
  3,
  4,
  0xff,
  0xd9,
]);

Uint8List _pngChunk(String type, List<int> bytes) {
  final chunk = Uint8List(bytes.length + 12);
  final view = ByteData.sublistView(chunk)..setUint32(0, bytes.length);
  chunk.setRange(4, 8, ascii.encode(type));
  chunk.setRange(8, bytes.length + 8, bytes);
  view.setUint32(
    bytes.length + 8,
    photoUploadCrc32(Uint8List.sublistView(chunk, 4, bytes.length + 8)),
  );
  return chunk;
}

Uint8List _png({
  bool apng = false,
  bool invalidScanline = false,
  bool truncatedZlib = false,
}) {
  const width = 64;
  const height = 32;
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  final pixels = [
    for (var y = 0; y < height; y++) ...[
      if (invalidScanline) 5 else 0,
      for (var x = 0; x < width; x++) ...[y * 2, 20, x % 4, 255 - x],
    ],
  ];
  final compressed = ZLibCodec(level: 0).encode(pixels);
  final data =
      truncatedZlib ? compressed.sublist(0, compressed.length - 1) : compressed;
  final split = data.length ~/ 2;
  return Uint8List.fromList([
    0x89,
    0x50,
    0x4e,
    0x47,
    0x0d,
    0x0a,
    0x1a,
    0x0a,
    ..._pngChunk('IHDR', header.buffer.asUint8List()),
    ..._pngChunk('sRGB', [0]),
    ..._pngChunk('tEXt', ascii.encode('Comment\x00private metadata')),
    if (apng) ..._pngChunk('acTL', [0, 0, 0, 1, 0, 0, 0, 0]),
    ..._pngChunk('IDAT', data.sublist(0, split)),
    ..._pngChunk('IDAT', data.sublist(split)),
    ..._pngChunk('IEND', []),
  ]);
}

Future<(int, int, Uint8List)> _rgba(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return (image.width, image.height, pixels!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

TypeMatcher<FeedException> _photoFailure(Object copy) =>
    isA<FeedException>().having((e) => e.displayMessage, 'message', copy);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late File photo;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('weibo-photo-test-');
    photo = File('${directory.path}/photo.bin');
  });
  tearDown(() async {
    NativePhotoCompressor.compressOverride = null;
    PhotoExifSettings.resetForTest();
    await directory.delete(recursive: true);
  });

  group('lossless PNG recompression', () {
    test('merges IDAT chunks and preserves dimensions and RGBA', () async {
      final input = _png();
      final output = await recompressPngLossless(input);
      expect(output.length, lessThan(input.length));
      expect(latin1.decode(output), contains('sRGB'));
      expect('IDAT'.allMatches(latin1.decode(output)), hasLength(1));
      final (width, height, pixels) = await _rgba(input);
      final (newWidth, newHeight, newPixels) = await _rgba(output);
      expect((newWidth, newHeight), (width, height));
      expect(newPixels, orderedEquals(pixels));
      expect(await recompressPngLossless(output), same(output));
    });

    test('leaves APNG and invalid PNGs byte-for-byte unchanged', () async {
      final png = _png();
      final badCrc = Uint8List.fromList(png)..[30] ^= 1;
      for (final invalid in [
        _png(apng: true),
        badCrc,
        _png(invalidScanline: true),
        _png(truncatedZlib: true),
        Uint8List.sublistView(png, 0, png.length - 1),
        Uint8List.fromList([...png, 0]),
        Uint8List.fromList([0, 1, 2, 3]),
      ]) {
        expect(await recompressPngLossless(invalid), same(invalid));
      }
    });
  });

  test('photo timeout scales with size and respects the minimum and cap', () {
    const mib = 1024 * 1024;
    expect(WeiboTransport.photoUploadTimeout(2 * mib),
        const Duration(seconds: 30));
    expect(WeiboTransport.photoUploadTimeout(23 * mib),
        const Duration(seconds: 86));
    expect(WeiboTransport.photoUploadTimeout(25 * mib),
        const Duration(seconds: 90));
    expect(
        WeiboTransport.photoUploadTimeout(2 * mib,
            minimum: const Duration(seconds: 100)),
        const Duration(seconds: 100));
  });

  test('mobile fallback strips EXIF and rejects oversized compression output',
      () async {
    final large = Uint8List(PhotoUploadProcessor.defaultMobileLimitBytes)
      ..setAll(0, _png());
    await photo.writeAsBytes(large);
    final prepared = PreparedUploadPhoto(
        bytes: large,
        format: 'png',
        isOriginal: false,
        requiresDesktopChannel: true);
    var output = Uint8List.fromList([
      0xff,
      0xd8,
      0xff,
      0xe1,
      0,
      14,
      ...ascii.encode('Exif\x00\x00secret'),
      ..._jpeg.skip(2)
    ]);
    NativePhotoCompressor.compressOverride =
        (_, {required maxLongEdge, required targetBytes}) async {
      expect(targetBytes, PhotoUploadProcessor.visualLosslessTargetBytes);
      return (bytes: output, format: 'jpg', width: 16, height: 8);
    };
    final result = await PhotoUploadProcessor.compressForMobileFallback(
        photo, prepared,
        stripExif: true);
    expect(result!.bytes, orderedEquals(_jpeg));
    expect(result.visualLosslessCompressed, isTrue);
    expect(result.requiresDesktopChannel, isFalse);
    output = large;
    expect(
        await PhotoUploadProcessor.compressForMobileFallback(photo, prepared,
            stripExif: false),
        isNull);
  });

  group('prepareForUpload', () {
    test('passes a small PNG through without a native call', () async {
      final input = _png();
      await photo.writeAsBytes(input);
      var compressionCalls = 0;
      NativePhotoCompressor.compressOverride =
          (_, {required maxLongEdge, required targetBytes}) async {
        compressionCalls++;
        return null;
      };
      final result = await PhotoUploadProcessor.prepareForUpload(
        photo,
        original: false,
        stripExif: false,
      );
      expect(result.bytes, orderedEquals(input));
      expect(result.size, input.length);
      expect(result.format, 'png');
      expect(result.preferDesktopChannel, isTrue);
      expect(result.requiresDesktopChannel, isFalse);
      expect(result.visualLosslessCompressed, isFalse);
      expect(compressionCalls, 0);
    });

    test('routes original PNG to desktop and strips metadata', () async {
      final input = _png();
      await photo.writeAsBytes(input);
      final result = await PhotoUploadProcessor.prepareForUpload(
        photo,
        original: true,
        stripExif: true,
      );
      expect(result.isOriginal, isTrue);
      expect(result.preferDesktopChannel, isTrue);
      expect(result.requiresDesktopChannel, isFalse);
      expect(result.losslessPngRecompressed, isTrue);
      expect(latin1.decode(result.bytes), isNot(contains('private metadata')));
      expect(result.size, lessThan(input.length));
    });

    test('original JPEG strips EXIF without rasterizing', () async {
      await photo.writeAsBytes([
        0xff,
        0xd8,
        0xff,
        0xe1,
        0,
        14,
        ...ascii.encode('Exif\x00\x00secret'),
        ..._jpeg.skip(2),
      ]);
      final result = await PhotoUploadProcessor.prepareForUpload(
        photo,
        original: true,
        stripExif: true,
      );
      expect(result.bytes, orderedEquals(_jpeg));
      expect(result.preferDesktopChannel, isTrue);
      expect(result.requiresDesktopChannel, isFalse);
      expect(result.losslessPngRecompressed, isFalse);
    });

    test('native compression switches large static images and WebP to JPEG',
        () async {
      final inputs = [
        Uint8List(PhotoUploadProcessor.smallPassthroughBytes + 1)
          ..setAll(0, _png()),
        Uint8List.fromList(ascii.encode('RIFF\x00\x00\x00\x00WEBP')),
      ];
      var calls = 0;
      NativePhotoCompressor.compressOverride =
          (source, {required maxLongEdge, required targetBytes}) async {
        expect(source.path, photo.path);
        expect(maxLongEdge, 2560);
        expect(targetBytes, 4718592);
        calls++;
        return (bytes: _jpeg, format: 'jpg', width: 16, height: 8);
      };
      for (final input in inputs) {
        await photo.writeAsBytes(input);
        final result = await PhotoUploadProcessor.prepareForUpload(
          photo,
          original: false,
          stripExif: false,
        );
        expect(result.format, 'jpg');
        expect(result.bytes, orderedEquals(_jpeg));
        expect(result.isOriginal, isFalse);
        expect(result.preferDesktopChannel, isTrue);
        expect(result.requiresDesktopChannel, isFalse);
        expect(result.visualLosslessCompressed, isTrue);
      }
      expect(calls, 2);
    });

    test('never rasterizes GIF and routes at the exact mobile limit', () async {
      var calls = 0;
      NativePhotoCompressor.compressOverride =
          (_, {required maxLongEdge, required targetBytes}) async {
        calls++;
        return null;
      };
      const limit = PhotoUploadProcessor.defaultMobileLimitBytes;
      for (final size in [limit - 1, limit]) {
        await photo
            .writeAsBytes(Uint8List(size)..setAll(0, ascii.encode('GIF89a')));
        final result = await PhotoUploadProcessor.prepareForUpload(
          photo,
          original: false,
          stripExif: false,
        );
        expect(result.format, 'gif');
        expect(result.size, size);
        expect(result.visualLosslessCompressed, isFalse);
        expect(result.preferDesktopChannel, isTrue);
        expect(result.requiresDesktopChannel, size == limit);
        expect(
            await PhotoUploadProcessor.compressForMobileFallback(photo, result,
                stripExif: false),
            isNull);
      }
      expect(calls, 0);
    });

    test('rejects the 25 MiB boundary and empty files', () async {
      for (final size in [0, PhotoUploadProcessor.defaultMaxOriginalBytes]) {
        final file = await photo.open(mode: FileMode.write);
        try {
          if (size > 0) {
            await file.writeFrom(ascii.encode('GIF89a'));
            await file.truncate(size);
          }
        } finally {
          await file.close();
        }
        for (final original in [false, true]) {
          await expectLater(
            PhotoUploadProcessor.prepareForUpload(
              photo,
              original: original,
              stripExif: false,
            ),
            throwsA(_photoFailure(Copy.composerPhotoTooLarge)),
          );
        }
      }
    });
  });

  group('desktop upload PID parser', () {
    test('accepts each response layout and an alternate pics key', () {
      for (final body in [
        '{"data":{"pics":{"pic_2":{"pid":"ignored"},"pic_1":{"pid":"a_1-B"}}}}',
        '{"data":{"pics":{"bad":{"pid":"!"},"other":{"pid":"a_1-B"}}}}',
        '{"pic":{"pid":"a_1-B"}}',
        '{"data":{"pid":"a_1-B"}}',
        '{"pid":"a_1-B"}',
        '{"pic_id":"a_1-B"}',
      ]) {
        expect(parseDesktopPicUploadPid(body), 'a_1-B');
      }
    });

    test('unwraps JSONP, script and window.top assignments', () {
      for (final body in [
        ' callback({"pid":"abc"}); ',
        '<script>callback({"pid":"abc"});</script>',
        'window.top.location=callback({"pid":"abc"})',
      ]) {
        expect(parseDesktopPicUploadPid(body), 'abc');
      }
    });

    test('rejects invalid JSON and missing or unsafe PIDs', () {
      for (final body in [
        '[{"pid":"abc"}]',
        '{"pid":42}',
        '{"pid":""}',
        '{"pid":"../abc"}',
        '{"pid":"abc space"}',
        '{"pid":"abc\\n"}',
        '{"pid":"abc"',
        '{"code":"A00006"}',
      ]) {
        expect(parseDesktopPicUploadPid(body), isNull, reason: body);
      }
    });
  });

  group('desktop photo upload', () {
    test('posts 20 MiB with unsigned CRC32 and MD5 in the raw query', () async {
      const size = 20 * 1024 * 1024;
      final input = Uint8List(size)..setAll(0, _jpeg);
      final client =
          _Client([(200, '{"data":{"pics":{"pic_1":{"pid":"pid_20"}}}}')]);
      final result = await _withTransport(
          client,
          (transport) => transport.uploadDesktopPostPhoto(photo,
              uid: '123', preparedBytes: input));
      final (uri, request) = client.requests.single;
      expect(result, {
        'ok': 1,
        'pic_id': 'pid_20',
        'channel': 'desktop',
        'endpoint': '/interface/upload.php',
      });
      expect(uri.origin, 'https://picupload.weibo.com');
      expect(uri.path, '/interface/upload.php');
      expect(uri.queryParameters, {
        'file_source': '1',
        'cs': '2613657861',
        'ent': 'miniblog',
        'appid': '339644097',
        'uid': '123',
        'raw_md5': 'f15e67bc37947d6a9714c72fcc77725f',
        'ori': '1',
        'mpos': '1',
        'nick': '0',
        'pri': 'null',
        'request_id': matches(r'^\d+$'),
        'file_size': '$size',
      });
      expect(request.headers.values,
          containsPair('content-type', 'application/octet-stream'));
      expect(request.headers.values,
          containsPair('referer', 'https://weibo.com/'));
      expect(
          request.headers.values, containsPair('Origin', 'https://weibo.com'));
      expect(request.headers.values,
          containsPair('user-agent', 'test-user-agent'));
      expect(request.headers.values,
          containsPair('cookie', 'SUB=old-test-session'));
      expect(request.headers.values, isNot(contains('MWeibo-Pwa')));
      expect(request.followRedirects, isFalse);
      expect(request.contentLength, size);
      expect(identical(request.bytes.single, input), isTrue);
    });

    test('falls back to pic1 multipart after a response without a PID',
        () async {
      await photo.writeAsBytes(_jpeg);
      final client = _Client(
          [(200, '{"data":{}}'), (200, 'cb({"pic":{"pid":"backup"}})')]);
      final result = await _withTransport(
          client,
          (transport) => transport.uploadDesktopPostPhoto(photo,
              uid: '123', original: false));
      expect(result['pic_id'], 'backup');
      expect(result['endpoint'], '/interface/pic_upload.php');
      expect(client.requests, hasLength(2));
      expect(client.requests.first.$1.queryParameters['ori'], '0');
      final (uri, request) = client.requests.last;
      expect(uri.path, '/interface/pic_upload.php');
      expect(uri.queryParameters, {
        'app': 'miniblog',
        's': 'json',
        'data': '1',
        'ori': '0',
        'mime': 'image/jpeg',
        'marks': '0',
        'logo': '',
      });
      expect(request.headers.values['content-type'],
          startsWith('multipart/form-data; boundary='));
      expect(latin1.decode(request.bytes.first),
          contains('name="pic1"; filename="photo.jpg"'));
      expect(request.bytes[1], orderedEquals(_jpeg));
      expect(request.contentLength,
          request.bytes.fold(0, (n, part) => n + part.length));
    });

    test('ends on authentication or rate limits without fallback', () async {
      for (final (status, body, needsSession) in [
        (401, '', true),
        (302, '', true),
        (200, '{"code":"A00006"}', true),
        (
          200,
          '<script>window.top.location="https://passport.weibo.com/login";</script>',
          true
        ),
        (429, '', false),
      ]) {
        final client = _Client([(status, body)]);
        var rejections = 0;
        await _withTransport(client, (transport) async {
          transport.session.onAuthenticationRejected = () => rejections++;
          await expectLater(
            transport.uploadDesktopPostPhoto(photo,
                uid: '123', preparedBytes: _jpeg),
            throwsA(_photoFailure(Copy.composerPhotoUploadFailed)
                .having((e) => e.needsSession, 'needsSession', needsSession)
                .having((e) => e.rateLimited, 'rateLimited', !needsSession)),
          );
          expect(transport.isRateLimited, !needsSession);
        });
        expect(rejections, needsSession ? 1 : 0);
        expect(client.requests, hasLength(1));
      }
    });

    test('rejects input at the 25 MiB limit before making a request', () async {
      final client = _Client([]);
      final input = Uint8List(25 * 1024 * 1024)..setAll(0, _jpeg);
      await _withTransport(client, (transport) async {
        await expectLater(
          transport.uploadDesktopPostPhoto(photo,
              uid: '123', preparedBytes: input),
          throwsA(_photoFailure(Copy.composerPhotoTooLarge)),
        );
      });
      expect(client.requests, isEmpty);
    });
  });

  test(
      'mobile upload accepts legacy files and bypasses EXIF for prepared bytes',
      () async {
    PhotoExifSettings.resetForTest(enabled: true);
    await photo.writeAsBytes(_jpeg);
    final client = _Client(List.filled(2, (200, '{"ok":1}')));
    final prepared = Uint8List.fromList(ascii.encode('BMprepared'));
    await _withTransport(client, (transport) async {
      await transport.uploadPostPhoto(photo, 'token');
      await transport.uploadPostPhoto(
        File('${directory.path}/missing'),
        'token',
        preparedBytes: prepared,
        preparedFormat: 'bmp',
      );
      await expectLater(
        transport.uploadPostPhoto(photo, 'token',
            preparedBytes: prepared, preparedFormat: 'svg'),
        throwsA(_photoFailure(Copy.composerUnsupportedPhoto)),
      );
      await expectLater(
        transport.uploadPostPhoto(photo, 'token',
            preparedBytes: Uint8List(5 * 1024 * 1024)),
        throwsA(_photoFailure(Copy.composerPhotoTooLarge)),
      );
    }, site: WeiboSite.mobile);
    expect(client.requests, hasLength(2));
    for (final (uri, request) in client.requests) {
      expect(uri.toString(), 'https://m.weibo.cn/api/statuses/uploadPic');
      expect(latin1.decode(request.bytes.first),
          contains('name="st"\r\n\r\ntoken'));
      expect(latin1.decode(request.bytes.first),
          contains('name="pic"; filename="photo.'));
    }
    expect(client.requests[0].$2.bytes[1], orderedEquals(_jpeg));
    expect(client.requests[1].$2.bytes[1], orderedEquals(prepared));
  });
}

Future<T> _withTransport<T>(
  _Client client,
  Future<T> Function(WeiboTransport) run, {
  WeiboSite site = WeiboSite.desktop,
}) =>
    HttpOverrides.runZoned(() async {
      final session = WebSession(site: site, store: MemoryCookieStore());
      final transport = WeiboTransport(session);
      try {
        return await run(transport);
      } finally {
        transport.close();
        session.dispose();
      }
    }, createHttpClient: (_) => client);

class _Client implements HttpClient {
  _Client(this.responses);

  final List<(int, String)> responses;
  final requests = <(Uri, _Request)>[];

  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    final (status, body) = responses[requests.length];
    final request = _Request(_Response(status, body));
    requests.add((url, request));
    return request;
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  final values = <String, Object>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements HttpClientRequest {
  _Request(this.response);

  final _Response response;
  final bytes = <List<int>>[];

  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  int contentLength = -1;

  @override
  void add(List<int> data) => bytes.add(data);

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    bytes.add(await stream
        .fold(BytesBuilder(), (builder, data) => builder..add(data))
        .then((builder) => builder.takeBytes()));
  }

  @override
  Future<HttpClientResponse> close() async => response;

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  _Response(this.statusCode, this.body);

  @override
  final int statusCode;
  final String body;

  @override
  List<Cookie> get cookies => const [];

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream.value(utf8.encode(body)).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
