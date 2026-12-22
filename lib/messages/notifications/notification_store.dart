import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'notification_types.dart';
import 'background_check_record.dart';

class _StoppedObservation implements Exception {
  const _StoppedObservation();
}

/// Deliberately separate from disposable reading caches and shared across isolates.
class NotificationStore {
  NotificationStore({String? path, DateTime Function()? now})
      : _path = path,
        _now = now ?? DateTime.now;
  final String? _path;
  final DateTime Function() _now;
  Future<Database>? _opening;
  bool _closed = false;
  static final _random = Random.secure();
  static String _token() => List.generate(
      16, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  static int _base() => 8 + _random.nextInt(0x0ffffffe) * 8;
  static const _busyRetryDelays = [
    Duration(milliseconds: 50),
    Duration(milliseconds: 100),
    Duration(milliseconds: 200),
    Duration(milliseconds: 400),
  ];

  static bool _isLockedError(Object error) {
    if (error is! DatabaseException) return false;
    final message = error.toString().toLowerCase();
    return message.contains('database is locked') ||
        message.contains('sqlite_busy');
  }

  Future<T> _withBusyRetry<T>(Future<T> Function() action) async {
    for (var attempt = 0;; attempt++) {
      try {
        return await action();
      } catch (error) {
        if (!_isLockedError(error) ||
            _closed ||
            attempt >= _busyRetryDelays.length) {
          rethrow;
        }
        await Future<void>.delayed(_busyRetryDelays[attempt]);
        if (_closed) rethrow;
      }
    }
  }

  Future<Database> get _db {
    if (_closed) throw StateError('Notification store is closed');
    return _opening ??= _withBusyRetry(_openOnce).catchError((Object error) {
      _opening = null;
      throw error;
    });
  }

  Future<Database> _openOnce() async {
    final path = _path ??
        '${(await getApplicationSupportDirectory()).path}/notifications-v1/state.db';
    await Directory(File(path).parent.path).create(recursive: true);
    return openDatabase(path, version: 4, singleInstance: false,
        onConfigure: (db) async {
      await db.execute('PRAGMA busy_timeout=150');
      try {
        await db.rawQuery('PRAGMA journal_mode=WAL');
      } catch (_) {}
      try {
        await db.execute('PRAGMA synchronous=NORMAL');
      } catch (_) {}
    }, onUpgrade: (db, old, _) async {
      if (old < 4) await _createBackgroundChecks(db);
      if (old < 3)
        await db.execute('CREATE TABLE retired(id INTEGER PRIMARY KEY)');
      if (old < 2)
        await db.execute(
            'CREATE TABLE tap_receipts(epoch TEXT,kind TEXT,version INTEGER,atMs INTEGER,PRIMARY KEY(epoch,kind,version))');
    }, onCreate: (db, _) async {
      await _createBackgroundChecks(db);
      await db.execute('CREATE TABLE retired(id INTEGER PRIMARY KEY)');
      await db.execute(
          'CREATE TABLE config(id INTEGER PRIMARY KEY,json TEXT NOT NULL,lease TEXT,expires INTEGER NOT NULL DEFAULT 0)');
      await db.execute(
          'CREATE TABLE counters(kind TEXT PRIMARY KEY,count INTEGER NOT NULL)');
      await db.execute(
          'CREATE TABLE outbox(id INTEGER PRIMARY KEY,epoch TEXT NOT NULL,kind TEXT NOT NULL,count INTEGER NOT NULL,version INTEGER NOT NULL)');
      await db.execute(
          'CREATE TABLE tap_receipts(epoch TEXT,kind TEXT,version INTEGER,atMs INTEGER,PRIMARY KEY(epoch,kind,version))');
      await db.insert('config', {
        'id': 1,
        'json': jsonEncode(
            NotificationPreferences(epoch: _token(), idBase: _base()).toJson())
      });
    });
  }

  static Future<void> _createBackgroundChecks(DatabaseExecutor db) => db.execute(
      'CREATE TABLE background_checks(id TEXT PRIMARY KEY,epoch TEXT NOT NULL,startedAtMs INTEGER NOT NULL,json TEXT NOT NULL)');

  Future<void> _pruneBackgroundChecks(DatabaseExecutor db) async {
    await db.delete('background_checks',
        where: 'startedAtMs < ? OR startedAtMs > ?',
        whereArgs: [
          _now().subtract(const Duration(days: 7)).millisecondsSinceEpoch,
          _now().add(const Duration(minutes: 5)).millisecondsSinceEpoch
        ]);
    await db.execute(
        'DELETE FROM background_checks WHERE id NOT IN (SELECT id FROM background_checks ORDER BY startedAtMs DESC,rowid DESC LIMIT 32)');
  }

  Future<BackgroundCheckHandle> beginBackgroundCheck(
          {String version = 'unknown',
          String build = 'unknown',
          int? startedAtMs}) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await _read(tx);
            final id = _token();
            final record = BackgroundCheckRecord(
                id: id,
                startedAtMs: startedAtMs ?? _now().millisecondsSinceEpoch,
                version: BackgroundCheckRecord.safeVersion(version),
                build: BackgroundCheckRecord.safeBuild(build));
            await tx.insert('background_checks', {
              'id': id,
              'epoch': prefs.epoch,
              'startedAtMs': record.startedAtMs,
              'json': jsonEncode(record.toJson())
            });
            await _pruneBackgroundChecks(tx);
            return BackgroundCheckHandle(id, prefs.epoch);
          }));

  Future<void> updateBackgroundCheck(
          BackgroundCheckHandle handle, BackgroundCheckProgress progress) =>
      _writeBackgroundCheck(handle, progress);

  Future<void> finishBackgroundCheck(
          BackgroundCheckHandle handle,
          BackgroundCheckState state,
          BackgroundCheckReason reason,
          BackgroundCheckProgress progress) =>
      _writeBackgroundCheck(handle, progress, state: state, reason: reason);

  Future<void> _writeBackgroundCheck(
      BackgroundCheckHandle handle, BackgroundCheckProgress progress,
      {BackgroundCheckState? state, BackgroundCheckReason? reason}) async {
    await _withBusyRetry(() async => (await _db).transaction((tx) async {
          final rows = await tx.query('background_checks',
              where: 'id=? AND epoch=?', whereArgs: [handle.id, handle.epoch]);
          if (rows.isEmpty) return;
          final old = BackgroundCheckRecord.fromJson(
              jsonDecode(rows.single['json'] as String));
          if (old == null ||
              old.state != BackgroundCheckState.running ||
              old.finishedAtMs != null) return;
          final merged = old.progress.merge(progress);
          final next = BackgroundCheckRecord(
              id: old.id,
              startedAtMs: old.startedAtMs,
              finishedAtMs: state == null
                  ? null
                  : max(old.startedAtMs, _now().millisecondsSinceEpoch),
              state: state ?? old.state,
              reason: reason ?? old.reason,
              readSucceeded: merged.readSucceeded,
              persisted: merged.persisted,
              notificationsSubmitted: merged.notificationsSubmitted,
              notificationFailures: merged.notificationFailures,
              version: old.version,
              build: old.build);
          await tx.update(
              'background_checks', {'json': jsonEncode(next.toJson())},
              where: 'id=? AND epoch=?', whereArgs: [handle.id, handle.epoch]);
        }));
  }

  Future<List<BackgroundCheckRecord>> backgroundChecks() async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            await _pruneBackgroundChecks(tx);
            final epoch = (await _read(tx)).epoch;
            final rows = await tx.query('background_checks',
                where: 'epoch=?',
                whereArgs: [epoch],
                orderBy: 'startedAtMs DESC,rowid DESC',
                limit: 32);
            final result = <BackgroundCheckRecord>[];
            for (final row in rows) {
              try {
                final record = BackgroundCheckRecord.fromJson(
                    jsonDecode(row['json'] as String));
                if (record != null) result.add(record);
              } catch (_) {
                /* A malformed diagnostic row must not hide valid history. */
              }
            }
            return List.unmodifiable(result);
          }));

  Future<NotificationPreferences> _read(DatabaseExecutor db) async =>
      NotificationPreferences.fromJson(Map<String, dynamic>.from(jsonDecode(
          (await db.query('config', where: 'id=1')).single['json']
              as String) as Map));
  Future<NotificationPreferences> read() async =>
      _withBusyRetry(() async => _read(await _db));
  Future<void> _write(DatabaseExecutor db, NotificationPreferences value,
      {bool invalidate = false}) async {
    await db.update(
        'config',
        {
          'json': jsonEncode(value.toJson()),
          if (invalidate) 'lease': null,
          if (invalidate) 'expires': 0
        },
        where: 'id=1');
    if (invalidate) {
      await db.delete('counters');
      await db.delete('outbox');
      await db.delete('tap_receipts');
    }
  }

  Future<List<int>> bind(NotificationIdentity? identity) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final old = await _read(tx);
            final oldIdentity = old.identity;
            if (oldIdentity == null && identity == null) return <int>[];
            if (oldIdentity != null &&
                identity != null &&
                oldIdentity.uid == identity.uid) {
              if (oldIdentity.fingerprint != identity.fingerprint ||
                  oldIdentity.userAgent != identity.userAgent) {
                await _write(tx, old.copy(identity: identity));
              }
              return <int>[];
            }
            await _retire(tx, old.ids);
            await _write(
                tx,
                old.copy(
                    epoch: _token(),
                    idBase: _base(),
                    identity: identity,
                    clearIdentity: identity == null),
                invalidate: true);
            return old.ids;
          }));

  Future<bool> hasBaseline() => _withBusyRetry(() async =>
      (await (await _db).query('counters', columns: ['kind'], limit: 1))
          .isNotEmpty);

  Future<List<int>> setEnabled(bool enabled) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final old = await _read(tx);
            if (old.enabled == enabled) return <int>[];
            await _retire(tx, old.ids);
            await _write(tx,
                old.copy(enabled: enabled, epoch: _token(), idBase: _base()),
                invalidate: true);
            return old.ids;
          }));
  Future<List<int>> setCategories(Set<NotificationKind> kinds) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final old = await _read(tx);
            if (old.kinds.length == kinds.length &&
                old.kinds.containsAll(kinds)) return <int>[];
            await _retire(tx, old.ids);
            // A settings generation retires every in-flight payload atomically.
            await _write(
                tx,
                old.copy(
                    kinds: Set.unmodifiable(kinds),
                    epoch: _token(),
                    idBase: _base()),
                invalidate: true);
            return old.ids;
          }));
  Future<void> _retire(DatabaseExecutor tx, List<int> ids) async {
    for (final id in ids) {
      await tx.insert('retired', {'id': id},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  Future<List<int>> pendingCancellations() async => _withBusyRetry(() async =>
      [for (final row in await (await _db).query('retired')) row['id'] as int]);
  Future<void> cancelled(int id) async {
    await _withBusyRetry(() async =>
        (await _db).delete('retired', where: 'id=?', whereArgs: [id]));
  }

  Future<void> setWifiOnly(bool value) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            await _write(tx, (await _read(tx)).copy(wifiOnly: value));
          }));

  Future<void> setKeepAlive(bool value) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            await _write(tx, (await _read(tx)).copy(keepAlive: value));
          }));

  Future<void> setQuietHours(bool value) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            await _write(tx, (await _read(tx)).copy(quietHours: value));
          }));

  /// Foreground presence window. The runtime refreshes it every
  /// [foregroundRefreshInterval], so SQLite writes stay rare while background
  /// workers still yield for the whole time the app is visible.
  static const foregroundWindow = Duration(minutes: 5);
  static const foregroundRefreshInterval = Duration(minutes: 2);
  Future<void> foreground(bool active) => foregroundWithGrace(active);

  Future<void> foregroundWithGrace(bool active,
          {Duration grace = Duration.zero}) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final until = active
                ? _now().add(foregroundWindow).millisecondsSinceEpoch
                : grace > Duration.zero
                    ? _now().add(grace).millisecondsSinceEpoch
                    : 0;
            await _write(tx, (await _read(tx)).copy(foregroundUntil: until));
          }));
  Future<void> setLanguage(String value) async {
    if (!const ['system', 'zh', 'en'].contains(value)) return;
    await _withBusyRetry(() async => (await _db).transaction((tx) async {
          await _write(tx, (await _read(tx)).copy(language: value));
        }));
  }

  Future<NotificationLease?> acquire({
    NotificationPreferences? supersede,
    bool Function()? isActive,
  }) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await _read(tx);
            if (!prefs.enabled ||
                prefs.identity == null ||
                isActive?.call() == false) return null;
            if (supersede != null &&
                (prefs.epoch != supersede.epoch ||
                    prefs.identity?.uid != supersede.identity?.uid ||
                    prefs.identity?.fingerprint !=
                        supersede.identity?.fingerprint)) {
              return null;
            }
            final row = (await tx.query('config', where: 'id=1')).single;
            if (supersede == null &&
                (row['expires'] as int) > _now().millisecondsSinceEpoch) {
              return null;
            }
            final token = _token();
            await tx.update(
                'config',
                {
                  'lease': token,
                  'expires': _now()
                      .add(const Duration(seconds: 90))
                      .millisecondsSinceEpoch
                },
                where: 'id=1');
            return NotificationLease(token, prefs);
          }));
  Future<bool> _active(DatabaseExecutor tx, NotificationLease lease,
      {NotificationKind? kind, bool background = false}) async {
    final prefs = await _read(tx);
    final row =
        (await tx.query('config', columns: ['lease', 'expires'], where: 'id=1'))
            .single;
    return prefs.enabled &&
        (!background ||
            prefs.foregroundUntil <= _now().millisecondsSinceEpoch) &&
        prefs.epoch == lease.preferences.epoch &&
        row['lease'] == lease.token &&
        (row['expires'] as int) > _now().millisecondsSinceEpoch &&
        prefs.identity?.uid == lease.preferences.identity?.uid &&
        prefs.identity?.fingerprint ==
            lease.preferences.identity?.fingerprint &&
        (kind == null || prefs.kinds.contains(kind));
  }

  Future<bool> active(NotificationLease lease,
          {NotificationKind? kind, bool background = false}) async =>
      _withBusyRetry(() async =>
          _active(await _db, lease, kind: kind, background: background));
  Future<bool> observe(
      NotificationLease lease, Map<NotificationKind, int?> counts,
      {required bool notify, bool Function()? isActive}) async {
    void check() {
      if (isActive?.call() == false) throw const _StoppedObservation();
    }

    try {
      check();
      return await _withBusyRetry(() async =>
          (await _db).transaction((tx) async {
            if (!await _active(tx, lease)) return false;
            check();
            var written = false;
            final prefs = await _read(tx);
            notify = notify &&
                prefs.foregroundUntil <= _now().millisecondsSinceEpoch;
            if (!notify) await tx.delete('outbox');
            for (final e in counts.entries) {
              final count = e.value;
              if (count == null || count < 0 || !prefs.kinds.contains(e.key)) {
                continue;
              }
              final old = await tx
                  .query('counters', where: 'kind=?', whereArgs: [e.key.name]);
              final before = old.firstOrNull?['count'] as int?;
              await tx.insert('counters', {'kind': e.key.name, 'count': count},
                  conflictAlgorithm: ConflictAlgorithm.replace);
              written = true;
              final id = prefs.idBase + e.key.index;
              if (count == 0 || (before != null && count < before)) {
                await tx.delete('outbox', where: 'id=?', whereArgs: [id]);
              }
              if (notify && before != null && count > before) {
                await tx.insert(
                    'outbox',
                    {
                      'id': id,
                      'epoch': prefs.epoch,
                      'kind': e.key.name,
                      'count': count,
                      'version': _random.nextInt(0x7ffffffe) + 1
                    },
                    conflictAlgorithm: ConflictAlgorithm.replace);
              }
            }
            check();
            return written;
          }));
    } on _StoppedObservation {
      return false;
    }
  }

  Future<List<NotificationNotice>> pending(NotificationLease lease) async =>
      _withBusyRetry(() async {
        final db = await _db;
        if (!await _active(db, lease)) return [];
        final rows = await db.query('outbox',
            where: 'epoch=?', whereArgs: [lease.preferences.epoch]);
        return [
          for (final row in rows)
            NotificationNotice(
                epoch: row['epoch'] as String,
                kind: NotificationKind.values.byName(row['kind'] as String),
                id: row['id'] as int,
                count: row['count'] as int,
                version: row['version'] as int)
        ];
      });

  Future<void> acknowledge(NotificationNotice notice) async {
    await _withBusyRetry(() async => (await _db).delete('outbox',
        where: 'id=? AND epoch=? AND version=?',
        whereArgs: [notice.id, notice.epoch, notice.version]));
  }

  Future<void> release(NotificationLease lease) async {
    await _withBusyRetry(() async => (await _db).update(
        'config', {'lease': null, 'expires': 0},
        where: 'id=1 AND lease=?', whereArgs: [lease.token]));
  }

  Future<bool> accepts(NotificationTap tap) async {
    final prefs = await read();
    return prefs.enabled &&
        prefs.identity != null &&
        prefs.epoch == tap.epoch &&
        prefs.kinds.contains(tap.kind);
  }

  Future<bool> takeTap(NotificationTap tap) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await _read(tx);
            if (!prefs.enabled ||
                prefs.identity == null ||
                prefs.epoch != tap.epoch ||
                !prefs.kinds.contains(tap.kind) ||
                tap.version <= 0) return false;
            if ((await tx.query('tap_receipts',
                    where: 'epoch=? AND kind=? AND version=?',
                    whereArgs: [tap.epoch, tap.kind.name, tap.version]))
                .isNotEmpty) return false;
            await tx.insert('tap_receipts', {
              'epoch': tap.epoch,
              'kind': tap.kind.name,
              'version': tap.version,
              'atMs': _now().millisecondsSinceEpoch
            });
            await tx.execute(
                'DELETE FROM tap_receipts WHERE rowid NOT IN (SELECT rowid FROM tap_receipts ORDER BY atMs DESC,rowid DESC LIMIT 128)');
            return true;
          }));
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await (await _opening)?.close();
  }
}
