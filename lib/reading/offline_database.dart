import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:sqflite/sqflite.dart';

import '../feed/post_snapshot.dart';
import '../performance/background_work.dart';

class _CannotFitDocuments implements Exception {
  const _CannotFitDocuments();
}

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
      return await openDatabase(path,
          version: 6,
          singleInstance: false,
          onConfigure: (db) async {
            await db.execute('PRAGMA foreign_keys=ON');
            await db.execute('PRAGMA busy_timeout=1000');
            try {
              await db.rawQuery('PRAGMA journal_mode=WAL');
            } catch (_) {}
            try {
              await db.execute('PRAGMA synchronous=NORMAL');
            } catch (_) {}
          },
          onCreate: (db, _) async {
            await db.execute(
                'CREATE TABLE documents(owner TEXT, key TEXT, body TEXT NOT NULL, bytes INTEGER NOT NULL, accessed INTEGER NOT NULL, protected INTEGER NOT NULL DEFAULT 0, category TEXT NOT NULL, PRIMARY KEY(owner,key))');
            await db.execute(
                'CREATE TABLE posts(owner TEXT, id TEXT, body TEXT NOT NULL, PRIMARY KEY(owner,id))');
            await db.execute(
                'CREATE TABLE refs(owner TEXT, key TEXT, post TEXT, PRIMARY KEY(owner,key,post), FOREIGN KEY(owner,key) REFERENCES documents(owner,key) ON DELETE CASCADE)');
            await _createRefsIndex(db);
            await db.execute(
                'CREATE TABLE media_pins(path TEXT, tag TEXT, PRIMARY KEY(path,tag))');
            await db.execute(
                'CREATE TABLE media_aliases(owner TEXT, key TEXT, path TEXT, PRIMARY KEY(owner,key))');
            await db.execute(
                'CREATE TABLE post_edges(owner TEXT, parent TEXT, child TEXT, PRIMARY KEY(owner,parent,child))');
            await _createMediaAccess(db);
          },
          onUpgrade: (db, old, _) async {
            if (old < 2)
              await db.execute(
                  'CREATE TABLE IF NOT EXISTS media_pins(path TEXT, tag TEXT, PRIMARY KEY(path,tag))');
            if (old < 3)
              await db.execute(
                  'CREATE TABLE IF NOT EXISTS media_aliases(owner TEXT, key TEXT, path TEXT, PRIMARY KEY(owner,key))');
            if (old < 4) {
              await db.execute(
                  'CREATE TABLE IF NOT EXISTS post_edges(owner TEXT, parent TEXT, child TEXT, PRIMARY KEY(owner,parent,child))');
              var offset = 0;
              while (true) {
                final rows =
                    await db.query('posts', limit: 100, offset: offset);
                if (rows.isEmpty) break;
                for (final row in rows)
                  for (final child in _references(
                      await _decodeRowInBackground(row['body']))) {
                    await db.insert(
                        'post_edges',
                        {
                          'owner': row['owner'],
                          'parent': row['id'],
                          'child': child
                        },
                        conflictAlgorithm: ConflictAlgorithm.ignore);
                  }
                offset += rows.length;
              }
            }
            if (old < 5) await _createMediaAccess(db);
            if (old < 6) await _createRefsIndex(db);
          });
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  static Future<void> _createMediaAccess(DatabaseExecutor db) => db.execute(
      'CREATE TABLE IF NOT EXISTS media_access(path TEXT PRIMARY KEY, last_accessed INTEGER NOT NULL)');

  static Future<void> _createRefsIndex(DatabaseExecutor db) => db.execute(
      'CREATE INDEX IF NOT EXISTS idx_refs_owner_post ON refs(owner, post)');

  Future<Map<String, int>> mediaAccessTimes() async => {
        for (final row in await (await database).query('media_access'))
          row['path'] as String: row['last_accessed'] as int,
      };

  Future<void> writeMediaAccess(Map<String, int?> changes) async {
    if (changes.isEmpty) return;
    final batch = (await database).batch();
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

  static Map<String, dynamic>? _decodeRow(Object? body) {
    if (body is! String) return null;
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static FutureOr<Map<String, dynamic>?> _decodeRowInBackground(Object? body) {
    if (body is! String) return null;
    return decodeInBackground(
      body,
      _decodeRow,
      large: body.length >= largeJsonThreshold,
    );
  }

  Future<Set<String>> documentKeys(String owner, String prefix) async {
    final rows = await (await database).query('documents',
        columns: ['key'],
        where: 'owner=? AND substr(key, 1, ?)=?',
        whereArgs: [owner, prefix.length, prefix]);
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
      _expandDocument,
      large: snapshot.size >= largeJsonThreshold,
    );
    if (result == null) return null;
    try {
      await db.update(
        'documents',
        {'accessed': DateTime.now().millisecondsSinceEpoch},
        where: 'owner=? AND key=?',
        whereArgs: [owner, key],
      );
    } catch (_) {
      // Access timestamp is best-effort and must not fail reads.
    }
    return result;
  }

  static Map<String, dynamic>? _expandDocument(
      (String, List<Map<String, Object?>>) input) {
    final (body, posts) = input;
    final storedPosts = {
      for (final row in posts) row['id'] as String: row['body']
    };
    final decoded = <String, Map<String, dynamic>?>{};
    Object? expand(Object? value, int depth) {
      if (depth > 24) throw const FormatException('Invalid offline reference');
      if (value is List) {
        return [for (final item in value) expand(item, depth + 1)];
      }
      if (value is! Map) return value;
      if (value['__postRef'] case final String id) {
        final stored =
            decoded.putIfAbsent(id, () => _decodeRow(storedPosts[id]));
        if (stored == null) return null;
        final Map<String, dynamic> post;
        try {
          post = expand(stored, depth + 1) as Map<String, dynamic>;
        } on FormatException {
          return null;
        }
        final observed = post.remove('verifiedPinObservedAt');
        final verified = post.remove('verifiedPinned');
        final pinnedAt = value['pinnedObservedAt'];
        if (observed is int &&
            verified is bool &&
            observed >= (pinnedAt is int ? pinnedAt : 0)) {
          post['pinned'] = verified;
          post['pinnedObservedAt'] = observed;
        } else {
          post['pinned'] = value['pinned'];
          post['pinnedObservedAt'] = pinnedAt;
        }
        return post;
      }
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key as String: expand(entry.value, depth + 1),
      };
    }

    try {
      return expand(_decodeRow(body), 0) as Map<String, dynamic>?;
    } on FormatException {
      return null;
    }
  }

  static ({
    Object? body,
    List<
        ({
          String id,
          Map<String, dynamic> row,
          Object? pin,
          Object? pinObservedAt,
          Map<String, Object?> incomingAudience,
        })> posts,
  }) _extractDocumentPosts(Object? value) {
    final extracted = <({
      String id,
      Map<String, dynamic> row,
      Object? pin,
      Object? pinObservedAt,
      Map<String, Object?> incomingAudience,
    })>[];
    const audienceFields = [
      'visibilityType',
      'visibilityLabel',
      'canRepost',
      'visibilityObservedAt',
    ];
    Object? walk(Object? node) {
      if (node is List) {
        return [for (final item in node) walk(item)];
      }
      if (node is! Map) return node;
      final row = <String, dynamic>{};
      for (final e in node.entries) {
        row[e.key as String] = walk(e.value);
      }
      if (row['id'] is! String ||
          row['author'] is! String ||
          row['text'] is! String ||
          row['images'] is! List ||
          row['videos'] is! List) {
        return row;
      }
      final id = row['id'] as String;
      final pin = row.remove('pinned');
      final pinObservedAt = row.remove('pinnedObservedAt');
      final incomingAudience = {
        for (final key in audienceFields) key: row[key],
      };
      extracted.add((
        id: id,
        row: row,
        pin: pin,
        pinObservedAt: pinObservedAt,
        incomingAudience: incomingAudience,
      ));
      return {
        '__postRef': id,
        'pinned': pin,
        'pinnedObservedAt': pinObservedAt,
      };
    }

    final body = walk(value);
    return (body: body, posts: extracted);
  }

  static Future<bool> _mergeAndStagePosts(
    DatabaseExecutor tx,
    String owner,
    List<
        ({
          String id,
          Map<String, dynamic> row,
          Object? pin,
          Object? pinObservedAt,
          Map<String, Object?> incomingAudience,
        })> extractedPosts, {
    required bool authoritative,
    required Batch batch,
  }) async {
    if (extractedPosts.isEmpty) return false;
    final uniqueIds = <String>{for (final post in extractedPosts) post.id}
        .toList(growable: false);
    final currentById = <String, Map<String, dynamic>?>{};
    const chunkLimit = 400;
    for (var offset = 0; offset < uniqueIds.length; offset += chunkLimit) {
      final chunk = uniqueIds.skip(offset).take(chunkLimit).toList();
      final placeholders = List.filled(chunk.length, '?').join(',');
      final rows = await tx.query(
        'posts',
        columns: ['id', 'body'],
        where: 'owner=? AND id IN ($placeholders)',
        whereArgs: [owner, ...chunk],
      );
      for (final row in rows) {
        final decoded = await _decodeRowInBackground(row['body']);
        if (decoded?['text'] is String) {
          currentById[row['id'] as String] = decoded;
        }
      }
    }
    final initialEdges = <String, Set<String>>{
      for (final entry in currentById.entries)
        if (entry.value != null) entry.key: _references(entry.value),
    };

    const audienceFields = [
      'visibilityType',
      'visibilityLabel',
      'canRepost',
      'visibilityObservedAt',
    ];
    const mediaFields = [
      'images',
      'videos',
      'mediaOrder',
      'structuredMedia',
    ];
    final finalRows = <String, Map<String, dynamic>>{};
    for (final entry in extractedPosts) {
      final id = entry.id;
      final row = entry.row;
      final pin = entry.pin;
      final pinObservedAt = entry.pinObservedAt;
      final incomingAudience = entry.incomingAudience;
      final previous = currentById[id];
      if (previous != null && !authoritative) {
        if ((row['text'] as String).length <
            (previous['text'] as String).length) {
          for (final field in [
            'text',
            'emoji',
            'mentionLinks',
            'superTopicLinks',
            'isLongText',
          ]) {
            if (previous.containsKey(field)) row[field] = previous[field];
          }
          row['shortLinks'] = previous['shortLinks'] ?? <String, String>{};
        } else if (row['text'] == previous['text'] &&
            (row['shortLinks'] is! Map ||
                (row['shortLinks'] as Map).isEmpty) &&
            previous['shortLinks'] is Map &&
            (previous['shortLinks'] as Map).isNotEmpty) {
          row['shortLinks'] = previous['shortLinks'];
        }
        final keepOrder = row['mediaOrder'] != null ||
            previous['mediaOrder'] != null ||
            row['structuredMedia'] == true ||
            previous['structuredMedia'] == true;
        if (keepOrder) {
          final media = reconcilePostMediaSnapshots(
              row, Map<String, dynamic>.from(previous));
          for (final field in mediaFields) {
            row.remove(field);
          }
          row.addAll(media);
        } else {
          for (final field in ['images', 'videos']) {
            row[field] = _mergeMedia(
                previous[field] is List ? previous[field] as List : [],
                row[field] as List? ?? [],
                field == 'images');
          }
        }
        for (final e in previous.entries) {
          if (e.key == 'shortLinks' ||
              (keepOrder && mediaFields.contains(e.key))) continue;
          if (row[e.key] == null ||
              row[e.key] == '' ||
              (row[e.key] is List && (row[e.key] as List).isEmpty)) {
            row[e.key] = e.value;
          }
        }
      }
      if (previous != null) {
        final before = previous['visibilityObservedAt'],
            after = incomingAudience['visibilityObservedAt'];
        if (before is int && (after is! int || after < before)) {
          for (final key in audienceFields) {
            row[key] = previous[key];
          }
        } else if (incomingAudience['visibilityType'] is int) {
          for (final key in audienceFields) {
            row[key] = incomingAudience[key];
          }
        }
      }
      // Ordinary placement flags remain document-local. Only a verified
      // profile observation can override them across cached placements.
      final previousPinAt = previous?['verifiedPinObservedAt'];
      if (pin is bool &&
          pinObservedAt is int &&
          pinObservedAt >= (previousPinAt is int ? previousPinAt : 0)) {
        row['verifiedPinned'] = pin;
        row['verifiedPinObservedAt'] = pinObservedAt;
      } else if (previousPinAt is int && previous?['verifiedPinned'] is bool) {
        row['verifiedPinned'] = previous!['verifiedPinned'];
        row['verifiedPinObservedAt'] = previousPinAt;
      }
      currentById[id] = row;
      finalRows[id] = row;
    }

    var deletedEdges = false;
    for (final entry in finalRows.entries) {
      final id = entry.key;
      final row = entry.value;
      final newEdges = _references(row);
      final oldEdges = initialEdges[id];
      if (oldEdges != null && oldEdges.difference(newEdges).isNotEmpty) {
        deletedEdges = true;
      }
      batch.insert(
        'posts',
        {'owner': owner, 'id': id, 'body': jsonEncode(row)},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      batch.delete(
        'post_edges',
        where: 'owner=? AND parent=?',
        whereArgs: [owner, id],
      );
      for (final child in newEdges) {
        batch.insert(
          'post_edges',
          {'owner': owner, 'parent': id, 'child': child},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }
    return deletedEdges;
  }

  Future<bool> recordHistoryPost(
    String owner,
    Map<String, dynamic> postSnapshot, {
    int maxEntries = 300,
  }) async {
    final extracted = _extractDocumentPosts(postSnapshot);
    final newRef = extracted.body;
    if (newRef is! Map<String, dynamic>) return false;
    final newId = newRef['__postRef'];
    if (newId is! String || newId.isEmpty) return false;

    final db = await database;
    return db.transaction((tx) async {
      final rows = await tx.query(
        'documents',
        columns: ['body'],
        where: 'owner=? AND key=?',
        whereArgs: [owner, 'history'],
      );
      if (rows.isEmpty) return false;
      final doc = await _decodeRowInBackground(rows.single['body']);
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
      await _mergeAndStagePosts(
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
          'bytes': utf8.encode(encoded).length,
          'accessed': DateTime.now().millisecondsSinceEpoch,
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
      if (removedRefs.isNotEmpty) {
        await _gc(tx);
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
      final extracted = _extractDocumentPosts(value);
      final body = extracted.body;
      final encoded = jsonEncode(body);
      final newRefs = _references(body);
      final Set<String> oldRefs;
      if (transaction == null) {
        final existingRefs = await tx.query(
          'refs',
          columns: ['post'],
          where: 'owner=? AND key=?',
          whereArgs: [owner, key],
        );
        oldRefs = {for (final row in existingRefs) row['post'] as String};
      } else {
        oldRefs = const {};
      }
      final batch = tx.batch();
      final deletedEdges = await _mergeAndStagePosts(
        tx,
        owner,
        extracted.posts,
        authoritative: authoritative,
        batch: batch,
      );
      batch.insert(
          'documents',
          {
            'owner': owner,
            'key': key,
            'body': encoded,
            'bytes': utf8.encode(encoded).length,
            'accessed': DateTime.now().millisecondsSinceEpoch,
            'protected': protect ? 1 : 0,
            'category': category,
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
      for (final id in newRefs) {
        batch.insert('refs', {'owner': owner, 'key': key, 'post': id},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await batch.commit(noResult: true);
      if (transaction == null &&
          (deletedEdges || oldRefs.difference(newRefs).isNotEmpty)) {
        await _gc(tx);
      }
    }

    if (transaction != null) {
      await run(transaction);
    } else {
      await (await database).transaction(run);
    }
  }

  Future<void> writeBatch(
      String owner, Map<String, Map<String, dynamic>?> documents,
      {bool protect = false, String category = 'reading'}) async {
    await (await database).transaction((tx) async {
      final removed = <String>[];
      for (final entry in documents.entries) {
        final value = entry.value;
        if (value == null) {
          removed.add(entry.key);
        } else {
          await write(owner, entry.key, value,
              protect: protect, category: category, transaction: tx);
        }
      }
      // Leave room for the owner parameter under older SQLite variable limits.
      const keysPerDelete = 499;
      for (var offset = 0; offset < removed.length; offset += keysPerDelete) {
        final keys = removed.skip(offset).take(keysPerDelete).toList();
        final placeholders = List.filled(keys.length, '?').join(',');
        await tx.delete('documents',
            where: 'owner=? AND key IN ($placeholders)',
            whereArgs: [owner, ...keys]);
      }
      await _gc(tx);
    });
  }

  Future<Map<String, bool>> patchPins(String owner, Map<String, bool> pins,
      {required int observedAt, bool completeOwnProfile = false}) async {
    final changes = Map<String, bool>.of(pins);
    await (await database).transaction((tx) async {
      if (completeOwnProfile) {
        // Only inspect the small subset previously marked as verified pins.
        // JSON metadata stays compatible with the existing database schema.
        final old = await tx.query('posts',
            columns: ['id', 'body'],
            where: 'owner=? AND body LIKE ?',
            whereArgs: [owner, '%"verifiedPinned":true%']);
        for (final row in old) {
          final body = await _decodeRowInBackground(row['body']);
          if (body != null &&
              body['verifiedPinned'] == true &&
              body['uid'] == owner)
            changes.putIfAbsent(row['id'] as String, () => false);
        }
      }
      for (final entry in changes.entries) {
        final rows = await tx.query('posts',
            columns: ['body'],
            where: 'owner=? AND id=?',
            whereArgs: [owner, entry.key]);
        if (rows.isEmpty) continue;
        final body = await _decodeRowInBackground(rows.single['body']);
        if (body == null) continue;
        final before = body['verifiedPinObservedAt'];
        if (before is int && before > observedAt) continue;
        body['verifiedPinned'] = entry.value;
        body['verifiedPinObservedAt'] = observedAt;
        await tx.update('posts', {'body': jsonEncode(body)},
            where: 'owner=? AND id=?', whereArgs: [owner, entry.key]);
      }
    });
    return changes;
  }

  Future<void> _gc(DatabaseExecutor db) async {
    await db.execute(
        'WITH RECURSIVE reachable(owner,id) AS (SELECT owner,post FROM refs UNION SELECT edges.owner,edges.child FROM post_edges edges JOIN reachable r ON r.owner=edges.owner AND r.id=edges.parent) DELETE FROM posts WHERE NOT EXISTS(SELECT 1 FROM reachable r WHERE r.owner=posts.owner AND r.id=posts.id)');
    await db.execute(
        'DELETE FROM post_edges WHERE NOT EXISTS(SELECT 1 FROM posts WHERE posts.owner=post_edges.owner AND posts.id=post_edges.parent)');
  }

  static Set<String> _references(Object? value) {
    final ids = <String>{};
    void walk(Object? node) {
      if (node is List) {
        for (final child in node) walk(child);
      }
      if (node is! Map) return;
      if (node['__postRef'] case final String id) {
        ids.add(id);
      } else {
        for (final child in node.values) walk(child);
      }
    }

    walk(value);
    return ids;
  }

  static List<Object?> _mergeMedia(List previous, List incoming, bool images) {
    final result = previous
        .whereType<Map<String, dynamic>>()
        .map(Map<String, dynamic>.of)
        .toList();
    for (final raw in incoming) {
      final item = Map<String, dynamic>.from(raw as Map);
      final fields = images
          ? ['full', 'thumbnail', 'viewer']
          : ['object', 'page', 'stream'];
      var match = result.indexWhere((old) => fields.any((field) =>
          item[field] != null &&
          item[field] != '' &&
          item[field] == old[field]));
      if (!images && match < 0 && item['title'] != null) {
        final same =
            result.where((old) => old['title'] == item['title']).toList();
        if (same.length == 1) match = result.indexOf(same.single);
      }
      if (match < 0) {
        result.add(item);
      } else {
        final old = result[match];
        for (final e in item.entries) {
          if (e.value != null && e.value != '') old[e.key] = e.value;
        }
      }
    }
    return result;
  }

  Future<void> remove(String owner, String key) async {
    final db = await database;
    await db.transaction((tx) async {
      await tx.delete('documents',
          where: 'owner=? AND key=?', whereArgs: [owner, key]);
      await _gc(tx);
    });
  }

  Future<void> clear({bool includeProtected = false, String? category}) async {
    final db = await database;
    await db.transaction((tx) async {
      if (includeProtected && category == null) {
        await tx.delete('media_pins');
        await tx.delete('media_aliases');
      }
      await tx.delete('documents',
          where: [
            if (!includeProtected) 'protected=0',
            if (category != null) 'category=?'
          ].join(' AND ').isEmpty
              ? null
              : [
                  if (!includeProtected) 'protected=0',
                  if (category != null) 'category=?'
                ].join(' AND '),
          whereArgs: category == null ? null : [category]);
      await _gc(tx);
    });
  }

  Future<void> clearOwner(String owner, {required String mediaPrefix}) async {
    final db = await database;
    await db.transaction((tx) async {
      await tx.delete('media_pins',
          where: 'substr(path, 1, ?)=?',
          whereArgs: [mediaPrefix.length, mediaPrefix]);
      await tx.delete('media_access',
          where: 'substr(path, 1, ?)=?',
          whereArgs: [mediaPrefix.length, mediaPrefix]);
      await tx.delete('media_aliases', where: 'owner=?', whereArgs: [owner]);
      await tx.delete('documents', where: 'owner=?', whereArgs: [owner]);
      await _gc(tx);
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
    final rows = await db.rawQuery(
        'SELECT category, SUM(bytes) AS bytes FROM documents GROUP BY category');
    final result = {
      for (final row in rows) row['category'] as String: row['bytes'] as int
    };
    final postBytes = Sqflite.firstIntValue(await db
            .rawQuery('SELECT SUM(length(CAST(body AS BLOB))) FROM posts')) ??
        0;
    result['reading'] = (result['reading'] ?? 0) + postBytes;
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
    final db = await database;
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
          .query('media_pins', columns: ['path'], distinct: true))
      .map((r) => r['path'] as String)
      .toSet();
  Future<void> pin(String path, String tag) async =>
      (await database).insert('media_pins', {'path': path, 'tag': tag},
          conflictAlgorithm: ConflictAlgorithm.ignore);
  Future<List<String>> unpin(String tag) async {
    final db = await database;
    return db.transaction((tx) async {
      final paths = (await tx.query('media_pins',
              columns: ['path'], where: 'tag=?', whereArgs: [tag]))
          .map((r) => r['path'] as String)
          .toList();
      await tx.delete('media_pins', where: 'tag=?', whereArgs: [tag]);
      final unused = <String>[];
      for (final path in paths) {
        if ((await tx.query('media_pins',
                where: 'path=?', whereArgs: [path], limit: 1))
            .isEmpty) unused.add(path);
      }
      for (final path in unused) {
        await tx.delete('media_aliases', where: 'path=?', whereArgs: [path]);
      }
      return unused;
    });
  }

  Future<bool> _evictOldest(DatabaseExecutor db) async {
    final rows = await db.query('documents',
        columns: ['owner', 'key'],
        where: 'protected=0',
        orderBy: 'accessed',
        limit: 1);
    if (rows.isEmpty) return false;
    await db.delete('documents',
        where: 'owner=? AND key=?',
        whereArgs: [rows.single['owner'], rows.single['key']]);
    await _gc(db);
    return true;
  }

  Future<bool> evictOldest() async =>
      (await database).transaction(_evictOldest);

  /// Called when the database exceeds [budget]. A reservation must leave
  /// every document intact if protected data makes the request impossible.
  Future<bool> trimDocuments(int budget, {bool requireFit = false}) async {
    final db = await database;
    try {
      final evicted = await db.transaction((tx) async {
        var changed = false;
        while (await _evictOldest(tx)) {
          changed = true;
          // Freed pages remain in the file until VACUUM. Measure pages still
          // in use so we can stop without repeatedly rewriting the database.
          final rows = await tx.rawQuery(
              'SELECT page_size * (page_count - freelist_count) '
              'FROM pragma_page_size, pragma_page_count, pragma_freelist_count');
          if (Sqflite.firstIntValue(rows)! <= budget) return true;
        }
        if (requireFit) throw const _CannotFitDocuments();
        return changed;
      });
      if (evicted) await compact();
      return true;
    } on _CannotFitDocuments {
      return false;
    }
  }

  Future<void> alias(String owner, String key, String path) async {
    await (await database).insert(
        'media_aliases', {'owner': owner, 'key': key, 'path': path},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> aliasPath(String owner, String key) async {
    final rows = await (await database).query('media_aliases',
        columns: ['path'], where: 'owner=? AND key=?', whereArgs: [owner, key]);
    return rows.isEmpty ? null : rows.single['path'] as String;
  }

  Future<void> removeAlias(String owner, String key) async {
    await (await database).delete('media_aliases',
        where: 'owner=? AND key=?', whereArgs: [owner, key]);
  }

  Future<void> close() {
    final existing = _closing;
    if (existing != null) return existing;
    final pending = _opening;
    if (pending == null) return Future.value();
    return _closing = pending.then((db) => db.close()).whenComplete(() {
      _opening = null;
      _closing = null;
    });
  }
}
