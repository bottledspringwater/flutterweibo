import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/feed/feed_controller.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/reading/db/document_codec.dart';
import 'package:flutterweibo/reading/offline_database.dart';
import 'package:flutterweibo/reading/reading_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Map<String, dynamic> _post(String id, [Map<String, dynamic>? child]) => {
      'id': id,
      'author': 'A',
      'text': '正文 $id',
      'images': [],
      'videos': [],
      if (child != null) 'retweet': child,
    };

class _TimelineStore extends ReadingStore {
  final saves = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> loadTimeline(String uid, String key) async => {
        'posts': [
          postToSnapshot(const WeiboPost(id: '1', author: 'A', text: '1'))
        ]
      };
  @override
  Future<void> saveTimeline(
      String uid, String key, Map<String, dynamic> snapshot) async {
    saves.add(snapshot);
  }

  @override
  Future<void> saveTimelineAnchor(String uid, String key, String id) async {}
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;
  late OfflineDatabase db;
  late Database raw;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('offline-perf-');
    await Directory('${dir.path}/offline-v2').create();
    db = OfflineDatabase('${dir.path}/offline-v2/content.db');
    raw = await db.database;
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<Set<String>> ids(String owner) async => {
        for (final row in await raw.query('posts',
            columns: ['id'], where: 'owner=?', whereArgs: [owner]))
          row['id'] as String
      };

  test('byte counter handles every UTF-8 width and malformed UTF-16', () {
    for (final text in [
      '',
      'ASCII',
      '中文',
      '\u007f\u0080\u07ff\u0800',
      '\u{1F44B}\u{10FFFF}',
      '\ud800',
      '\udfff',
      '\ud800\ud800\udc00\udfff',
      '\n\r\b\f\t\u0000"\\',
      String.fromCharCodes(List.generate(65536, (i) => i)),
    ]) {
      expect(utf8ByteLength(text), utf8.encode(text).length);
      expect(utf8ByteLength(text, jsonString: true),
          utf8.encode(jsonEncode(text)).length);
    }
  });

  test('the original snapshot limit includes nested posts and placement fields',
      () async {
    final snapshot = {
      'posts': [
        {..._post('a', _post('b')), 'pinned': true, 'note': '中\n\u{1F44B}'},
        {
          'other': [null, 1.5, false, {}, []]
        }
      ]
    };
    final bytes = utf8.encode(jsonEncode(snapshot)).length;
    expect(await prepareDocument(snapshot, maxBytes: bytes - 1), isNull);
    final exact = await prepareDocument(snapshot, maxBytes: bytes);
    expect(exact!.bytes, utf8.encode(exact.body).length);
    expect(exact.refs, {'a'});
    expect(exact.posts, hasLength(2));
  });

  test('document bytes include escaped strings and multibyte characters',
      () async {
    for (final s in ['', 'abc', 'x\n"\\', '中文', '\u{1f44b}', '\ud800x\udfff']) {
      await db.write('1', 'value', {'s': s});
      final row = (await raw.query('documents')).single;
      expect(row['bytes'], utf8.encode(jsonEncode({'s': s})).length);
    }
  });

  test('overlap preserves unchanged canonical rows and edges', () async {
    final post = _post('a', _post('b'));
    await db.write('1', 'a', {'post': post});
    await raw.execute('CREATE TEMP TABLE edits(name TEXT)');
    for (final table in ['posts', 'post_edges']) {
      for (final action in ['INSERT', 'UPDATE', 'DELETE']) {
        await raw.execute(
            "CREATE TEMP TRIGGER ${table}_$action AFTER $action ON $table BEGIN INSERT INTO edits VALUES ('$table'); END");
      }
    }
    await db.write('1', 'b', {'post': post, 'other': true});
    expect(await raw.query('edits'), isEmpty);
    await db.write('1', 'b', {
      'post': {...post, 'text': 'longer edited text'}
    });
    final edits = await raw.query('edits');
    expect(edits, isNotEmpty);
    expect(edits.every((row) => row['name'] == 'posts'), isTrue);
    expect((await db.read('1', 'a'))!['post']['text'], 'longer edited text');
  });

