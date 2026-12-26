import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'package:flutterweibo/messages/chat_api.dart' show ChatUnreadSummary;
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/performance/fast_patterns.dart';

const _maxTrackedChats = 128;
const _maxSplitPerObserve = 4;
const _maxTapReceipts = 128;

Future<int> allocateSplitNotificationId(
  DatabaseExecutor tx,
  int base,
  String key,
) async {
  final existing = await tx.query(
    'chat_notif_ids',
    columns: const ['id'],
    where: 'convKey=?',
    whereArgs: [key],
  );
  if (existing.isNotEmpty) return existing.single['id'] as int;
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  var id = 100 + ((base ^ hash) & 0x3fffffff);
  while ((id >= base && id <= base + 7) ||
      id == 0x7fffffff ||
      (await tx.rawQuery(
              'SELECT id FROM chat_notif_ids WHERE id=? UNION ALL SELECT id FROM retired WHERE id=? LIMIT 1',
              [id, id]))
          .isNotEmpty) {
    id = id >= 0x7ffffffe ? 100 : id + 1;
  }
  await tx.insert('chat_notif_ids', {'convKey': key, 'id': id});
  return id;
}

Future<Set<NotificationKind>> observeChatUnreadSummaries(
  DatabaseExecutor tx,
  NotificationPreferences prefs,
  List<ChatUnreadSummary> summaries,
  bool send,
  Random random,
) async {
  final current = <String, ChatUnreadSummary>{
    for (final s in summaries)
      if (s.unread > 0 && isPositiveNumericId(s.id))
        '${s.group ? 'group' : 'dm'}:${s.id}': s,
  };
  final previous = {
    for (final row
        in await tx.query('chat_counters', columns: const ['convKey', 'count']))
      row['convKey'] as String: row['count'] as int,
  };
  final increaseCounts = <NotificationKind, int>{};
  final topByKind =
      <NotificationKind, List<MapEntry<String, ChatUnreadSummary>>>{};
  final batch = tx.batch();
  for (final e in previous.entries) {
    if ((current[e.key]?.unread ?? 0) < e.value) {
      batch.delete('outbox',
          where: 'id IN (SELECT id FROM chat_notif_ids WHERE convKey=?)',
          whereArgs: [e.key]);
    }
  }
  batch.delete('chat_counters');
  for (final e in current.entries.take(_maxTrackedChats)) {
    final s = e.value;
    batch.insert('chat_counters', {'convKey': e.key, 'count': s.unread});
    final kind = s.group ? NotificationKind.groups : NotificationKind.direct;
    if (send &&
        prefs.kinds.contains(kind) &&
        s.unread > (previous[e.key] ?? 0)) {
      increaseCounts[kind] = (increaseCounts[kind] ?? 0) + 1;
      final bucket = topByKind[kind] ??= [];
      if (bucket.length < _maxSplitPerObserve) {
        bucket.add(e);
      }
    }
  }
  await batch.commit(noResult: true);
  if (topByKind.isEmpty) return const {};

  // Reserve a slot for each affected kind before filling the four slots.
  final selected = <MapEntry<String, ChatUnreadSummary>>[];
  for (final entries in topByKind.values) {
    selected.add(entries.first);
  }
  for (final entries in topByKind.values) {
    for (var i = 1; i < entries.length && selected.length < _maxSplitPerObserve; i++) {
      selected.add(entries[i]);
    }
    if (selected.length >= _maxSplitPerObserve) break;
  }
  final emittedCounts = <NotificationKind, int>{};
  for (final e in selected) {
    final s = e.value;
    final kind = s.group ? NotificationKind.groups : NotificationKind.direct;
    emittedCounts[kind] = (emittedCounts[kind] ?? 0) + 1;
    await tx.insert(
      'outbox',
      {
        'id': await allocateSplitNotificationId(tx, prefs.idBase, e.key),
        'epoch': prefs.epoch,
        'kind': kind.name,
        'count': s.unread,
        'version': random.nextInt(0x7ffffffe) + 1,
        'chatId': s.id,
        'isRequest': s.request ? 1 : 0,
        'senderTitle': s.title,
        'preview': s.preview,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
  return {
    for (final e in increaseCounts.entries)
      if ((emittedCounts[e.key] ?? 0) == e.value) e.key,
  };
}

Future<void> clearAbsentChatSummaries(
  DatabaseExecutor tx,
  Map<NotificationKind, int?> counts, {
  required bool clearAllOutboxChats,
}) async {
  final batch = tx.batch();
  var hasOps = false;
  if (clearAllOutboxChats) {
    batch.delete('outbox', where: 'chatId IS NOT NULL');
    hasOps = true;
  }
  for (final kind in const [NotificationKind.direct, NotificationKind.groups]) {
    if (counts[kind] == 0) {
      if (!clearAllOutboxChats) {
        batch.delete('outbox',
            where: 'kind=? AND chatId IS NOT NULL', whereArgs: [kind.name]);
      }
      batch.delete(
        'chat_counters',
        where: 'convKey LIKE ?',
        whereArgs: [kind == NotificationKind.direct ? 'dm:%' : 'group:%'],
      );
      hasOps = true;
    }
  }
  if (hasOps) {
    await batch.commit(noResult: true);
  }
}

Future<List<NotificationNotice>> readPendingNotificationNotices(
  DatabaseExecutor db,
  String epoch,
) async {
  final rows = await db.query(
    'outbox',
    columns: const [
      'epoch',
      'kind',
      'id',
      'count',
      'version',
      'chatId',
      'isRequest',
      'senderTitle',
      'preview',
    ],
    where: 'epoch=?',
    whereArgs: [epoch],
  );
  return [
    for (final row in rows)
      NotificationNotice(
        epoch: row['epoch'] as String,
        kind: NotificationKind.values.byName(row['kind'] as String),
        id: row['id'] as int,
        count: row['count'] as int,
        version: row['version'] as int,
        chatId: row['chatId'] as String?,
        isRequest: row['isRequest'] == 1,
        senderTitle: row['senderTitle'] as String?,
        messagePreview: row['preview'] as String?,
      ),
  ];
}

Future<bool> recordNotificationTapReceipt(
  DatabaseExecutor tx,
  NotificationPreferences prefs,
  NotificationTap tap,
  DateTime now,
) async {
  if (!prefs.enabled ||
      prefs.identity == null ||
      prefs.epoch != tap.epoch ||
      !prefs.kinds.contains(tap.kind) ||
      tap.version <= 0) {
    return false;
  }
  final existing = await tx.query(
    'tap_receipts',
    columns: const ['version'],
    where: 'epoch=? AND kind=? AND version=?',
    whereArgs: [tap.epoch, tap.kind.name, tap.version],
    limit: 1,
  );
  if (existing.isNotEmpty) return false;
  final batch = tx.batch();
  batch.insert('tap_receipts', {
    'epoch': tap.epoch,
    'kind': tap.kind.name,
    'version': tap.version,
    'atMs': now.millisecondsSinceEpoch,
  });
  batch.rawDelete(
    'DELETE FROM tap_receipts WHERE rowid NOT IN (SELECT rowid FROM tap_receipts ORDER BY atMs DESC,rowid DESC LIMIT $_maxTapReceipts)',
  );
  await batch.commit(noResult: true);
  return true;
}
