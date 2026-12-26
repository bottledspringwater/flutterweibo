import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:sqflite/sqflite.dart';

import '../../performance/background_work.dart';
import 'document_access.dart';
import 'document_codec.dart';
import 'eviction.dart';
import 'post_merge.dart';
import 'schema.dart';

/// Account-scoped documents reference canonical posts; placement stays local.
class OfflineDatabase {
  OfflineDatabase(this.path);
  final String path;
  Future<Database>? _opening;
  Future<void>? _closing;
  Future<Database> get database {
    final closing = _closing;
    if (closing != null) return closing.then((_) => database);
    return _opening ??= _open();
  }

  Future<Database> _open() async {
    try {
      return await openOfflineDatabase(path);
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  final _access = DocumentAccess();

  // Writers arriving during a flush must wait for the same barrier. Otherwise
  // the second writer can see an empty buffer and reach SQLite first.
  Future<Database>? _flushing;

  Future<Database> _beforeWrite() => _flushing ??= database.then((db) async {
        await _access.flush(db);
        return db;
      }).whenComplete(() => _flushing = null);

  Future<Map<String, int>> mediaAccessTimes() async => {
        for (final row in await (await database).query('media_access'))
          row['path'] as String: row['last_accessed'] as int,
      };

  Future<void> writeMediaAccess(Map<String, int?> changes) async {
    if (changes.isEmpty) return;
    final batch = (await _beforeWrite()).batch();
    for (final MapEntry(:key, :value) in changes.entries) {
      if (value == null) {
        batch.delete('media_access', where: 'path=?', whereArgs: [key]);
      } else {
        batch.insert('media_access', {'path': key, 'last_accessed': value},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
    await batch.commit(noResult: true);
  }

  Future<Set<String>> documentKeys(String owner, String prefix) async {
    final rows = await (await database).query('documents',
        columns: const ['key'],
        where: 'owner=? AND key >= ? AND key < ?',
        whereArgs: [owner, prefix, '$prefix\u{10FFFF}']);
    return rows.map((row) => row['key'] as String).toSet();
  }

  Future<Map<String, dynamic>?> read(String owner, String key) async {
    final db = await database;
    final snapshot = await db.transaction((tx) async {
      final rows = await tx.rawQuery("""
        SELECT body, EXISTS(
          SELECT 1 FROM refs WHERE refs.owner=documents.owner AND refs.key=documents.key
        ) AS has_refs
        FROM documents WHERE owner=? AND key=?
      """, [owner, key]);
      if (rows.isEmpty) return null;
      final body = rows.single['body'] as String;
      final posts = rows.single['has_refs'] == 0
          ? const <Map<String, Object?>>[]
          : await tx.rawQuery("""
        WITH RECURSIVE needed(id) AS (
          SELECT post FROM refs WHERE owner=? AND key=?
          UNION
          SELECT child FROM post_edges JOIN needed ON post_edges.parent=needed.id
          WHERE post_edges.owner=?
        )
        SELECT posts.id, posts.body FROM posts JOIN needed ON posts.id=needed.id
        WHERE posts.owner=?
      """, [owner, key, owner, owner]);
      final size = posts.fold(body.length,
          (length, row) => length + (row['body'] as String).length);
      return (body: body, posts: posts, size: size);
    });
    if (snapshot == null) return null;
    final result = await decodeInBackground(
      (
        snapshot.body,
        snapshot.posts.map(Map<String, Object?>.of).toList(),
      ),
      expandDocument,
      large: snapshot.size >= largeJsonThreshold,
    );
    if (result == null) return null;
    _access.touch(owner, key);
    return result;
  }

  Future<bool> recordHistoryPost(
    String owner,
    Map<String, dynamic> postSnapshot, {
    int maxEntries = 300,
  }) async {
    final extracted = extractDocumentPosts(postSnapshot);
    final newRef = extracted.body;
    if (newRef is! Map<String, dynamic>) return false;
    final newId = newRef['__postRef'];
    if (newId is! String || newId.isEmpty) return false;

    final db = await _beforeWrite();
    return db.transaction((tx) async {
      final rows = await tx.query(
        'documents',
        columns: const ['body'],
        where: 'owner=? AND key=?',
        whereArgs: [owner, 'history'],
      );
      if (rows.isEmpty) return false;
      final doc = await decodeRowInBackground(rows.single['body']);
      final existing = doc?['posts'];
      if (existing is! List) return false;

      final oldRefs = <String>{};
      final retained = <Object?>[newRef];
      final newRefs = <String>{newId};
      for (final item in existing) {
        if (item is! Map) continue;
        final id = item['__postRef'];
        if (id is! String || id.isEmpty) continue;
        oldRefs.add(id);
        if (retained.length < maxEntries && newRefs.add(id)) {
          retained.add(item);
        }
      }

      final updatedDoc = <String, dynamic>{...?doc, 'posts': retained};
      final encoded = jsonEncode(updatedDoc);
      final batch = tx.batch();
      final deletedEdges = await mergeAndStagePosts(
        tx,
        owner,
        extracted.posts,
        authoritative: false,
        batch: batch,
      );
      batch.update(
        'documents',
        {
          'body': encoded,
          'bytes': utf8ByteLength(encoded),
          'accessed': _access.timestamp(),
          'protected': 1,
          'category': 'reading',
        },
        where: 'owner=? AND key=?',
        whereArgs: [owner, 'history'],
      );
      batch.insert(
        'refs',
        {'owner': owner, 'key': 'history', 'post': newId},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      final removedRefs = oldRefs.difference(newRefs).toList(growable: false);
      const keysPerDelete = 400;
      for (var offset = 0;
          offset < removedRefs.length;
          offset += keysPerDelete) {
        final chunk = removedRefs.skip(offset).take(keysPerDelete).toList();
        final placeholders = List.filled(chunk.length, '?').join(',');
        batch.delete(
          'refs',
          where: 'owner=? AND key=? AND post IN ($placeholders)',
          whereArgs: [owner, 'history', ...chunk],
        );
      }
      await batch.commit(noResult: true);
      if (deletedEdges || removedRefs.isNotEmpty) {
        await collectGarbage(tx, owner);
      }
      return true;
    });
  }

  Future<void> write(String owner, String key, Map<String, dynamic> value,
      {bool authoritative = false,
      bool protect = false,
      String category = 'reading',
      DatabaseExecutor? transaction}) async {
    Future<void> run(DatabaseExecutor tx) async {
      // Reserve the transaction in call order, before yielding to the worker.
      final document = (await prepareDocument(value))!;
      if (await _stage(
          tx, owner, key, document, authoritative, protect, category)) {
        await collectGarbage(tx, owner);
      }
    }

    if (transaction != null) {
      await _access.flush(transaction);
      await run(transaction);
    } else {
      await (await _beforeWrite()).transaction(run);
    }
  }

  Future<void> writePrepared(
      String owner, String key, PreparedDocument document,
      {required bool protect}) async {
    await (await _beforeWrite()).transaction((tx) async {
      if (await _stage(tx, owner, key, document, false, protect, 'reading')) {
        await collectGarbage(tx, owner);
      }
    });
  }

  Future<bool> _stage(
      DatabaseExecutor tx,
      String owner,
      String key,
      PreparedDocument document,
      bool authoritative,
      bool protect,
      String category,
      {Set<String>? previous}) async {
    final newRefs = document.refs;
    final oldRefs = previous ??
        (await _readRefs(tx, owner, [key]))[key] ??
        const <String>{};
    final batch = tx.batch();
    final deletedEdges = await mergeAndStagePosts(
      tx,
      owner,
      document.posts,
      authoritative: authoritative,
      batch: batch,
    );
    batch.insert(
        'documents',
        {
          'owner': owner,
          'key': key,
          'body': document.body,
          'bytes': document.bytes,
          'accessed': _access.timestamp(),
          'protected': protect ? 1 : 0,
          'category': category,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
    for (final id in newRefs) {
      batch.insert('refs', {'owner': owner, 'key': key, 'post': id},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);

    return deletedEdges || oldRefs.any((id) => !newRefs.contains(id));
  }

  Future<Map<String, Set<String>>> _readRefs(
      DatabaseExecutor tx, String owner, List<String> keys) async {
    final result = <String, Set<String>>{};
    for (var start = 0; start < keys.length; start += 499) {
      final chunk = keys.skip(start).take(499).toList();
      final rows = await tx.query('refs',
          columns: const ['key', 'post'],
          where:
              "owner=? AND key IN (${List.filled(chunk.length, '?').join(',')})",
          whereArgs: [owner, ...chunk]);
      for (final row in rows) {
        (result[row['key'] as String] ??= <String>{})
            .add(row['post'] as String);
      }
    }
    return result;
  }

  Future<void> writeBatch(
      String owner, Map<String, Map<String, dynamic>?> documents,
      {bool protect = false, String category = 'reading'}) async {
    await (await _beforeWrite()).transaction((tx) async {
      final prepared = await prepareBatch(documents);
      var needsGc = false;
      final removed = <String>[];
      final old = await _readRefs(tx, owner, [
        for (final entry in prepared.entries)
          if (entry.value != null) entry.key
      ]);
      for (final entry in prepared.entries) {
        final document = entry.value;
        if (document == null) {
          removed.add(entry.key);
        } else {
          final lostRefs = await _stage(
              tx, owner, entry.key, document, false, protect, category,
              previous: old[entry.key] ?? const {});
          needsGc = needsGc || lostRefs;
        }
      }
      if (await deleteDocuments(tx, owner, removed) || needsGc) {
        await collectGarbage(tx, owner);
      }
    });
  }

  Future<Map<String, bool>> patchPins(String owner, Map<String, bool> pins,
      {required int observedAt, bool completeOwnProfile = false}) async {
    final changes = Map<String, bool>.of(pins);
    await (await _beforeWrite()).transaction((tx) async {
      if (completeOwnProfile) {
        // Only inspect the small subset previously marked as verified pins.
        // JSON metadata stays compatible with the existing database schema.
        final old = await tx.query('posts',
            columns: const ['id', 'body'],
            where: 'owner=? AND body LIKE ?',
            whereArgs: [owner, '%"verifiedPinned":true%']);
        if (old.isNotEmpty) {
          final previous = await decodeRows({
            for (final row in old)
              if (row['body'] case final String body) row['id'] as String: body,
          });
          for (final entry in previous.entries) {
            final body = entry.value;
            if (body != null &&
                body['verifiedPinned'] == true &&
                body['uid'] == owner) {
              changes.putIfAbsent(entry.key, () => false);
            }
          }
        }
      }
      if (changes.isEmpty) return;
      final ids = changes.keys.toList(growable: false);
      final rawBodies = <String, String>{};
      const chunkSize = 499;
      for (var offset = 0; offset < ids.length; offset += chunkSize) {
        final chunk = ids.skip(offset).take(chunkSize).toList();
        final placeholders = List.filled(chunk.length, '?').join(',');
        final rows = await tx.query('posts',
            columns: const ['id', 'body'],
            where: 'owner=? AND id IN ($placeholders)',
            whereArgs: [owner, ...chunk]);
        for (final row in rows) {
          if (row['body'] case final String body) {
            rawBodies[row['id'] as String] = body;
          }
        }
      }
      final bodies = await decodeRows(rawBodies);
      final batch = tx.batch();
      for (final entry in changes.entries) {
        final body = bodies[entry.key];
        if (body == null) continue;
        final before = body['verifiedPinObservedAt'];
        if (before is int && before > observedAt) continue;
        body['verifiedPinned'] = entry.value;
        body['verifiedPinObservedAt'] = observedAt;
        final encoded = jsonEncode(body);
        batch.update(
            'posts', {'body': encoded, 'bytes': utf8ByteLength(encoded)},
            where: 'owner=? AND id=?', whereArgs: [owner, entry.key]);
      }
      await batch.commit(noResult: true);
    });
    return changes;
  }

  Future<void> remove(String owner, String key) async {
    await (await _beforeWrite()).transaction((tx) async {
      if (await deleteDocuments(tx, owner, [key]))
        await collectGarbage(tx, owner);
    });
  }

  Future<void> clear({bool includeProtected = false, String? category}) async {
    await (await _beforeWrite()).transaction((tx) async {
      if (includeProtected && category == null) {
        await tx.delete('media_pins');
        await tx.delete('media_aliases');
      }
      final filters = [
        if (!includeProtected) 'protected=0',
        if (category != null) 'category=?',
      ];
      final args = category == null ? null : [category];
      final owners = await tx.query('documents',
          columns: const ['owner'],
          distinct: true,
          where: [
            ...filters,
            'EXISTS (SELECT 1 FROM refs r WHERE r.owner=documents.owner AND r.key=documents.key)'
          ].join(' AND '),
          whereArgs: args);
      await tx.delete('documents',
          where: filters.isEmpty ? null : filters.join(' AND '),
          whereArgs: args);
      for (final row in owners) {
        await collectGarbage(tx, row['owner'] as String);
      }
    });
  }

  Future<void> clearOwner(String owner, {required String mediaPrefix}) async {
    await (await _beforeWrite()).transaction((tx) async {
      for (final table in const ['media_pins', 'media_access']) {
        await tx.delete(table,
            where: 'path >= ? AND path < ?',
            whereArgs: [mediaPrefix, '$mediaPrefix\u{10FFFF}']);
      }
      for (final table in const [
        'media_aliases',
        'documents',
        'post_edges',
        'posts'
      ]) {
        await tx.delete(table, where: 'owner=?', whereArgs: [owner]);
      }
    });
  }

  Future<int> protectedDocumentBytes() async {
    final db = await database;
    return Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COALESCE(SUM(bytes), 0) FROM documents WHERE protected=1')) ??
        0;
  }

  Future<Map<String, int>> usage() async {
    final db = await database;
    final rows = await db
        .rawQuery('SELECT category,bytes FROM usage_totals WHERE bytes>0');
    final result = <String, int>{
      'reading': 0,
      for (final row in rows) row['category'] as String: row['bytes'] as int
    };
    final logical = result.values.fold<int>(0, (a, b) => a + b);
    final file = File(path);
    if (await file.exists()) {
      final physical = await file.length();
      if (physical > logical)
        result['reading'] = (result['reading'] ?? 0) + physical - logical;
    }
    return result;
  }

  Future<void> compact() async {
    final db = await _beforeWrite();
    await db.execute('VACUUM');
    // usage() measures the main file. Apply the compacted WAL pages to it.
    await db.rawQuery('PRAGMA wal_checkpoint(PASSIVE)');
  }

  Future<bool> get isEmpty async {
    final db = await database;
    return (Sqflite.firstIntValue(await db.rawQuery(
                'SELECT (SELECT count(*) FROM documents)+(SELECT count(*) FROM media_pins)')) ??
            0) ==
        0;
  }

  Future<Set<String>> protectedMedia() async => (await (await database)
          .query('media_pins', columns: const ['path'], distinct: true))
      .map((r) => r['path'] as String)
      .toSet();
  Future<void> pin(String path, String tag) async =>
      (await _beforeWrite()).insert('media_pins', {'path': path, 'tag': tag},
          conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<List<String>> unpin(String tag) async {
    return (await _beforeWrite()).transaction((tx) async {
      const unused = '''
        SELECT p.path FROM media_pins p WHERE p.tag=? AND NOT EXISTS (
          SELECT 1 FROM media_pins other WHERE other.path=p.path AND other.tag<>p.tag
        )
      ''';
      final rows = await tx.rawQuery(unused, [tag]);
      await tx.delete('media_aliases',
          where: 'path IN ($unused)', whereArgs: [tag]);
      await tx.delete('media_pins', where: 'tag=?', whereArgs: [tag]);
      return [for (final row in rows) row['path'] as String];
    });
  }

  Future<bool> evictOldest() async {
    return (await _beforeWrite()).transaction((tx) async {
      final rows = await tx.query('documents',
          columns: const ['owner', 'key'],
          where: 'protected=0',
          orderBy: 'accessed,rowid',
          limit: 1);
      if (rows.isEmpty) return false;
      final owner = rows.single['owner'] as String;
      if (await deleteDocuments(tx, owner, [rows.single['key'] as String])) {
        await collectGarbage(tx, owner);
      }
      return true;
    });
  }

  Future<bool> trimDocuments(int budget, {bool requireFit = false}) async {
    final db = await _beforeWrite();
    try {
      final changed =
          await db.transaction((tx) => evictToBudget(tx, budget, requireFit));
      final file = File(path);
      if (changed || await file.exists() && await file.length() > budget)
        await compact();
      return true;
    } on CannotFitDocuments {
      return false;
    }
  }

  Future<void> alias(String owner, String key, String path) async {
    await (await _beforeWrite()).insert(
        'media_aliases', {'owner': owner, 'key': key, 'path': path},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> aliasPath(String owner, String key) async {
    final rows = await (await database).query('media_aliases',
        columns: const ['path'],
        where: 'owner=? AND key=?',
        whereArgs: [owner, key]);
    return rows.isEmpty ? null : rows.single['path'] as String;
  }

  Future<void> removeAlias(String owner, String key) async {
    await (await _beforeWrite()).delete('media_aliases',
        where: 'owner=? AND key=?', whereArgs: [owner, key]);
  }

  Future<void> close() {
    final existing = _closing;
    if (existing != null) return existing;
    final pending = _opening;
    if (pending == null) return Future.value();
    return _closing = pending.then((db) async {
      await _access.flush(db);
      await db.close();
    }).whenComplete(() {
      _opening = null;
      _closing = null;
    });
  }
}