  test('queued saves write only the last payload per timeline and anchor',
      () async {
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    addTearDown(store.close);
    await raw.execute('CREATE TABLE saved(key TEXT)');
    await raw.execute(
        'CREATE TRIGGER count_docs AFTER INSERT ON documents BEGIN INSERT INTO saved VALUES (NEW.key); END');
    await Future.wait([
      for (var i = 0; i < 10; i++) ...[
        store.saveLatest('1', {'n': i}),
        store.saveAnchor('1', '$i'),
        store.saveTimeline('1', 'group', {'n': i + 1}),
      ],
    ]);
    expect(await store.loadLatest('1'), {'n': 9, 'anchor': '9'});
    expect(await store.loadTimeline('1', 'group'), {'n': 10});
    expect((await raw.query('saved')).map((r) => r['key']),
        unorderedEquals(['latest', 'anchor', 'timeline_group']));
  });

  test('timeline coalescing respects reads, account generations and clears',
      () async {
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    addTearDown(store.close);
    final first = store.saveLatest('1', {'n': 1});
    final read = store.loadLatest('1');
    final second = store.saveLatest('1', {'n': 2});
    await Future.wait([first, second]);
    expect(await read, {'n': 1});
    expect(await store.loadLatest('1'), {'n': 2});
    final stale = store.saveAnchor('1', 'stale');
    store.owner.value = '2';
    final other = store.saveLatest('2', {'n': 3});
    await Future.wait([stale, other]);
    store.owner.value = '1';
    expect(await store.loadLatest('1'), {'n': 2});
    final clear = store.clearAccount('1');
    final fresh = store.saveLatest('1', {'n': 4});
    await Future.wait([clear, fresh]);
    expect(await store.loadLatest('1'), {'n': 4});
    expect(await db.read('2', 'latest'), {'n': 3});
  });

  test('refresh saves once, including progress before a failed gap fetch',
      () async {
    final store = _TimelineStore();
    addTearDown(store.dispose);
    var calls = 0;
    final feed = FeedController(
        readingStore: store,
        load: (_) async {
          if (++calls == 3) throw const FeedException('offline');
          return FeedPage(
              posts: [WeiboPost(id: '${5 - calls}', author: 'A', text: 'body')],
              next: FeedCursor({'page': '$calls'}));
        })
      ..timelineRefreshPageLimit = 3;
    addTearDown(feed.dispose);
    await feed.restoreTimeline('1');
    await feed.refresh();
    expect(calls, 3);
    expect(store.saves, hasLength(1));
    expect((store.saves.single['posts'] as List).map((row) => row['id']),
        ['4', '3', '1']);
    feed.rememberPost('3');
    expect(feed.readingAnchor, '3');
    feed.removePost('3');
    feed.rememberPost('3');
    expect(feed.readingAnchor, isNot('3'));
  });

  test(
      'GC follows multiple hops and never sweeps another owner or a no-op deletion',
      () async {
    final chain = _post('a', _post('b', _post('c')));
    for (final uid in ['1', '2']) {
      await db.write(uid, 'list', {'post': chain});
      await raw.insert('posts', {'owner': uid, 'id': 'orphan', 'body': '{}'});
    }
    await db.remove('1', 'missing');
    expect(await ids('1'), contains('orphan'));
    await db.write('1', 'keep', {'post': _post('b')});
    await db.writeBatch('1', {'list': null, 'missing': null});
    expect(await ids('1'), {'b', 'c'});
    await db.remove('1', 'keep');
    expect(await ids('1'), isEmpty);
    expect(await ids('2'), {'a', 'b', 'c', 'orphan'});
    expect(
        (await db.read('2', 'list'))!['post']['retweet']['retweet']['id'], 'c');
    expect(await raw.query('post_edges', where: 'owner=?', whereArgs: ['1']),
        isEmpty);
  });

