import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'package:flutterweibo/messages/notifications/background_check_record.dart';
import 'package:flutterweibo/messages/notifications/notification_store_codec.dart';

Future<void> pruneBackgroundChecks(DatabaseExecutor db, DateTime now) async {
  final batch = db.batch();
  batch.delete(
    'background_checks',
    where: 'startedAtMs < ? OR startedAtMs > ?',
    whereArgs: [
      now.subtract(const Duration(days: 7)).millisecondsSinceEpoch,
      now.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
    ],
  );
  batch.rawDelete(
    'DELETE FROM background_checks WHERE id NOT IN (SELECT id FROM background_checks ORDER BY startedAtMs DESC,rowid DESC LIMIT 32)',
  );
  await batch.commit(noResult: true);
}

Future<BackgroundCheckHandle> beginBackgroundCheckEntry(
  DatabaseExecutor tx,
  DateTime now,
  Random random, {
  required String version,
  required String build,
  int? startedAtMs,
}) async {
  final prefs = await readNotificationPreferences(tx);
  final id = generateNotificationToken(random);
  final record = BackgroundCheckRecord(
    id: id,
    startedAtMs: startedAtMs ?? now.millisecondsSinceEpoch,
    version: BackgroundCheckRecord.safeVersion(version),
    build: BackgroundCheckRecord.safeBuild(build),
  );
  await tx.insert('background_checks', {
    'id': id,
    'epoch': prefs.epoch,
    'startedAtMs': record.startedAtMs,
    'json': jsonEncode(record.toJson()),
  });
  await pruneBackgroundChecks(tx, now);
  return BackgroundCheckHandle(id, prefs.epoch);
}

Future<void> writeBackgroundCheckEntry(
  DatabaseExecutor tx,
  DateTime now,
  BackgroundCheckHandle handle,
  BackgroundCheckProgress progress, {
  BackgroundCheckState? state,
  BackgroundCheckReason? reason,
}) async {
  final rows = await tx.query(
    'background_checks',
    columns: const ['json'],
    where: 'id=? AND epoch=?',
    whereArgs: [handle.id, handle.epoch],
  );
  if (rows.isEmpty) return;
  final old =
      BackgroundCheckRecord.fromJson(jsonDecode(rows.single['json'] as String));
  if (old == null ||
      old.state != BackgroundCheckState.running ||
      old.finishedAtMs != null) {
    return;
  }
  final merged = old.progress.merge(progress);
  if (state == null &&
      reason == null &&
      merged.readSucceeded == old.readSucceeded &&
      merged.persisted == old.persisted &&
      merged.notificationsSubmitted == old.notificationsSubmitted &&
      merged.notificationFailures == old.notificationFailures) {
    return;
  }
  final next = BackgroundCheckRecord(
    id: old.id,
    startedAtMs: old.startedAtMs,
    finishedAtMs:
        state == null ? null : max(old.startedAtMs, now.millisecondsSinceEpoch),
    state: state ?? old.state,
    reason: reason ?? old.reason,
    readSucceeded: merged.readSucceeded,
    persisted: merged.persisted,
    notificationsSubmitted: merged.notificationsSubmitted,
    notificationFailures: merged.notificationFailures,
    version: old.version,
    build: old.build,
  );
  await tx.update(
    'background_checks',
    {'json': jsonEncode(next.toJson())},
    where: 'id=? AND epoch=?',
    whereArgs: [handle.id, handle.epoch],
  );
}

Future<List<BackgroundCheckRecord>> readBackgroundCheckEntries(
  DatabaseExecutor tx,
  DateTime now,
) async {
  await pruneBackgroundChecks(tx, now);
  final epoch = (await readNotificationPreferences(tx)).epoch;
  final rows = await tx.query(
    'background_checks',
    columns: const ['json'],
    where: 'epoch=?',
    whereArgs: [epoch],
    orderBy: 'startedAtMs DESC,rowid DESC',
    limit: 32,
  );
  final result = <BackgroundCheckRecord>[];
  for (final row in rows) {
    try {
      final record =
          BackgroundCheckRecord.fromJson(jsonDecode(row['json'] as String));
      if (record != null) result.add(record);
    } catch (_) {
      /* A malformed diagnostic row must not hide valid history. */
    }
  }
  return List.unmodifiable(result);
}
