import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/reading/media_cache.dart';
import 'package:flutterweibo/reading/offline_database.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:sqflite/sqflite.dart';

const _mb = ReadingStore.bytesPerMb;
const _post = WeiboPost(id: '7', author: 'A', text: 'previous visit');
const _ownPost =
    WeiboPost(id: '7', author: 'A', authorUid: '1', text: 'resolved author');

Future<File> _sizedFile(String path, int size) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  final handle = await file.open(mode: FileMode.write);
  try {
    await handle.truncate(size);
  } finally {
    await handle.close();
  }
  return file;
}

class _PendingImageStore extends ReadingStore {
  final lookup = Completer<File?>();

  @override
  Future<File?> cachedMedia(String uid, String url,
          {void Function(File)? onFound}) =>
      lookup.future;
}

void main() {
  group('storage', () {
    late Directory dir;
    late ReadingStore store;
    late OfflineDatabase db;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('v123-storage-');
      await Directory('${dir.path}/offline-v2').create();
      store = ReadingStore(directory: () async => dir)..owner.value = '1';
      db = OfflineDatabase('${dir.path}/offline-v2/content.db');
    });
    tearDown(() async {
      await store.close();
      await db.close();
      await dir.delete(recursive: true);
    });

  test('the active account persists independent latest and group anchors',
      () async {
    await store.saveLatest('1', {'page': 1});
    await store.saveAnchor('1', '7');
    await store.saveTimeline('1', 'group', {'page': 2});
    await store.saveTimelineAnchor('1', 'group', '8');
    expect(await store.loadLatest('1'), {'page': 1, 'anchor': '7'});
    expect(await store.loadTimeline('1', 'group'), {'page': 2, 'anchor': '8'});
  });

  for (final switchBack in [false, true]) {
    test(
        'obsolete reading writes are ignored '
        '${switchBack ? 'after returning to the same account' : 'after logout'}',
        () async {
      await store.record('1', _post);
      final revision = store.historyRevision.value;
      if (!switchBack) store.owner.value = null;
      final writes = [
        store.saveLatest('1', {'saved': true}),
        store.saveAnchor('1', '7'),
        store.saveTimeline('1', 'group', {'saved': true}),
        store.saveTimelineAnchor('1', 'group', '7'),
        store.record('1', const WeiboPost(id: '8', author: 'B', text: 'late')),
        store.clearHistory('1'),
        store.updatePost('1', _ownPost),
      ];
      if (switchBack) {
        // All calls above are queued in this same synchronous turn.
        store.owner.value = '2';
        store.owner.value = '1';
      }
      await Future.wait(writes);
      expect(store.historyRevision.value, revision);
      expect((await store.history('1')).single.text, _post.text);
      expect(await db.documentKeys('1', ''), {'history'});
    });
  }

  test('late own-post resolution alone preserves history after logout',
      () async {
    await store.record('1', _post);
    store.owner.value = null;
    await store.updatePost('1', _ownPost);
    expect((await store.history('1')).single.id, _post.id);
  });

  test('clearing one owner removes only its media access timestamps', () async {
    final prefix = '${dir.path}/reading-v1/1/';
    final neighbor = '${dir.path}/reading-v1/10/media/a.img';
    await db.writeMediaAccess({
      '${prefix}media/a.img': 1,
      '${prefix}thumbnails/b.img': 2,
      neighbor: 3,
    });
    await db.clearOwner('1', mediaPrefix: prefix);
    expect(await db.mediaAccessTimes(), {neighbor: 3});
  });

  test('a pending access timestamp for a missing file stays cleared on close',
      () async {
    final file = await _sizedFile('${dir.path}/reading-v1/1/media/a.img', 4);
    store.rememberImageFile('1', 'image', store.generation, file);
    await file.delete();
    store.owner.value = null;
    await store.clearAccount('1');
    await store.close();
    expect(await db.mediaAccessTimes(), isEmpty);
  });

  test('first reservation after restart honors the saved larger limit',
      () async {
    await store.setStorageLimit(128);
    await store.close();
    store = ReadingStore(directory: () async => dir)..owner.value = '1';
    await store.reserveMedia('1', 'video', 80 * _mb, store.generation);
    expect(store.usage.value.limitMb, 128);
    expect(store.categories.value['pending'], 80 * _mb);
  });

  test('impossible reservation growth preserves cache and both reservations',
      () async {
    final root = '${dir.path}/reading-v1';
    final pinned = await _sizedFile('$root/2/media/pinned.bin', 8 * _mb);
    final reading = await _sizedFile('$root/1/media/active.img', 4 * _mb);
    await _sizedFile('$root/1/anchor.json', 2 * _mb);
    final disposable =
        await _sizedFile('$root/1/thumbnails/disposable.img', 3 * _mb);
    await store.setStorageLimit(32);
    store.owner.value = '2';
    await store.protectMedia(
        '2', pinned, 'download:2:pinned', store.generation);
    await store.close();
    store = ReadingStore(directory: () async => dir)..owner.value = '1';
    final lease = store.retainMedia(reading);
    try {
      final generation = store.generation;
      await store.reserveMedia('1', 'other', 2 * _mb, generation);
      await store.reserveMedia('1', 'growing', _mb, generation);
      await expectLater(
          store.reserveMedia('1', 'growing', 17 * _mb, generation),
          throwsA(isA<OfflineStorageFull>()));
      expect(await disposable.exists(), isTrue);
      expect(store.categories.value['pending'], 3 * _mb);
      expect(await pinned.exists(), isTrue);
      expect(await reading.exists(), isTrue);
    } finally {
      lease.release();
    }
  });

  test('protected shared posts block a reservation without losing other data',
      () async {
    await store.setStorageLimit(32);
    final text = 'x' * (2 * _mb);
    final post = {
      'id': '7',
      'author': 'A',
      'text': text,
      'images': [],
      'videos': []
    };
    await store.saveSharedSnapshot(
        '1',
        'saved',
        {
          'posts': [post]
        },
        protect: true);
    await store.saveSharedSnapshot('1', 'disposable', {
      'posts': [post]
    });
    final thumb = await _sizedFile('${dir.path}/reading-v1/1/media/a.img', _mb);
    await store.refreshStorage();
    await expectLater(
        store.reserveMedia('1', 'video', 31 * _mb, store.generation),
        throwsA(isA<OfflineStorageFull>()));
    expect(await thumb.exists(), isTrue);
    expect(await db.documentKeys('1', ''), {'saved', 'disposable'});
    expect(store.categories.value.containsKey('pending'), isFalse);
  });

  test('cold alias eviction removes the row and respects pins and owner paths',
      () async {
    final root = '${dir.path}/reading-v1';
    final target = await _sizedFile('$root/1/media/target.img', 4);
    final pinned = await _sizedFile('$root/1/media/pinned.img', 4);
    final neighbor = await _sizedFile('$root/10/media/target.img', 4);
    await db.pin(pinned.path, 'download:1:pinned');
    final variants = <String, String>{
      'cold': target.path,
      'pinned': pinned.path,
      'other': neighbor.path,
      'traversal': '$root/1/../10/media/target.img',
    };
    for (final entry in variants.entries) {
      final url = 'https://wx1.sinaimg.cn/${entry.key}.jpg';
      final key = sha256.convert(utf8.encode(url)).toString();
      await db.alias('1', key, entry.value);
      await db.alias('10', key, neighbor.path);
      await store.evictCachedMedia('1', url);
      expect(await db.aliasPath('1', key), isNull);
      expect(await db.aliasPath('10', key), neighbor.path);
      expect(await store.cachedMedia('1', url), isNull);
    }
    expect(await target.exists(), isFalse);
    expect(await pinned.exists(), isTrue);
    expect(await neighbor.exists(), isTrue);
  });

  test('clearAll removes the database and journals and allows fresh writes',
      () async {
    await store.saveLatest('1', {'old': true});
    // WAL and SHM are managed by the live connection. A leftover rollback
    // journal also has to disappear when the empty database is removed.
    await File('${db.path}-journal').writeAsBytes([0]);
    await store.clearAll(includeSaved: true);
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      expect(await File('${db.path}$suffix').exists(), isFalse, reason: suffix);
    }
    await store.saveLatest('1', {'fresh': true});
    expect(await store.loadLatest('1'), {'fresh': true});
  });

  test('quota trim removes two oldest documents with a single VACUUM',
      () async {
    await _sizedFile('${dir.path}/reading-v1/1/anchor.json', 29 * _mb);
    final payload = {'text': 'x' * (2 * _mb)};
    for (final key in ['old', 'middle', 'new']) {
      await store.saveSharedSnapshot('1', key, payload);
    }
    final raw = await db.database;
    var order = 0;
    for (final key in ['old', 'middle', 'new']) {
      await raw.update('documents', {'accessed': ++order},
          where: 'owner=? AND key=?', whereArgs: ['1', key]);
    }
    // VACUUM increments SQLite's schema cookie; deleting rows does not.
    Future<int> schemaVersion() async =>
        Sqflite.firstIntValue(await raw.rawQuery('PRAGMA schema_version'))!;
    final before = await schemaVersion();
    await store.setStorageLimit(32);
    expect(await db.documentKeys('1', ''), {'new'});
    expect(await schemaVersion(), before + 1);
    expect(store.usage.value.usedBytes, lessThanOrEqualTo(32 * _mb));
    await store.refreshStorage();
    expect(await schemaVersion(), before + 1);
  });
  });

  testWidgets('a recycled CachedImage drops the previous URL while loading',
      (tester) async {
    final tempDir = Directory.systemTemp.createTempSync('weibo-cached-image-');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final images = _PendingImageStore()..owner.value = '1';
    addTearDown(images.dispose);
    const oldUrl = 'https://wx1.sinaimg.cn/old.png';
    const nextUrl = 'https://wx1.sinaimg.cn/next.png';
    final file = File('${tempDir.path}/old.png')
      ..writeAsBytesSync(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNo+K8AAAOiAaD8dfZoAAAAAElFTkSuQmCC'));
    images.rememberImageFile('1', oldUrl, images.generation, file);
    Widget view(String url) => Directionality(
        textDirection: TextDirection.ltr,
        child: CachedImage(url,
            cacheStore: images,
            placeholder: const SizedBox(key: ValueKey('waiting'))));
    await tester.pumpWidget(view(oldUrl));
    expect(tester.widget<Image>(find.byType(Image)).image,
        isA<ReadingFileImage>());
    await tester.pumpWidget(view(nextUrl));
    expect(find.byKey(const ValueKey('waiting')), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    images.lookup.complete(file);
    await tester.pump();
  });
}