  test('batch trim flushes a pending read, preserves pins and collects victims',
      () async {
    for (final key in ['old', 'middle', 'new', 'fixed']) {
      await db.write('1', key,
          {'data': 'x' * (512 * 1024), 'post': _post(key, _post('shared'))},
          protect: key == 'fixed');
    }
    await raw.execute('UPDATE documents SET accessed=rowid');
    await db.read('1', 'old');
    expect(
        (await raw.query('documents', where: "key='old'")).single['accessed'],
        1);
    expect(await db.trimDocuments(1200 * 1024), isTrue);
    expect(await db.documentKeys('1', ''), {'old', 'fixed'});
    expect(await ids('1'), {'old', 'fixed', 'shared'});
    expect(await raw.query('post_edges'), hasLength(2));
    expect(await db.trimDocuments(1024, requireFit: true), isFalse);
    expect(await db.documentKeys('1', ''), {'old', 'fixed'});
  });

  test('access updates are coalesced on write and flushed at close', () async {
    await db.write('1', 'a', {'ok': true});
    await raw.execute('UPDATE documents SET accessed=1');
    await raw.execute('CREATE TEMP TABLE touches(n INTEGER)');
    await raw.execute(
        'CREATE TEMP TRIGGER touch AFTER UPDATE OF accessed ON documents BEGIN INSERT INTO touches VALUES (1); END');
    for (var i = 0; i < 3; i++) {
      await db.read('1', 'a');
    }
    expect(await raw.query('touches'), isEmpty);
    await db.write('1', 'b', {'ok': true});
    expect(await raw.query('touches'), hasLength(1));
    await raw.execute('UPDATE documents SET accessed=1');
    await db.read('1', 'b');
    await db.close();
    raw = await db.database;
    expect((await raw.query('documents', where: "key='b'")).single['accessed'],
        greaterThan(1));
  });

  test(
      'prefix ranges handle supplementary characters and literal wildcard keys',
      () async {
    const prefix = '中\u{1f44b}%_';
    for (final owner in ['1', '2']) {
      await db.writeBatch(owner, {
        for (final k in [prefix, '${prefix}x', '中x', 'a']) k: {'ok': true}
      });
      final path = '/$owner/$prefix/a';
      await db.pin(path, owner);
      await db.writeMediaAccess({path: 1});
    }
    expect(await db.documentKeys('1', prefix), {prefix, '${prefix}x'});
    await db.clearOwner('1', mediaPrefix: '/1/$prefix/');
    expect(await db.protectedMedia(), {'/2/$prefix/a'});
    expect(await db.mediaAccessTimes(), {'/2/$prefix/a': 1});
    expect(await db.documentKeys('2', ''), hasLength(4));
  });

  test('unpin removes aliases only for paths losing their last tag', () async {
    for (final path in ['a', 'b', 'c']) {
      await db.alias('1', path, path);
      await db.pin(path, 'first');
    }
    await db.pin('b', 'second');
    await db.alias('2', 'other', 'a');
    expect(await db.unpin('first'), unorderedEquals(['a', 'c']));
    expect(await db.aliasPath('2', 'other'), isNull);
    expect(await db.aliasPath('1', 'b'), 'b');
    expect(await db.unpin('second'), ['b']);
    expect(await raw.query('media_aliases'), isEmpty);
  });

