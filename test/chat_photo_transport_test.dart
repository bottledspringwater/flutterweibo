import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/session/weibo_transport.dart';
import 'package:flutterweibo/session/web_session.dart';
import 'package:flutterweibo/settings/photo_exif_settings.dart';
import 'web_session_test.dart' show MemoryCookieStore;

class _Headers implements io.HttpHeaders {
  final values = <String, Object>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request implements io.HttpClientRequest {
  final bytes = <int>[];
  @override
  final headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  int contentLength = -1;
  @override
  void add(List<int> data) => bytes.addAll(data);
  @override
  Future<void> addStream(Stream<List<int>> data) async {
    await for (final part in data) {
      add(part);
    }
  }

  @override
  Future<io.HttpClientResponse> close() async => _Response();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Response extends Stream<List<int>> implements io.HttpClientResponse {
  @override
  int get statusCode => 200;
  @override
  List<io.Cookie> get cookies => [];
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(utf8.encode('{"ok":1,"data":{"fids":"private-fid"}}'))
          .listen(onData,
              onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements io.HttpClient {
  final requests = <(Uri, _Request)>[];
  @override
  Duration? connectionTimeout;
  @override
  Future<io.HttpClientRequest> postUrl(Uri uri) async {
    final r = _Request();
    requests.add((uri, r));
    return r;
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
      'chat multipart uses file and private target rather than public pic upload',
      () async {
    final dir = await io.Directory.systemTemp.createTemp('chat-upload-');
    addTearDown(() => dir.delete(recursive: true));
    final photo = await io.File('${dir.path}/photo.png')
        .writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10]);
    final client = _Client();
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(store: MemoryCookieStore()),
          transport = WeiboTransport(WebSession(store: MemoryCookieStore()));
      addTearDown(session.dispose);
      addTearDown(transport.session.dispose);
      addTearDown(transport.close);
      for (final group in [false, true]) {
        await transport.uploadChatPhoto(photo, 'token', '2', group: group);
      }
    }, createHttpClient: (_) => client);
    expect(client.requests, hasLength(2));
    for (var i = 0; i < 2; i++) {
      final (uri, request) = client.requests[i];
      expect(uri.toString(), 'https://m.weibo.cn/api/chat/upload');
      expect(request.followRedirects, false);
      final body = latin1.decode(request.bytes);
      expect(body, contains('name="file"; filename="photo.png"'));
      expect(body, contains(i == 0 ? 'name="tuid"' : 'name="tochatid"'));
      expect(body, isNot(contains('name="pic"')));
      expect(request.contentLength, request.bytes.length);
    }
  });
  test('legacy post draft uploads a JPEG without its attached movie', () async {
    final directory =
        await io.Directory.systemTemp.createTemp('legacy-motion-');
    addTearDown(() => directory.delete(recursive: true));
    // Multipart preservation of a synthetic frame with two scans,
    // a stuffed FF byte, a restart marker and a standalone TEM marker.
    const still = [
      0xff,
      0xd8,
      0xff,
      0x01,
      0xff,
      0xc2,
      0,
      11,
      8,
      0,
      1,
      0,
      1,
      1,
      1,
      0x11,
      0,
      0xff,
      0xda,
      0,
      8,
      1,
      1,
      0,
      0,
      0,
      0,
      0xff,
      0,
      0xff,
      0xd0,
      0xff,
      0xda,
      0,
      8,
      1,
      1,
      0,
      1,
      63,
      0,
      0,
      0xff,
      0xd9,
    ];
    final photo = await io.File('${directory.path}/photo.jpg').writeAsBytes([
      ...still,
      0,
      0,
      0,
      20,
      ...ascii.encode('ftypisom'),
      0,
      0,
      0,
      0,
      ...ascii.encode('mp42'),
    ]);

    final client = _Client();
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(store: MemoryCookieStore());
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);
      await transport.uploadPostPhoto(photo, 'token');
    }, createHttpClient: (_) => client);

    final (uri, request) = client.requests.single;
    final body = latin1.decode(request.bytes);
    expect(uri.path, '/api/statuses/uploadPic');
    expect(body, contains('name="pic"; filename="photo.jpg"'));
    expect(
        body,
        contains(
            'Content-Type: image/jpeg\r\n\r\n${latin1.decode(still)}\r\n--'));
    expect(body, isNot(contains('ftyp')));
    expect(request.contentLength, request.bytes.length);
  });

  test('chatUpload uses magic-byte format detection instead of filename suffix',
      () async {
    final dir = await io.Directory.systemTemp.createTemp('chat-magic-');
    addTearDown(() => dir.delete(recursive: true));

    final misnamedHeic = await io.File('${dir.path}/disguised.jpg').writeAsBytes([
      0, 0, 0, 20, ...ascii.encode('ftypheic'), 0, 0, 0, 0, ...ascii.encode('mif1'),
    ]);
    final misnamedWebp = await io.File('${dir.path}/disguised_webp.jpg').writeAsBytes([
      ...ascii.encode('RIFF'),
      12, 0, 0, 0,
      ...ascii.encode('WEBP'),
      ...ascii.encode('VP8 '),
      0, 0, 0, 0,
    ]);
    final validJpegWithWrongExt =
        await io.File('${dir.path}/photo.bin').writeAsBytes([
      0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x06, 1, 2, 3, 4, 0xFF, 0xD9,
    ]);

    final client = _Client();
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(store: MemoryCookieStore());
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);

      await expectLater(
        transport.uploadChatPhoto(misnamedHeic, 'token', '2', group: false),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.chatPhotoUnsupported)),
      );
      await expectLater(
        transport.uploadChatPhoto(misnamedWebp, 'token', '2', group: false),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.chatPhotoUnsupported)),
      );
      expect(client.requests, isEmpty);

      await transport.uploadChatPhoto(validJpegWithWrongExt, 'token', '2',
          group: false);
    }, createHttpClient: (_) => client);

    final (_, request) = client.requests.single;
    final body = latin1.decode(request.bytes);
    expect(body, contains('filename="photo.jpg"'));
    expect(body, contains('Content-Type: image/jpeg'));
  });

  test(
      'PhotoExifSettings strict mode strips chat/post metadata and fails closed on unsupported or malformed images',
      () async {
    PhotoExifSettings.resetForTest(enabled: true);
    addTearDown(() => PhotoExifSettings.resetForTest());

    final dir = await io.Directory.systemTemp.createTemp('exif-strict-upload-');
    addTearDown(() => dir.delete(recursive: true));

    final app1Gps = Uint8List.fromList([
      0xFF,
      0xE1,
      0,
      19,
      ...ascii.encode('Exif\x00\x00GPS_SECRET!'),
    ]);
    final jpegWithGpsAndTrailer =
        await io.File('${dir.path}/motion.jpg').writeAsBytes([
      0xFF, 0xD8,
      ...app1Gps,
      0xFF, 0xDA, 0x00, 0x06, 1, 2, 3, 4,
      0xFF, 0xD9,
      0, 0, 0, 16, ...ascii.encode('ftypmp42'), 0, 0, 0, 0,
      0xFF, 0xD8, 0xFF, 0xE1, 0, 14, ...ascii.encode('Exif\x00\x00GAINMAP'), 0xFF, 0xD9,
    ]);

    final truncatedPng = await io.File('${dir.path}/bad.png')
        .writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10]);
    final bmp = await io.File('${dir.path}/photo.bmp')
        .writeAsBytes([0x42, 0x4D, 10, 0, 0, 0, 0, 0, 0, 0]);

    final client = _Client();
    await io.HttpOverrides.runZoned(() async {
      final session = WebSession(store: MemoryCookieStore());
      final transport = WeiboTransport(session);
      addTearDown(session.dispose);
      addTearDown(transport.close);

      await expectLater(
        transport.uploadChatPhoto(truncatedPng, 'token', '2', group: false),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.chatPhotoUnsupported)),
      );
      await expectLater(
        transport.uploadPostPhoto(bmp, 'token'),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.composerUnsupportedPhoto)),
      );
      expect(client.requests, isEmpty);

      await transport.uploadChatPhoto(jpegWithGpsAndTrailer, 'token', '2',
          group: false);
      await transport.uploadPostPhoto(jpegWithGpsAndTrailer, 'token');
    }, createHttpClient: (_) => client);

    expect(client.requests, hasLength(2));
    for (final (_, request) in client.requests) {
      final body = latin1.decode(request.bytes);
      expect(body, isNot(contains('GPS_SECRET')));
      expect(body, isNot(contains('ftyp')));
      expect(body, isNot(contains('GAINMAP')));
      expect(request.contentLength, request.bytes.length);
    }
  });
}
