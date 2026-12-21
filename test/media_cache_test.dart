import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutterweibo/diagnostics/diagnostic_log.dart';
import 'package:flutterweibo/feed/stream_transfer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/reading_store.dart';

void main() {
  late Directory dir;
  late ReadingStore store;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('media-cache-');
    store = ReadingStore(directory: () async => dir)..owner.value = '1';
    await store.initializeStorage();
  });
  tearDown(() async {
    store.dispose();
    await dir.delete(recursive: true);
  });
  const url = 'https://wx1.sinaimg.cn/large/test.jpg?signature=one';
  const privateUrl =
      'https://wx4.sinaimg.cn/orj360/123456789/006privatePid.JPG?token=secret';

  test('media diagnostic paths only contain allowlisted buckets', () {
    expect(sanitizedMediaDiagnosticPath(Uri.parse('$privateUrl#private')),
        '/media/wx4/orj360/jpg');
    expect(
        sanitizedMediaDiagnosticPath(Uri.parse(
            'https://abcdefabcdefabcd.sinaimg.cn/123456789/private.token')),
        '/media/other/other/none');
    expect(
        sanitizedMediaDiagnosticPath(Uri.parse(
            'https://uid123456789.weibocdn.com/private/large/pid.mp4')),
        '/media/other/other/mp4');
    expect(sanitizedMediaDiagnosticPath(Uri.parse('https://ss16.sinaimg.cn')),
        '/media/ss16/other/none');
  });

  test('a media HTTP 404 records only the sanitized path', () async {
    final transfer = StreamTransfer(client: _MissingMediaClient.new);
    await expectLater(
        transfer.fetch(Uri.parse(privateUrl)), throwsA(isA<HttpException>()));
    final event = Map.of(DiagnosticLog.app.snapshot().last)..remove('atMs');
    expect(event, {
      'event': 'http',
      'outcome': 'failed',
      'stage': 'response',
      'path': '/media/wx4/orj360/jpg',
      'http': 404,
    });
  });

  test('generic image MIME requires an image extension or legacy Sina path',
      () async {
    const legacy =
        'https://ss1.sinaimg.cn/large/0123456789abcdef0123456789abcdef&690';
    const jpg = 'https://wx1.sinaimg.cn/large/photo.jpg';
    var index = 0;
    for (final mime in [
      'application/octet-stream',
      '',
      'binary/octet-stream',
      'text/html',
      'application/json'
    ]) {
      final cache = MediaCache(store,
          fetch: (_) async => MediaResponse(
              bytes: Stream.value([1, 2, 3]), contentType: mime, length: 3));
      for (final path in [jpg, legacy, 'https://wx1.sinaimg.cn/large/photo']) {
        final result = cache.obtain('1', '$path?case=${index++}');
        if ((path == jpg || path == legacy) &&
            mime != 'text/html' &&
            mime != 'application/json') {
          expect(await (await result)!.readAsBytes(), [1, 2, 3]);
        } else {
          await expectLater(result, throwsFormatException);
        }
      }
    }
  });

  test('an invalid MIME type records only the sanitized effective path',
      () async {
    final cache = MediaCache(store,
        fetch: (_) async => MediaResponse(
            bytes: const Stream.empty(),
            contentType: 'text/html',
            uri: Uri.parse(privateUrl)));
    await expectLater(cache.obtain('1', url), throwsFormatException);
    final event = Map.of(DiagnosticLog.app.snapshot().last)..remove('atMs');
    expect(event, {
      'event': 'http',
      'outcome': 'invalidResponse',
      'stage': 'response',
      'reason': 'invalidResponse',
      'path': '/media/wx4/orj360/jpg',
    });
  });

  test('chat files use the shared quota and cannot reuse HTML error pages',
      () async {
    const fileUrl = 'https://attachment.api.weibo.com/2/mss/msget?fid=file';
    final cache = MediaCache(store,
        attachmentFetch: (_, __) async => MediaResponse(
            bytes: Stream.value([37, 80, 68, 70]),
            contentType: 'application/pdf',
            length: 4));
    final saved = await cache.obtain('1', fileUrl, attachment: true);
    expect(await saved!.readAsBytes(), [37, 80, 68, 70]);
    expect((await store.cachedMedia('1', fileUrl))!.path, saved.path);
    expect(store.usage.value.usedBytes, greaterThanOrEqualTo(4));
    final bad = MediaCache(store,
        attachmentFetch: (_, __) async =>
            MediaResponse(bytes: Stream.value([1]), contentType: 'text/html'));
    await expectLater(bad.obtain('1', '$fileUrl-error', attachment: true),
        throwsFormatException);
  });
  test('video downloads report a 0..1 fraction while bytes arrive', () async {
    final body = StreamController<List<int>>();
    final cache = MediaCache(store,
        fetch: (_) async => MediaResponse(
            bytes: body.stream, contentType: 'video/mp4', length: 100));
    final fractions = <double?>[];
    final pending = cache.obtainLease(
        '1', 'https://f.video.weibocdn.com/live.mp4',
        video: true, fractionProgress: fractions.add);
    body.add(List.filled(40, 1));
    while (fractions.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(fractions.last, .4);
    body.add(List.filled(60, 1));
    await body.close();
    final lease = await pending;
    expect(fractions.last, 1.0);
    expect(lease, isNotNull);
    lease!.release();
  });
  test('a late media response is closed after timeout', () async {
    final pending = Completer<MediaResponse>();
    final cache = MediaCache(store, fetch: (_) => pending.future);
    var closes = 0;
    await runZoned(() async {
      await expectLater(
          cache.obtain('1', url), throwsA(isA<TimeoutException>()));
    },
        zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, callback) =>
                parent.createTimer(
                    zone,
                    duration == const Duration(seconds: 30)
                        ? Duration.zero
                        : duration,
                    callback)));
    pending.complete(MediaResponse(
        bytes: const Stream.empty(),
        contentType: 'image/jpeg',
        close: () => closes++));
    await Future<void>.delayed(Duration.zero);
    expect(closes, 1);
  });
  test('leaving and returning to an owner invalidates the previous media job',
      () async {
    final started = Completer<void>(), gate = Completer<void>();
    final cache = MediaCache(store, fetch: (_) async {
      started.complete();
      await gate.future;
      return MediaResponse(bytes: Stream.value([1]), contentType: 'image/jpeg');
    });
    final pending = cache.obtain('1', url);
    await started.future;
    store.owner.value = '2';
    store.owner.value = '1';
    gate.complete();
    await expectLater(pending, throwsA(isA<MediaCacheCancelled>()));
    expect(await cache.cached('1', url), isNull);
  });
  test('a file evicted before promotion cannot become a protected download',
      () async {
    final missing = File('${dir.path}/reading-v1/1/media/evicted.img');
    await expectLater(
        store.protectMedia('1', missing, 'download:missing', store.generation),
        throwsA(isA<FileSystemException>()));
  });
  test(
      'a lower budget cannot discard protected records or accept an impossible limit',
      () async {
    await store.saveSharedSnapshot(
        '1', 'saved', {'body': 'x' * (8 * 1024 * 1024)},
        protect: true);
    final file = File('${dir.path}/reading-v1/1/media/protected.img');
    await file.parent.create(recursive: true);
    final handle = await file.open(mode: FileMode.write);
    await handle.truncate(26 * 1024 * 1024);
    await handle.close();
    await store.protectMedia('1', file, 'download:test', store.generation);
    await store.refreshStorage();
    await expectLater(
        store.setStorageLimit(32), throwsA(isA<OfflineStorageFull>()));
    expect(store.usage.value.limitMb, 64);
    expect(await file.exists(), true);
    expect((await store.loadSharedSnapshot('1', 'saved'))['body'],
        hasLength(8 * 1024 * 1024));
  });
  test(
      'concurrent consumers share the file and a protected copy keeps the same path',
      () async {
    final gate = Completer<void>();
    var reads = 0;
    final cache = MediaCache(store, fetch: (uri) async {
      reads++;
      await gate.future;
      return MediaResponse(
          bytes: Stream.value([1, 2, 3]), contentType: 'image/jpeg');
    });
    final first = cache.obtain('1', url);
    final second = cache.obtain('1', url, protect: true, tag: '1:7');
    gate.complete();
    final results = await Future.wait([first, second]);
    expect(await results[0]!.readAsBytes(), [1, 2, 3]);
    expect(results[0]!.path, results[1]!.path);
    expect(reads, 1);
    await store.clearAll();
    expect(await results[0]!.exists(), true);
    expect(await cache.cached('2', url), isNull);
  });
  test(
      'signed URL variants are distinct and stale account results never commit',
      () async {
    final gate = Completer<void>();
    final cache = MediaCache(store, fetch: (_) async {
      await gate.future;
      return MediaResponse(bytes: Stream.value([1]), contentType: 'image/jpeg');
    });
    final pending = cache.obtain('1', url);
    store.owner.value = '2';
    gate.complete();
    await expectLater(pending, throwsA(isA<MediaCacheCancelled>()));
    store.owner.value = '1';
    expect(await cache.cached('1', url), isNull);
    final okay = MediaCache(store,
        fetch: (_) async =>
            MediaResponse(bytes: Stream.value([2]), contentType: 'image/jpeg'));
    await okay.obtain('1', url);
    expect(await okay.cached('1', url.replaceFirst('one', 'two')), isNull);
  });
  test('a cancelled sole consumer never commits a completed download',
      () async {
    final started = Completer<void>(), gate = Completer<void>();
    var active = true;
    final cache = MediaCache(store, fetch: (_) async {
      started.complete();
      await gate.future;
      return MediaResponse(
          bytes: Stream.value([1, 2, 3]), contentType: 'video/mp4');
    });
    const movie = 'https://f.video.weibocdn.com/cancel.mp4';
    final pending =
        cache.obtain('1', movie, video: true, isActive: () => active);
    await started.future;
    active = false;
    gate.complete();
    await expectLater(pending, throwsA(isA<MediaCacheCancelled>()));
    expect(await cache.cached('1', movie), isNull);
  });

  test('stream videos publish one complete MP4 mapped to their original URL',
      () async {
    var reads = 0, muxes = 0;
    final transfer = StreamTransfer(fetch: (uri, _) async {
      reads++;
      return StreamTransferResponse(
          bytes: Stream.value([1, 2, 3]), contentType: 'video/mp2t');
    }, mux: (inputs, output, duration,
        {isActive,
        onProgress,
        required expectAudio,
        required expectVideo,
        maxOutputBytes}) async {
      muxes++;
      await output.writeAsBytes([0, 0, 0, 24, 102, 116, 121, 112]);
    });
    final cache = MediaCache(store,
        streamTransfer: transfer,
        fetch: (_) async => MediaResponse(
            bytes: Stream.value(
                utf8.encode('#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST\n')),
            contentType: 'application/vnd.apple.mpegurl'));
    const movie = 'https://f.video.weibocdn.com/movie.m3u8?token=one';
    final first = await cache.obtain('1', movie, video: true);
    final second = await cache.obtain('1', movie, video: true);
    expect(first!.path, endsWith('.mp4'));
    expect(second!.path, first.path);
    expect(await cache.cached('1', movie), isNotNull);
    expect(await cache.cached('1', movie.replaceFirst('one', 'two')), isNull);
    expect(reads, 1);
    expect(muxes, 1);
    expect(store.usage.value.usedBytes, lessThan(1024 * 1024));
  });
  test('one cancelled stream consumer cannot cancel another active consumer',
      () async {
    var active = true;
    final gate = Completer<void>(), started = Completer<void>();
    final transfer = StreamTransfer(fetch: (uri, _) async {
      started.complete();
      await gate.future;
      return StreamTransferResponse(
          bytes: Stream.value([1]), contentType: 'video/mp2t');
    }, mux: (inputs, output, duration,
        {isActive,
        onProgress,
        required expectAudio,
        required expectVideo,
        maxOutputBytes}) async {
      expect(isActive!(), true);
      await output.writeAsBytes([1, 2, 3]);
    });
    final cache = MediaCache(store,
        streamTransfer: transfer,
        fetch: (_) async => MediaResponse(
            bytes: Stream.value(
                utf8.encode('#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST\n')),
            contentType: 'application/vnd.apple.mpegurl'));
    const movie = 'https://f.video.weibocdn.com/shared.m3u8';
    final cancelled =
        cache.obtain('1', movie, video: true, isActive: () => active);
    final remaining = cache.obtain('1', movie, video: true);
    await started.future;
    active = false;
    gate.complete();
    await expectLater(cancelled, throwsA(isA<MediaCacheCancelled>()));
    expect(await (await remaining)!.readAsBytes(), [1, 2, 3]);
  });
  test('segment and output overlap is reserved before stream mux begins',
      () async {
    await store.setStorageLimit(32);
    var muxed = false;
    final transfer = StreamTransfer(
        fetch: (_, __) async => StreamTransferResponse(
            bytes: Stream.value(List.filled(16 * 1024 * 1024, 1)),
            contentType: 'video/mp2t'),
        mux: (inputs, output, duration,
            {isActive,
            onProgress,
            required expectAudio,
            required expectVideo,
            maxOutputBytes}) async {
          muxed = true;
        });
    final cache = MediaCache(store,
        streamTransfer: transfer,
        fetch: (_) async => MediaResponse(
            bytes: Stream.value(
                utf8.encode('#EXTM3U\n#EXTINF:2,\na.ts\n#EXT-X-ENDLIST\n')),
            contentType: 'application/vnd.apple.mpegurl'));
    const movie = 'https://f.video.weibocdn.com/large.m3u8';
    await expectLater(cache.obtain('1', movie, video: true),
        throwsA(isA<OfflineStorageFull>()));
    expect(muxed, false);
    expect(await cache.cached('1', movie), isNull);
    expect(store.usage.value.usedBytes, lessThan(1024 * 1024));
  });

  test('unknown-length streams stop at quota without publishing partial files',
      () async {
    await store.setStorageLimit(32);
    final cache = MediaCache(store,
        fetch: (_) async => MediaResponse(
            bytes: Stream.fromIterable(
                List.generate(33, (_) => List.filled(1024 * 1024, 1))),
            contentType: 'video/mp4'));
    await expectLater(
        cache.obtain('1', 'https://f.video.weibocdn.com/test.mp4',
            video: true, protect: true),
        throwsA(isA<OfflineStorageFull>()));
    expect(await cache.cached('1', 'https://f.video.weibocdn.com/test.mp4'),
        isNull);
    expect(store.usage.value.usedBytes, lessThan(32 * ReadingStore.bytesPerMb));
  });
}

class _MissingMediaClient extends Fake implements HttpClient {
  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri uri) async => _MissingMediaRequest();

  @override
  void close({bool force = false}) {}
}

class _MissingMediaRequest extends Fake implements HttpClientRequest {
  @override
  bool followRedirects = true;

  @override
  final HttpHeaders headers = _MediaRequestHeaders();

  @override
  Future<HttpClientResponse> close() async => _MissingMediaResponse();
}

class _MediaRequestHeaders extends Fake implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _MissingMediaResponse extends Stream<List<int>>
    implements HttpClientResponse {
  @override
  int get statusCode => 404;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      const Stream<List<int>>.empty().listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
