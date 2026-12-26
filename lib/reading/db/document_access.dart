import 'package:sqflite/sqflite.dart';

/// One timestamp per key, shared by ordered writes and quota eviction.
class DocumentAccess {
  final _pending = <(String, String), int>{};
  int _last = 0;

  int timestamp() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _last = now > _last ? now : _last + 1;
  }

  void touch(String owner, String key) => _pending[(owner, key)] = timestamp();

  Future<void> flush(DatabaseExecutor db) async {
    if (_pending.isEmpty) return;
    final batch = db.batch();
    for (final e in _pending.entries) {
      batch.update('documents', {'accessed': e.value},
          where: 'owner=? AND key=? AND accessed<?',
          whereArgs: [e.key.$1, e.key.$2, e.value]);
    }
    _pending.clear();
    try {
      await batch.commit(noResult: true);
    } catch (_) {
      // LRU bookkeeping is best-effort and must not break a write or close.
    }
  }
}
