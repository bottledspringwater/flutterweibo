import 'dart:io';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/offline_library.dart';

void main() {
  late Directory dir;
  late ReadingStore store;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('offline-library-');
    store = ReadingStore(directory: () async => dir)..owner.value = '1';
    await store.initializeStorage();
  });
  tearDown(() async {
    store.dispose();
    await dir.delete(recursive: true);
  });
  const url = 'https://wx1.sinaimg.cn/large/one.jpg';
  const live = 'https://f.video.weibocdn.com/live.mp4';
  test('removing a pending download prevents its late result from returning',
      () async {
    final started = Completer<void>(), release = Completer<void>();
    final media = MediaCache(store, fetch: (_) async {
      started.complete();
      await release.future;
      return MediaResponse(bytes: Stream.value([1]), contentType: 'image/jpeg');
    });
    final library = OfflineLibrary(store, media: media);
    addTearDown(library.dispose);
    const pendingPost = WeiboPost(
        id: '9',
        author: 'A',
        text: 'pending',
        images: [PostImage(thumbnailUrl: url, fullUrl: url)]);
    final pending = library.download('1', pendingPost);
    await started.future;
    await library.removeDownload('1', '9');
    release.complete();
    await pending;
    expect(await library.entries('1'), isEmpty);
    await store.clearAll();
    expect(await media.cached('1', url), isNull);
  });
  const post = WeiboPost(id: '7', author: 'A', text: 'Saved post', images: [
    PostImage(
        thumbnailUrl: url,
        fullUrl: url,
        liveVideoUrl: live,
        mediaType: 'livephoto')
  ]);
  test('explicit downloads keep network fanout bounded while jobs wait',
      () async {
    final gate = Completer<void>();
    var active = 0, maximum = 0;
    final media = MediaCache(store, fetch: (_) async {
      active++;
      if (active > maximum) maximum = active;
      await gate.future;
      return MediaResponse(
          bytes: Stream.value([1]),
          contentType: 'image/jpeg',
          close: () => active--);
    });
    final library = OfflineLibrary(store, media: media);
    addTearDown(library.dispose);
    final jobs = [
      for (var i = 0; i < 4; i++)
        library.download(
            '1',
            WeiboPost(id: '$i', author: 'A', text: 'post', images: [
              PostImage(
                  thumbnailUrl: 'https://wx1.sinaimg.cn/$i.jpg',
                  fullUrl: 'https://wx1.sinaimg.cn/$i.jpg')
            ]))
    ];
    for (var i = 0; i < 100 && active < 4; i++)
      await Future<void>.delayed(const Duration(milliseconds: 10));
    gate.complete();
    await Future.wait(jobs);
    expect(maximum, lessThanOrEqualTo(2));
    expect(await library.count('1', downloads: true), 4);
  });

  test('saved bodies are read in requested pages without mixing owners',
      () async {
    for (var i = 1; i <= 5; i++) {
      await store.library.setReadLater(
          '1', WeiboPost(id: '$i', author: 'A', text: 'post $i'), true);
    }
    expect(
        (await store.library.entries('1', offset: 2, limit: 2))
            .map((e) => e.post.id),
        ['3', '2']);
    expect(await store.library.count('1', downloads: false), 5);
    store.owner.value = '2';
    expect(await store.library.entries('1'), isEmpty);
  });
  test(
      'read later and complete downloads persist through cache clearing and reopen',
      () async {
    final media = MediaCache(store,
        fetch: (uri) async => MediaResponse(
            bytes: Stream.value([1, 2, 3]),
            contentType:
                uri.path.endsWith('.mp4') ? 'video/mp4' : 'image/jpeg'));
    final library = OfflineLibrary(store, media: media);
    addTearDown(library.dispose);
    await library.setReadLater('1', post, true);
    await library.download('1', post);
    expect((await library.entries('1')).single.state,
        OfflineDownloadState.complete);
    await store.clearAll();
    expect((await library.entries('1')).single.readLater, true);
    expect(await store.media.cached('1', live), isNotNull);
    final reopened = OfflineLibrary(store);
    addTearDown(reopened.dispose);
    expect((await reopened.entries('1')).single.state,
        OfflineDownloadState.complete);
    await library.removeDownload('1', '7');
    expect((await library.entries('1')).single.readLater, true);
    expect(await store.media.cached('1', live), isNull);
  });
  test(
      'failed motion resource never marks a Live Photo complete and retry recovers',
      () async {
    var failMotion = true;
    final media = MediaCache(store, fetch: (uri) async {
      if (uri.path.endsWith('.mp4') && failMotion)
        throw const SocketException('offline');
      return MediaResponse(
          bytes: Stream.value([1, 2]),
          contentType: uri.path.endsWith('.mp4') ? 'video/mp4' : 'image/jpeg');
    });
    final library = OfflineLibrary(store, media: media);
    addTearDown(library.dispose);
    await library.download('1', post);
    expect(
        (await library.entries('1')).single.state, OfflineDownloadState.failed);
    expect(await store.media.cached('1', url), isNull);
    failMotion = false;
    await library.download('1', post);
    expect((await library.entries('1')).single.state,
        OfflineDownloadState.complete);
  });
  test('removing one download retains a resource used by another saved post',
      () async {
    final media = MediaCache(store,
        fetch: (_) async =>
            MediaResponse(bytes: Stream.value([1]), contentType: 'image/jpeg'));
    final library = OfflineLibrary(store, media: media);
    addTearDown(library.dispose);
    const a = WeiboPost(
        id: '1',
        author: 'A',
        text: 'one',
        images: [PostImage(thumbnailUrl: url, fullUrl: url)]);
    const b = WeiboPost(
        id: '2',
        author: 'B',
        text: 'two',
        images: [PostImage(thumbnailUrl: url, fullUrl: url)]);
    await library.download('1', a);
    await library.download('1', b);
    await library.removeDownload('1', '1');
    expect(await store.media.cached('1', url), isNotNull);
    await library.removeDownload('1', '2');
    expect(await store.media.cached('1', url), isNull);
  });

  test(
      'downloaded originals satisfy preview variants after ordinary cache clearing',
      () async {
    const thumbnail = 'https://wx1.sinaimg.cn/thumb180/one.jpg';
    const viewer = 'https://wx1.sinaimg.cn/mw690/one.jpg';
    final media = MediaCache(store,
        fetch: (_) async =>
            MediaResponse(bytes: Stream.value([1]), contentType: 'image/jpeg'));
    final library = OfflineLibrary(store, media: media);
    addTearDown(library.dispose);
    await library.download(
        '1',
        const WeiboPost(id: '1', author: 'A', text: 'one', images: [
          PostImage(thumbnailUrl: thumbnail, viewerUrl: viewer, fullUrl: url)
        ]));
    await store.clearAll();
    expect(await media.cached('1', thumbnail), isNotNull);
    expect((await media.cached('1', viewer))!.path,
        (await media.cached('1', url))!.path);
  });

  test('explicit live photo without a motion URL is not a complete download',
      () async {
    final media = MediaCache(store,
        fetch: (_) async =>
            MediaResponse(bytes: Stream.value([1]), contentType: 'image/jpeg'));
    final library = OfflineLibrary(store, media: media);
    addTearDown(library.dispose);
    await library.download(
        '1',
        const WeiboPost(id: '1', author: 'A', text: 'one', images: [
          PostImage(thumbnailUrl: url, fullUrl: url, mediaType: 'livephoto')
        ]));
    expect(
        (await library.entries('1')).single.state, OfflineDownloadState.failed);
  });

  test(
      'edited media invalidates completion and a failed update keeps the old download',
      () async {
    var fail = false;
    final media = MediaCache(store, fetch: (_) async {
      if (fail) throw const SocketException('offline');
      return MediaResponse(bytes: Stream.value([1]), contentType: 'image/jpeg');
    });
    final library = OfflineLibrary(store, media: media);
    addTearDown(library.dispose);
    const old = WeiboPost(
        id: '1',
        author: 'A',
        text: 'one',
        images: [PostImage(thumbnailUrl: url, fullUrl: url)]);
    const updated = WeiboPost(id: '1', author: 'A', text: 'edited', images: [
      PostImage(
          thumbnailUrl: 'https://wx1.sinaimg.cn/new.jpg',
          fullUrl: 'https://wx1.sinaimg.cn/new.jpg')
    ]);
    await library.download('1', old);
    await store.updatePost('1', updated);
    expect(
        (await library.entries('1')).single.state, OfflineDownloadState.paused);
    fail = true;
    await library.download('1', updated);
    expect(
        (await library.entries('1')).single.state, OfflineDownloadState.failed);
    expect(await media.cached('1', url), isNotNull);
    await store.clearAll();
    expect(await media.cached('1', url), isNotNull);
  });

  test(
      'removing downloads or read-later entries succeeds even when protected storage exceeds limit',
      () async {
    const mb = ReadingStore.bytesPerMb;
    await store.setStorageLimit(32);
    const firstUrl = 'https://wx1.sinaimg.cn/large/first-over-quota.jpg';
    const secondUrl = 'https://wx1.sinaimg.cn/large/second-over-quota.jpg';
    const firstPost = WeiboPost(
        id: '101',
        author: 'A',
        text: 'first',
        images: [PostImage(thumbnailUrl: firstUrl, fullUrl: firstUrl)]);
    const secondPost = WeiboPost(
        id: '102',
        author: 'B',
        text: 'second',
        images: [PostImage(thumbnailUrl: secondUrl, fullUrl: secondUrl)]);

    final media = MediaCache(store, fetch: (uri) async {
      final size = uri.path.contains('first') ? 16 * mb : 2 * mb;
      return MediaResponse(
          bytes: Stream.value(List<int>.filled(size, 7)),
          contentType: 'image/jpeg');
    });
    final library = OfflineLibrary(store, media: media);
    addTearDown(library.dispose);

    await library.setReadLater('1', firstPost, true);
    await library.download('1', firstPost);
    await library.setReadLater('1', secondPost, true);
    await library.download('1', secondPost);

    // Push total protected usage above the 32 MB limit with a protected anchor.
    final anchor = File('${dir.path}/reading-v1/1/anchor.json');
    await anchor.parent.create(recursive: true);
    final handle = await anchor.open(mode: FileMode.write);
    try {
      await handle.truncate(31 * mb);
    } finally {
      await handle.close();
    }
    await store.refreshStorage();
    expect(store.usage.value.usedBytes, greaterThan(32 * mb));

    // Removing read-later while over quota (grows 'true' -> 'false') succeeds.
    await library.removeSelected('1', {'101'},
        downloads: false, generation: store.generation);
    expect(await library.isReadLater('1', '101'), isFalse);

    // Removing a download while over quota succeeds even though remaining protected
    // usage (anchor + secondPost = 33 MB) is still over 32 MB.
    await library.removeDownload('1', '101');
    expect(await store.media.cached('1', firstUrl), isNull);
    expect(await library.downloadState('1', '101'), OfflineDownloadState.none);

    // removeSelected(downloads: true) also succeeds over quota and releases media.
    await library.removeSelected('1', {'102'},
        downloads: true, generation: store.generation);
    expect(await store.media.cached('1', secondUrl), isNull);
    expect(await library.downloadState('1', '102'), OfflineDownloadState.none);
  });

  test(
      'mixed downloads upgrade motion URLs and select the first allowed stream',
      () async {
    const second = 'https://wx1.sinaimg.cn/large/two.jpg';
    const stream = 'https://f.video.weibocdn.com/clip.mp4';
    final fetched = <String>[];
    final library = OfflineLibrary(store,
        media: MediaCache(store, fetch: (uri) async {
          fetched.add(uri.toString());
          return MediaResponse(
              bytes: Stream.value([1, 2, 3]),
              contentType:
                  uri.path.endsWith('.mp4') ? 'video/mp4' : 'image/jpeg');
        }));
    addTearDown(library.dispose);
    await library.download(
        '1',
        const WeiboPost(id: '77', author: 'A', text: '', mediaItems: [
          PostMediaImage(PostImage(thumbnailUrl: url, fullUrl: url)),
          PostMediaVideo(PostVideo(
              title: 'Clip',
              streamUrl: 'https://example.org/no.mp4',
              streamCandidates: [
                stream,
                'https://f.video.weibocdn.com/other.mp4'
              ])),
          PostMediaImage(PostImage(
              thumbnailUrl: second,
              fullUrl: second,
              mediaType: 'livephoto',
              liveVideoUrl: 'http://f.video.weibocdn.com/live.mp4')),
        ]));
    expect(fetched, [url, stream, second, live]);
    expect((await library.entries('1')).single.state,
        OfflineDownloadState.complete);
  });
}
