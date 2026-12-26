import 'package:sqflite/sqflite.dart';

import 'document_codec.dart';

Future<Database> openOfflineDatabase(String path) =>
    openDatabase(path, version: 7, singleInstance: false,
        onConfigure: (db) async {
      await db.execute('PRAGMA foreign_keys=ON');
      // REPLACE must debit the discarded row as well as credit its successor.
      await db.execute('PRAGMA recursive_triggers=ON');
      await db.execute('PRAGMA busy_timeout=1000');
      try {
        await db.rawQuery('PRAGMA journal_mode=WAL');
      } catch (_) {}
      try {
        await db.execute('PRAGMA synchronous=NORMAL');
      } catch (_) {}
    }, onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE documents(owner TEXT, key TEXT, body TEXT NOT NULL, bytes INTEGER NOT NULL, accessed INTEGER NOT NULL, protected INTEGER NOT NULL DEFAULT 0, category TEXT NOT NULL, PRIMARY KEY(owner,key))');
      await db.execute(
          'CREATE TABLE posts(owner TEXT, id TEXT, body TEXT NOT NULL, bytes INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(owner,id))');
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
      await _createUsage(db);
    }, onUpgrade: (db, old, _) async {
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
          final rows = await db.query('posts',
              columns: const ['rowid', 'owner', 'id', 'body'],
              limit: 100,
              offset: offset);
          if (rows.isEmpty) break;
          final bodies = await decodeRows({
            for (final row in rows) '${row['rowid']}': row['body'] as String,
          });
          final batch = db.batch();
          for (final row in rows)
            for (final child in references(bodies['${row['rowid']}'])) {
              batch.insert('post_edges',
                  {'owner': row['owner'], 'parent': row['id'], 'child': child},
                  conflictAlgorithm: ConflictAlgorithm.ignore);
            }
          await batch.apply(noResult: true);
          offset += rows.length;
        }
      }
      if (old < 5) await _createMediaAccess(db);
      if (old < 6) await _createRefsIndex(db);
      if (old < 7) {
        await db.execute(
            'ALTER TABLE posts ADD COLUMN bytes INTEGER NOT NULL DEFAULT 0');
        await db.execute('UPDATE posts SET bytes=length(CAST(body AS BLOB))');
        await _createUsage(db);
      }
    });

Future<void> _createMediaAccess(DatabaseExecutor db) => db.execute(
    'CREATE TABLE IF NOT EXISTS media_access(path TEXT PRIMARY KEY, last_accessed INTEGER NOT NULL)');

Future<void> _createRefsIndex(DatabaseExecutor db) => db.execute(
    'CREATE INDEX IF NOT EXISTS idx_refs_owner_post ON refs(owner, post)');

/// Persistent counters are shared by connections and rolled back with their
/// writes. Only the upgrade needs to scan the pre-existing bodies.
Future<void> _createUsage(DatabaseExecutor db) async {
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_pins_tag ON media_pins(tag,path)');
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_alias_path ON media_aliases(path)');
  await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_documents_lru ON documents(protected,accessed)');
  await db.execute(
      'CREATE TABLE usage_totals(category TEXT PRIMARY KEY, bytes INTEGER NOT NULL)');
  await db.execute("""
    INSERT INTO usage_totals
    SELECT category, SUM(bytes) FROM (
      SELECT category, bytes FROM documents
      UNION ALL SELECT 'reading', bytes FROM posts
    ) GROUP BY category
  """);
  for (final table in const ['posts', 'documents']) {
    final oldCategory = table == 'posts' ? "'reading'" : 'OLD.category';
    final newCategory = table == 'posts' ? "'reading'" : 'NEW.category';
    final debit =
        'UPDATE usage_totals SET bytes=bytes-OLD.bytes WHERE category=$oldCategory;';
    // An outer INSERT OR REPLACE can override a trigger's OR IGNORE.
    final credit = """
      INSERT INTO usage_totals(category,bytes) SELECT $newCategory,0
      WHERE NOT EXISTS (SELECT 1 FROM usage_totals WHERE category=$newCategory);
      UPDATE usage_totals SET bytes=bytes+NEW.bytes WHERE category=$newCategory;
    """;
    final fields = table == 'posts' ? 'bytes' : 'bytes,category';
    await db.execute(
        'CREATE TRIGGER ${table}_add AFTER INSERT ON $table BEGIN $credit END');
    await db.execute(
        'CREATE TRIGGER ${table}_remove AFTER DELETE ON $table BEGIN $debit END');
    await db.execute(
        'CREATE TRIGGER ${table}_change AFTER UPDATE OF $fields ON $table BEGIN $debit $credit END');
  }
}
