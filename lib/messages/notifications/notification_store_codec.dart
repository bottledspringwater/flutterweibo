import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'package:flutterweibo/messages/notifications/notification_types.dart';

const _busyRetryDelays = [
  Duration(milliseconds: 50),
  Duration(milliseconds: 100),
  Duration(milliseconds: 200),
  Duration(milliseconds: 400),
];

const _notificationChatColumns = [
  'chatId TEXT',
  'isRequest INTEGER NOT NULL DEFAULT 0',
  'senderTitle TEXT',
  'preview TEXT',
];

const _hexDigits = '0123456789abcdef';

class NotificationConfigRow {
  const NotificationConfigRow(this.preferences, this.lease, this.expires);

  final NotificationPreferences preferences;
  final String? lease;
  final int expires;
}

bool isSqliteBusyError(Object error) {
  if (error is! DatabaseException) return false;
  final message = error.toString().toLowerCase();
  return message.contains('database is locked') ||
      message.contains('sqlite_busy');
}

Future<T> runWithBusyRetry<T>(
  Future<T> Function() action, {
  required bool Function() isClosed,
}) async {
  for (var attempt = 0;; attempt++) {
    try {
      return await action();
    } catch (error) {
      if (!isSqliteBusyError(error) ||
          isClosed() ||
          attempt >= _busyRetryDelays.length) {
        rethrow;
      }
      await Future<void>.delayed(_busyRetryDelays[attempt]);
      if (isClosed()) rethrow;
    }
  }
}

String generateNotificationToken(Random random) {
  final codes = Uint8List(32);
  for (var i = 0; i < 16; i++) {
    final byte = random.nextInt(256);
    codes[i * 2] = _hexDigits.codeUnitAt(byte >> 4);
    codes[i * 2 + 1] = _hexDigits.codeUnitAt(byte & 0x0f);
  }
  return String.fromCharCodes(codes);
}

int generateNotificationIdBase(Random random) =>
    8 + random.nextInt(0x0ffffffe) * 8;

Map<String, dynamic> decodeNotificationJsonMap(String raw) {
  final decoded = jsonDecode(raw);
  return decoded is Map<String, dynamic>
      ? decoded
      : Map<String, dynamic>.from(decoded as Map);
}

Future<void> _createChatTables(DatabaseExecutor db) async {
  await db.execute(
      'CREATE TABLE chat_counters(convKey TEXT PRIMARY KEY, count INTEGER NOT NULL)');
  await db.execute(
      'CREATE TABLE chat_notif_ids(convKey TEXT PRIMARY KEY, id INTEGER NOT NULL UNIQUE)');
}

Future<void> _createBackgroundChecksTable(DatabaseExecutor db) => db.execute(
    'CREATE TABLE background_checks(id TEXT PRIMARY KEY,epoch TEXT NOT NULL,startedAtMs INTEGER NOT NULL,json TEXT NOT NULL)');

Future<Database> openNotificationDatabase(String? path, Random random) async {
  final dbPath = path ??
      '${(await getApplicationSupportDirectory()).path}/notifications-v1/state.db';
  await Directory(File(dbPath).parent.path).create(recursive: true);
  return openDatabase(
    dbPath,
    version: 5,
    singleInstance: false,
    onConfigure: (db) async {
      await db.execute('PRAGMA busy_timeout=150');
      try {
        await db.rawQuery('PRAGMA journal_mode=WAL');
      } catch (_) {}
      try {
        await db.execute('PRAGMA synchronous=NORMAL');
      } catch (_) {}
    },
    onUpgrade: (db, old, _) async {
      if (old < 5) {
        for (final column in _notificationChatColumns) {
          await db.execute('ALTER TABLE outbox ADD COLUMN $column');
        }
        await _createChatTables(db);
      }
      if (old < 4) await _createBackgroundChecksTable(db);
      if (old < 3) {
        await db.execute('CREATE TABLE retired(id INTEGER PRIMARY KEY)');
      }
      if (old < 2) {
        await db.execute(
            'CREATE TABLE tap_receipts(epoch TEXT,kind TEXT,version INTEGER,atMs INTEGER,PRIMARY KEY(epoch,kind,version))');
      }
    },
    onCreate: (db, _) async {
      await _createBackgroundChecksTable(db);
      await db.execute('CREATE TABLE retired(id INTEGER PRIMARY KEY)');
      await db.execute(
          'CREATE TABLE config(id INTEGER PRIMARY KEY,json TEXT NOT NULL,lease TEXT,expires INTEGER NOT NULL DEFAULT 0)');
      await db.execute(
          'CREATE TABLE counters(kind TEXT PRIMARY KEY,count INTEGER NOT NULL)');
      await db.execute(
          'CREATE TABLE outbox(id INTEGER PRIMARY KEY,epoch TEXT NOT NULL,kind TEXT NOT NULL,count INTEGER NOT NULL,version INTEGER NOT NULL,${_notificationChatColumns.join(',')})');
      await _createChatTables(db);
      await db.execute(
          'CREATE TABLE tap_receipts(epoch TEXT,kind TEXT,version INTEGER,atMs INTEGER,PRIMARY KEY(epoch,kind,version))');
      await db.insert('config', {
        'id': 1,
        'json': jsonEncode(NotificationPreferences(
                epoch: generateNotificationToken(random),
                idBase: generateNotificationIdBase(random))
            .toJson()),
      });
    },
  );
}