  test('migration batches legacy edges and seeds the byte counters', () async {
    final path = '${dir.path}/legacy.db';
    final legacy = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 3,
            onCreate: (db, _) async {
              for (final sql in const [
                'CREATE TABLE posts(owner TEXT,id TEXT,body TEXT NOT NULL,PRIMARY KEY(owner,id))',
                'CREATE TABLE documents(owner TEXT,key TEXT,body TEXT,bytes INTEGER,accessed INTEGER,protected INTEGER,category TEXT,PRIMARY KEY(owner,key))',
                'CREATE TABLE refs(owner TEXT,key TEXT,post TEXT,PRIMARY KEY(owner,key,post))',
                'CREATE TABLE media_pins(path TEXT,tag TEXT,PRIMARY KEY(path,tag))',
                'CREATE TABLE media_aliases(owner TEXT,key TEXT,path TEXT,PRIMARY KEY(owner,key))',
              ]) {
                await db.execute(sql);
              }
            }));
    final batch = legacy.batch();
    for (var i = 0; i < 105; i++) {
      batch.insert('posts', {
        'owner': '1',
        'id': '$i',
        'body': jsonEncode({
          'text': '中文',
          'retweet': {'__postRef': '${i + 1}'}
        })
      });
    }
    await batch.commit(noResult: true);
    await legacy.close();
    final upgraded = OfflineDatabase(path);
    addTearDown(upgraded.close);
    final database = await upgraded.database;
    expect(await database.query('post_edges'), hasLength(105));
    final measured = (await database
            .rawQuery('SELECT SUM(length(CAST(body AS BLOB))) AS n FROM posts'))
        .single['n'];
    expect((await database.query('usage_totals')).single['bytes'], measured);
  });

  test('byte totals survive replacements, pin patches, rollback and GC',
      () async {
    Future<void> check() async {
      final actual = <String, int>{};
      for (final table in ['documents', 'posts']) {
        for (final row in await raw.query(table)) {
          final size = utf8.encode(row['body'] as String).length;
          expect(row['bytes'], size);
          final category = row['category'] as String? ?? 'reading';
          actual[category] = (actual[category] ?? 0) + size;
        }
      }
      final stored = await raw.query('usage_totals', where: 'bytes<>0');
      expect({for (final row in stored) row['category']: row['bytes']}, actual);
      final logical = actual.values.fold<int>(0, (a, b) => a + b);
      final physical = await File(db.path).length();
      final parts = await db.usage();
      expect(parts.values.fold<int>(0, (a, b) => a + b),
          physical > logical ? physical : logical);
    }

    await db.write('1', 'doc', {'post': _post('p', _post('q'))},
        category: 'saved');
    await check();
    await db.write('1', 'doc', {'post': _post('p')}, category: 'other');
    await db.patchPins('1', {'p': true}, observedAt: 10);
    await check();
    await raw.execute(
        "CREATE TRIGGER fail_insert BEFORE INSERT ON documents WHEN NEW.key='fail' BEGIN SELECT RAISE(ABORT,'rollback'); END");
    await expectLater(
        db.writeBatch('1', {
          'doc': {'new': true},
          'fail': {'value': 1}
        }),
        throwsA(anything));
    await check();
    expect((await db.read('1', 'doc'))!['post']['retweet']['id'], 'q');
    await db.write('1', 'doc', {'post': _post('p')}, authoritative: true);
    expect(await ids('1'), {'p'});
    await check();
    await db.remove('1', 'doc');
    await check();
  });

  test('large identical batches retain all posts across SQL variable limits',
      () async {
    final value = {
      'posts': [for (var i = 0; i < 1005; i++) _post('$i')]
    };
    await db.write('1', 'first', value);
    await raw.execute(
        "CREATE TEMP TRIGGER no_replacement BEFORE INSERT ON posts BEGIN SELECT RAISE(ABORT,'unexpected post rewrite'); END");
    await db.write('1', 'second', value);
    await db.remove('1', 'first');
    expect((await db.read('1', 'second'))!['posts'], hasLength(1005));
    await db.remove('1', 'second');
    expect(await ids('1'), isEmpty);
  });

  test('a slow large write cannot overtake a later small replacement',
      () async {
    final large = db.write('1', 'timeline', {'body': 'a' * (512 * 1024)});
    final small = db.write('1', 'timeline', {'body': 'latest'});
    await Future.wait([large, small]);
    expect((await db.read('1', 'timeline'))!['body'], 'latest');
  });

  test('a shared repost is charged to its final root in LRU order', () async {
    final big = {..._post('large'), 'text': 'a' * (512 * 1024)};
    await db.write('1', 'first', {'post': _post('a', big)});
    await db.write('1', 'second', {'post': _post('b', big)});
    await db
        .write('2', 'last', {'post': _post('b'), 'body': 'x' * (256 * 1024)});
    expect(await db.trimDocuments(450 * 1024), isTrue);
    expect(await db.documentKeys('1', ''), isEmpty);
    expect(await db.documentKeys('2', ''), {'last'});
    expect(await ids('1'), isEmpty);
    expect(await ids('2'), {'b'});
  });

  test('large victim and pin sets stay under SQLite parameter limits',
      () async {
    final batch = raw.batch();
    for (var i = 0; i < 1005; i++) {
      batch.insert('media_pins', {'path': '/p$i', 'tag': 'drop'});
      batch.insert(
          'media_aliases', {'owner': '1', 'key': 'k$i', 'path': '/p$i'});
    }
    await batch.commit(noResult: true);
    await db.pin('/p42', 'keep');
    expect(await db.unpin('drop'), hasLength(1004));
    expect((await raw.query('media_aliases')).single['path'], '/p42');
    await db.writeBatch('1', {
      for (var i = 0; i < 1005; i++) 'key$i': {'n': i}
    });
    await db.write('2', 'fixed', {'ok': true}, protect: true);
    await db.trimDocuments(0);
    expect(await db.documentKeys('1', ''), isEmpty);
    expect(await db.read('2', 'fixed'), {'ok': true});
  });

  test('a write over the limit evicts before returning and publishes usage',
      () async {
    const mb = ReadingStore.bytesPerMb;
    final anchor = File('${dir.path}/reading-v1/1/anchor.json');
    await anchor.parent.create(recursive: true);
    final file = await anchor.open(mode: FileMode.write);
    try {
      await file.truncate(29 * mb);
    } finally {
      await file.close();
    }
    final store = ReadingStore(directory: () async => dir)..owner.value = '1';
    addTearDown(store.close);
    await store.setStorageLimit(32);
    final payload = {'body': 'x' * (2 * mb)};
    await store.saveSharedSnapshot('1', 'older', payload);
    await store.saveSharedSnapshot('1', 'newer', payload);
    expect(await db.documentKeys('1', ''), {'newer'});
    expect(store.usage.value.usedBytes, lessThanOrEqualTo(32 * mb));
    final before = store.usage.value;
    await store.refreshStorage();
    expect(store.usage.value, before);
  });

  test('patchPins batches >499 lookups/updates and honors completeOwnProfile & observedAt',
      () async {
    await db.write('1', 'bulk', {
      'posts': [
        for (var i = 1; i <= 520; i++)
          {
            ..._post('p$i'),
            'uid': '1',
            if (i == 520) 'verifiedPinned': true,
            if (i == 520) 'verifiedPinObservedAt': 50,
            if (i == 10) 'verifiedPinObservedAt': 300,
          },
      ],
    });
    final incoming = <String, bool>{
      for (var i = 1; i <= 510; i++) 'p$i': i <= 2,
    };
    final result = await db.patchPins(
      '1',
      incoming,
      observedAt: 200,
      completeOwnProfile: true,
    );
    expect(result['p1'], isTrue);
    expect(result['p10'], isFalse);
    expect(result['p520'], isFalse);

    final doc = await db.read('1', 'bulk');
    final posts = {
      for (final p in (doc!['posts'] as List).cast<Map<String, dynamic>>())
        p['id'] as String: p,
    };
    expect(posts['p1']!['pinned'], isTrue);
    expect(posts['p1']!['pinnedObservedAt'], 200);
    // p10 already had newer verifiedPinObservedAt (300 > 200), so it must not regress.
    expect(posts['p10']!['pinnedObservedAt'], isNull);
    // p520 was discovered via completeOwnProfile and unpinned.
    expect(posts['p520']!['pinned'], isFalse);
    expect(posts['p520']!['pinnedObservedAt'], 200);
  });
}
