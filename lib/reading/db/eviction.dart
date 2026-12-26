import 'package:sqflite/sqflite.dart';

/// Materialize once so every deletion probes a primary key, including cycles.
Future<void> collectGarbage(DatabaseExecutor tx, String owner) async {
  final batch = tx.batch();
  batch.execute(
      'CREATE TEMP TABLE IF NOT EXISTS reachable_posts(id TEXT PRIMARY KEY)');
  batch.delete('reachable_posts');
  batch.execute("""
    WITH RECURSIVE live(id) AS (
      SELECT post FROM refs WHERE owner=?
      UNION
      SELECT e.child FROM live JOIN post_edges e ON e.parent=live.id
      WHERE e.owner=?
    )
    INSERT INTO reachable_posts SELECT id FROM live
  """, [owner, owner]);
  batch.delete('posts',
      where: 'owner=? AND id NOT IN (SELECT id FROM reachable_posts)',
      whereArgs: [owner]);
  batch.delete('post_edges',
      where: 'owner=? AND parent NOT IN (SELECT id FROM reachable_posts)',
      whereArgs: [owner]);
  batch.delete('reachable_posts');
  await batch.commit(noResult: true);
}

Future<bool> deleteDocuments(
    DatabaseExecutor tx, String owner, List<String> keys) async {
  var lostRefs = false;
  for (var offset = 0; offset < keys.length; offset += 499) {
    final chunk = keys.skip(offset).take(499).toList();
    final where =
        "owner=? AND key IN (${List.filled(chunk.length, '?').join(',')})";
    final args = [owner, ...chunk];
    if (!lostRefs) {
      lostRefs = (await tx.query('refs',
              columns: const ['post'], where: where, whereArgs: args, limit: 1))
          .isNotEmpty;
    }
    await tx.delete('documents', where: where, whereArgs: args);
  }
  return lostRefs;
}

class CannotFitDocuments implements Exception {
  const CannotFitDocuments();
}

Future<int> _liveBytes(DatabaseExecutor tx) async => Sqflite.firstIntValue(
    await tx.rawQuery('SELECT page_size * (page_count - freelist_count) '
        'FROM pragma_page_size, pragma_page_count, pragma_freelist_count'))!;

/// Give each post the rank of its *last* surviving root. A protected root
/// ranks after every victim. The indexed result serves both as the byte
/// estimate and as the GC mark set, even if page rounding needs a correction.
Future<void> _rankDocuments(DatabaseExecutor tx) async {
  final batch = tx.batch();
  batch.execute('CREATE TEMP TABLE IF NOT EXISTS eviction_order('
      'rank INTEGER PRIMARY KEY, owner TEXT, key TEXT, UNIQUE(owner,key))');
  batch.execute('CREATE TEMP TABLE IF NOT EXISTS last_root('
      'owner TEXT, id TEXT, rank INTEGER, PRIMARY KEY(owner,id))');
  batch.execute('CREATE INDEX IF NOT EXISTS temp.by_rank ON last_root(rank)');
  batch.delete('eviction_order');
  batch.delete('last_root');
  batch.execute('INSERT INTO eviction_order(owner,key) SELECT owner,key '
      'FROM documents ORDER BY protected,accessed,rowid');
  batch.execute("""
    WITH RECURSIVE roots(owner,id,rank) AS (
      SELECT r.owner,r.post,d.rank FROM refs r JOIN eviction_order d
        ON d.owner=r.owner AND d.key=r.key
      UNION
      SELECT e.owner,e.child,r.rank FROM roots r JOIN post_edges e
        ON e.owner=r.owner AND e.parent=r.id
    )
    INSERT INTO last_root SELECT owner,id,MAX(rank) FROM roots GROUP BY owner,id
  """);
  await batch.commit(noResult: true);
}

Future<bool> evictToBudget(
    DatabaseExecutor tx, int budget, bool requireFit) async {
  var excess = await _liveBytes(tx) - budget;
  if (excess <= 0) return false;
  await _rankDocuments(tx);
  final rows = await tx.rawQuery("""
    SELECT d.rowid AS victim, o.rank, d.bytes + COALESCE((
      SELECT SUM(p.bytes) FROM last_root l JOIN posts p
        ON p.owner=l.owner AND p.id=l.id WHERE l.rank=o.rank
    ),0) AS cost
    FROM eviction_order o JOIN documents d ON d.owner=o.owner AND d.key=o.key
    WHERE d.protected=0 ORDER BY o.rank
  """);
  var end = 0;
  while (excess > 0 && end < rows.length) {
    final start = end;
    do {
      excess -= rows[end++]['cost'] as int;
    } while (excess > 0 && end < rows.length);
    final batch = tx.batch();
    for (var offset = start; offset < end; offset += 499) {
      final chunk =
          rows.getRange(offset, offset + 499 < end ? offset + 499 : end);
      batch.delete('documents',
          where: "rowid IN (${List.filled(chunk.length, '?').join(',')})",
          whereArgs: [for (final row in chunk) row['victim']]);
    }
    final low = rows[start]['rank'], high = rows[end - 1]['rank'];
    // Only posts losing their last root in this range can become garbage.
    for (final (table, column) in const [
      ('post_edges', 'parent'),
      ('posts', 'id')
    ]) {
      batch.execute(
          'DELETE FROM $table WHERE (owner,$column) IN '
          '(SELECT owner,id FROM last_root WHERE rank BETWEEN ? AND ?)',
          [low, high]);
    }
    await batch.commit(noResult: true);
    excess = await _liveBytes(tx) - budget;
  }
  if (excess > 0 && requireFit) throw const CannotFitDocuments();
  await tx.delete('last_root');
  await tx.delete('eviction_order');
  return end > 0;
}