Future<void> retireChatNotificationIds(DatabaseExecutor db) async {
  final batch = db.batch();
  batch.rawInsert(
      'INSERT OR IGNORE INTO retired(id) SELECT id FROM chat_notif_ids');
  batch.delete('chat_notif_ids');
  await batch.commit(noResult: true);
}

Future<void> retireNotificationIds(DatabaseExecutor tx, List<int> ids) async {
  if (ids.isEmpty) return;
  final batch = tx.batch();
  for (final id in ids) {
    batch.insert('retired', {'id': id},
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }
  await batch.commit(noResult: true);
}

final _recoveryRandom = Random.secure();

Future<NotificationPreferences> _recoverPreferences(
  DatabaseExecutor db,
  Object? rawJson, {
  bool clearLease = false,
}) async {
  try {
    return NotificationPreferences.fromJson(
        decodeNotificationJsonMap(rawJson as String));
  } on FormatException {
    // Fall through to a clean default below.
  } on TypeError {
    // Wrong-typed column or JSON shape.
  }
  final fallback = NotificationPreferences(
    epoch: generateNotificationToken(_recoveryRandom),
    idBase: generateNotificationIdBase(_recoveryRandom),
  );
  try {
    await db.update(
      'config',
      {
        'json': jsonEncode(fallback.toJson()),
        if (clearLease) ...{'lease': null, 'expires': 0},
      },
      where: 'id=1',
    );
  } catch (_) {
    // Best effort: the handle may be read-only.
  }
  return fallback;
}

Future<NotificationConfigRow> readNotificationConfigRow(
    DatabaseExecutor db) async {
  final row = (await db.query(
    'config',
    columns: const ['json', 'lease', 'expires'],
    where: 'id=1',
  ))
      .single;
  final rawExpires = row['expires'];
  var valid = true;
  try {
    NotificationPreferences.fromJson(
        decodeNotificationJsonMap(row['json'] as String));
  } on FormatException {
    valid = false;
  } on TypeError {
    valid = false;
  }
  final prefs =
      await _recoverPreferences(db, row['json'], clearLease: !valid);
  return NotificationConfigRow(
    prefs,
    valid && row['lease'] is String ? row['lease'] as String : null,
    valid && rawExpires is int ? rawExpires : 0,
  );
}

Future<NotificationPreferences> readNotificationPreferences(
    DatabaseExecutor db) async {
  final row = (await db.query(
    'config',
    columns: const ['json'],
    where: 'id=1',
  ))
      .single;
  return _recoverPreferences(db, row['json']);
}

Future<void> writeNotificationPreferences(
  DatabaseExecutor db,
  NotificationPreferences value, {
  bool invalidate = false,
}) async {
  final next = invalidate ? value.copy(clearInboxPoll: true) : value;
  if (!invalidate) {
    await db.update(
      'config',
      {'json': jsonEncode(next.toJson())},
      where: 'id=1',
    );
    return;
  }
  final batch = db.batch();
  batch.update(
    'config',
    {
      'json': jsonEncode(next.toJson()),
      'lease': null,
      'expires': 0,
    },
    where: 'id=1',
  );
  batch.delete('counters');
  batch.delete('chat_counters');
  batch.rawInsert(
      'INSERT OR IGNORE INTO retired(id) SELECT id FROM chat_notif_ids');
  batch.delete('chat_notif_ids');
  batch.delete('outbox');
  batch.delete('tap_receipts');
  await batch.commit(noResult: true);
}

bool isNotificationLeaseActive(
  NotificationConfigRow row,
  NotificationLease lease,
  DateTime now, {
  NotificationKind? kind,
  bool background = false,
}) {
  final prefs = row.preferences;
  final nowMs = now.millisecondsSinceEpoch;
  return prefs.enabled &&
      (!background ||
          (prefs.hideDetails == lease.preferences.hideDetails &&
              prefs.foregroundUntil <= nowMs)) &&
      prefs.epoch == lease.preferences.epoch &&
      row.lease == lease.token &&
      row.expires > nowMs &&
      prefs.identity?.uid == lease.preferences.identity?.uid &&
      prefs.identity?.fingerprint == lease.preferences.identity?.fingerprint &&
      (kind == null || prefs.kinds.contains(kind));
}
