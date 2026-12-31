import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/feed/stream_downloader.dart';
import 'package:flutterweibo/feed/stream_manifest.dart';
import 'package:flutterweibo/feed/stream_transfer.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/offline_database.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:flutterweibo/reading/reading_query.dart';

void main() {
  late Directory directory;
  late OfflineDatabase database;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('reading-media-audit-');
    database = OfflineDatabase('${directory.path}/content.db');
  });
  tearDown(() async {
    await database.close();
    await directory.delete(recursive: true);
  });

  Map<String, dynamic> gallery(bool mobile, {int count = 2}) =>
      postToSnapshot(WeiboPost(id: '77', author: 'A', text: 'post', images: [
        for (var i = 1; i <= count; i++)
          PostImage(
            thumbnailUrl: mobile
                ? 'https://wx3.sinaimg.cn/orj360/p$i.jpg'
                : 'https://wx1.sinaimg.cn/bmiddle/p$i.jpg',
            fullUrl: mobile
                ? 'https://wx3.sinaimg.cn/large/p$i.jpg'
                : 'https://wx1.sinaimg.cn/mw2000/p$i.jpg',
            picId: mobile ? null : 'p$i',
            width: mobile ? null : 2000,
            height: mobile ? 1600 : null,
          ),
      ]));

  for (final history in [true, false]) {
    test('CDN gallery merge retains trailing photos (history=$history)',
        () async {
      await database.write(
          '1',
          'history',
          {
            'posts': [gallery(false)]
          },
          protect: true);
      for (final count in [2, 1]) {
        final update = gallery(true, count: count);
        if (history) {
          expect(await database.recordHistoryPost('1', update), isTrue);
        } else {
          await database.write('1', 'feed', {
            'posts': [update]
          });
        }
        final row = (await database.read('1', 'history'))!['posts'][0];
        expect(row['images'], hasLength(2));
        final images = postFromSnapshot(asMap(row)).images;
        expect(images.map((v) => v.picId), ['p1', 'p2']);
        expect(images.last.width, 2000);
        expect(images.last.height, 1600);
      }
    });
  }

  test('cached duplicated CDN gallery heals with and without mediaOrder', () {
    final desktop = gallery(false);
    final images = [
      ...desktop['images'] as List,
      ...gallery(true)['images'] as List
    ];
    for (final ordered in [false, true]) {
      final post = postFromSnapshot({
        ...desktop,
        'images': images,
        if (ordered) ...{
          'mediaOrder': 'iviii',
          'structuredMedia': true,
          'videos': [
            {'title': 'clip', 'pid': 'p1'}
          ]
        },
      });
      expect(post.images.map((image) => image.picId), ['p1', 'p2']);
      expect(post.images.last.height, 1600);
      if (ordered) expect(post.mediaItems[1], isA<PostMediaVideo>());
    }
  });

  test('partial write repairs duplicate rows and matches a pid to a viewer URL',
      () async {
    final saved = gallery(false);
    // Only the stored pid links the new viewer to the original photo.
    saved['images'][0] = {
      'pid': 'p1',
      'thumbnail': 'https://example.com/a',
      'full': 'https://example.com/b',
    };
    saved['images'].add(gallery(true)['images'][1]);
    await database.write('1', 'saved', {
      'posts': [saved]
    });
    final update = gallery(true, count: 1);
    update['images'][0] = {
      'thumbnail': 'https://example.com/preview',
      'full': 'https://example.com/full',
      'viewer': 'https://wx4.sinaimg.cn/large/p1.jpg',
      'liveVideo': 'https://example.com/motion.mp4',
      'mediaType': 'livephoto',
    };
    await database.write('1', 'feed', {
      'posts': [update]
    });
    final row = (await database.read('1', 'saved'))!['posts'][0];
    expect(row['images'], hasLength(2));
    expect(postFromSnapshot(asMap(row)).images.first.isLivePhoto, isTrue);
  });

  test('video merge keeps distinct object IDs and enriches matching covers',
      () async {
    Map<String, dynamic> clip(PostVideo video) => postToSnapshot(
        WeiboPost(id: '78', author: 'A', text: 'video', videos: [video]));
    await database.write('1', 'saved', {
      'posts': [
        clip(const PostVideo(
            title: 'old',
            coverUrl: 'https://wx1.sinaimg.cn/bmiddle/cover.jpg',
            duration: Duration(seconds: 7))),
      ]
    });
    await database.write('1', 'feed', {
      'posts': [
        clip(const PostVideo(
            title: 'new',
            coverUrl: 'https://wx3.sinaimg.cn/large/cover.jpg',
            objectId: '1034:1')),
      ]
    });
    await database.write('1', 'feed', {
      'posts': [
        clip(const PostVideo(title: 'new', objectId: '1034:2')),
      ]
    });
    final row = (await database.read('1', 'saved'))!['posts'][0];
    final videos = postFromSnapshot(asMap(row)).videos;
    expect(videos.map((v) => v.objectId), ['1034:1', '1034:2']);
    expect(videos.first.duration, const Duration(seconds: 7));
  });

  test('local search treats percent, underscore and backslash literally', () {
    for (final token in ['%', '_', r'\']) {
      final query = ReadingQuery('pre${token}post');
      expect(
          query.matches(
              WeiboPost(id: '1', author: 'A', text: 'pre${token}post')),
          isTrue);
      expect(
          query
              .matches(const WeiboPost(id: '2', author: 'A', text: 'preXpost')),
          isFalse);
    }
  });

  test('deleting over 999 documents leaves other accounts intact', () async {
    final keys = List.generate(1005, (i) => 'offline-entry:$i');
    await database.writeBatch('1', {
      for (final key in keys) key: {'ok': true}
    });
    await database.write('2', keys.first, {'ok': true});
    await database.writeBatch('1', {for (final key in keys) key: null});
    expect(await database.documentKeys('1', 'offline-entry:'), isEmpty);
    expect(await database.documentKeys('2', 'offline-entry:'), {keys.first});
  });

  test(
      'offline multi-selection commits once even if account changes on notification',
      () async {
    final store = ReadingStore(directory: () async => directory)
      ..owner.value = '1';
    addTearDown(store.dispose);
    final ids = List.generate(1005, (i) => 'post-$i').toSet();
    await store.saveSharedBatch(
        '1',
        {
          'offline-library-index': {
            'items': [
              for (final id in ids)
                {'id': id, 'readLater': true, 'state': 'none', 'bytes': 0},
              {
                'id': 'also-downloaded',
                'readLater': true,
                'state': 'complete',
                'bytes': 32
              }
            ]
          },
          for (final id in ids)
            'offline-entry:$id': {
              'post': postToSnapshot(
                  WeiboPost(id: id, author: 'A', text: 'Local post'))
            },
        },
        protect: true,
        category: 'saved');
    final generation = store.generation;
    final library = store.library;
    void switchOwner() => store.owner.value = '2';
    library.addListener(switchOwner);
    await library.removeSelected('1', {...ids, 'also-downloaded'},
        downloads: false, generation: generation);
    library.removeListener(switchOwner);
    expect(store.owner.value, '2');
    store.owner.value = '1';
    expect(await store.sharedDocumentKeys('1', 'offline-entry:'), isEmpty);
    expect(await library.count('1', downloads: false), 0);
    expect(await library.count('1', downloads: true), 1);
  });

  test(
      'a corrupt shared post does not poison healthy siblings or a fresh write',
      () async {
    final posts = [
      for (final id in ['bad', 'good'])
        postToSnapshot(WeiboPost(id: id, author: 'A', text: id))
    ];
    await database.write('1', 'history', {'posts': posts});
    final raw = await database.database;
    await raw.update('posts', {'body': '{'}, where: 'id=?', whereArgs: ['bad']);
    final saved = (await database.read('1', 'history'))!['posts'] as List;
    expect(saved.whereType<Map>().map((post) => post['id']), ['good']);
    await database.write('1', 'latest', {
      'posts': [posts.first]
    });
    expect((await database.read('1', 'history'))!['posts'][0]['id'], 'bad');
    await raw.update('documents', {'body': '[]'},
        where: 'key=?', whereArgs: ['latest']);
    expect(await database.read('1', 'latest'), isNull);
  });

  test('quota eviction skips a leased cache entry until its reader releases it',
      () async {
    const mb = ReadingStore.bytesPerMb;
    const url = 'https://wx1.sinaimg.cn/active-reader.jpg';
    final store = ReadingStore(
        directory: () async => directory,
        mediaFetch: (_) async => MediaResponse(
            bytes: Stream.value([1, 2, 3]), contentType: 'image/jpeg'))
      ..owner.value = '1';
    addTearDown(store.dispose);
    final active = (await store.media.obtainLease('1', url))!;
    final unleased = File('${active.file.parent.path}/newer.img');
    Future<void> size(File file, int bytes) async {
      final handle = await file.open(mode: FileMode.write);
      try {
        await handle.truncate(bytes);
      } finally {
        await handle.close();
      }
    }

    await size(active.file, 20 * mb);
    await active.file.setLastModified(DateTime(2001));
    await size(unleased, 25 * mb);
    await store.refreshStorage();
    await store.setStorageLimit(32);
    expect(await active.file.exists(), isTrue);
    expect(await unleased.exists(), isFalse);

    active.release();
    await size(unleased, 25 * mb);
    await store.refreshStorage();
    expect(await active.file.exists(), isFalse);
    expect(await unleased.exists(), isTrue);
  });

  test('closing SQLite while opening serializes the next connection', () async {
    final opening = database.database;
    final closing = database.close();
    final reopening = database.database;
    expect(await reopening, isNot(same(await opening)));
    await closing;
    await database.write('1', 'after-close', {'ok': true});
    expect(await database.read('1', 'after-close'), {'ok': true});
  });

  test('unknown and understated stream sizes clean up staging', () async {
    final uri = Uri.parse('https://video.weibocdn.com/test.ts');
    final duration = const Duration(seconds: 1);
    final plan = StreamDownloadPlan(tracks: [
      StreamTrackPlan(
          kind: StreamTrackKind.muxed,
          segments: [StreamSegment(uri, duration: duration)])
    ], duration: duration, expectsAudio: false, expectsVideo: true);
    for (final length in [-1, 4]) {
      var closed = false;
      final downloader = StreamDownloader(
        validateUri: StreamTransfer.validate,
        maxBytes: 8,
        fetch: (_, __) async => StreamFetchResponse(
          bytes: Stream.fromIterable([List.filled(4, 0), List.filled(5, 0)]),
          length: length,
          close: () => closed = true,
        ),
      );
      await expectLater(downloader.download(plan, directory),
          throwsA(isA<FormatException>()));
      expect(closed, isTrue);
      expect(await directory.list().toList(), isEmpty);
    }
  });

  test('stream key, init and segments reject unsafe origins before fetching',
      () async {
    final uri = Uri.parse('https://video.weibocdn.com/test.m3u8');
    for (final tag in [
      '#EXT-X-KEY:METHOD=AES-128,URI="https://example.org/key"',
      '#EXT-X-MAP:URI="file:///tmp/init.mp4"',
      '',
    ]) {
      final transfer = StreamTransfer(fetch: (source, _) async {
        fail('Unexpected resource request: $source');
      });
      final segment = tag.isEmpty
          ? 'https://user:password@video.weibocdn.com/segment.ts'
          : 'segment.ts';
      await expectLater(
          transfer.run(uri, directory,
              manifest:
                  '#EXTM3U\n$tag\n#EXTINF:1,\n$segment\n#EXT-X-ENDLIST\n'),
          throwsA(isA<FormatException>()));
      expect(await directory.list().toList(), isEmpty);
    }
  });

  test(
      'recordHistoryPost incrementally updates history, preserves retweets and rich metadata, and GCs evicted posts',
      () async {
    final p1 = postToSnapshot(WeiboPost(
      id: '100',
      author: 'A',
      text: 'Long rich post https://t.cn/abc',
      shortLinks: const {'15:31': 'https://example.com/rich'},
      retweet: const WeiboPost(id: '101', author: 'R', text: 'Quoted body'),
    ));
    expect(await database.recordHistoryPost('1', p1, maxEntries: 2), isFalse);

    await database.write('1', 'history', {'posts': [p1]}, protect: true);
    final p2 = postToSnapshot(
        const WeiboPost(id: '200', author: 'B', text: 'Second post'));
    expect(await database.recordHistoryPost('1', p2, maxEntries: 2), isTrue);

    final p3 = postToSnapshot(
        const WeiboPost(id: '300', author: 'C', text: 'Third post'));
    // Re-recording p1 as a shorter version preserves its rich shortLinks & retweet,
    // then p3 evicts the oldest entry (which becomes p2 after p1 moves to front).
    final p1Short = postToSnapshot(const WeiboPost(
      id: '100',
      author: 'A',
      text: 'Long rich',
    ));
    expect(
        await database.recordHistoryPost('1', p1Short, maxEntries: 2), isTrue);
    expect(await database.recordHistoryPost('1', p3, maxEntries: 2), isTrue);

    final doc = await database.read('1', 'history');
    final posts =
        (doc!['posts'] as List).map((e) => postFromSnapshot(asMap(e))).toList();
    expect(posts.map((p) => p.id), ['300', '100']);
    expect(posts[1].shortLinks, {'15:31': 'https://example.com/rich'});
    expect(posts[1].retweet?.id, '101');

    final raw = await database.database;
    final remaining = await raw.query('posts',
        columns: ['id'], where: 'owner=?', whereArgs: ['1']);
    expect(remaining.map((r) => r['id']), unorderedEquals(['300', '100', '101']));
  });
}
