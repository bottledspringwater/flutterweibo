import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'package:flutterweibo/messages/chat_api.dart' show ChatUnreadSummary;
import 'package:flutterweibo/messages/notifications/background_check_record.dart';
import 'package:flutterweibo/messages/notifications/notification_background_check_store.dart';
import 'package:flutterweibo/messages/notifications/notification_chat_dedup.dart';
import 'package:flutterweibo/messages/notifications/notification_store_codec.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';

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

  Future<T> _withBusyRetry<T>(Future<T> Function() action) =>
      runWithBusyRetry(action, isClosed: () => _closed);

  Future<Database> get _db {
    if (_closed) throw StateError('Notification store is closed');
    return _opening ??=
        _withBusyRetry(() => openNotificationDatabase(_path, _random))
            .catchError((Object error) {
      _opening = null;
      throw error;
    });
  }

  Future<BackgroundCheckHandle> beginBackgroundCheck({
    String version = 'unknown',
    String build = 'unknown',
    int? startedAtMs,
  }) =>
      _withBusyRetry(() async => (await _db).transaction((tx) =>
          beginBackgroundCheckEntry(tx, _now(), _random,
              version: version, build: build, startedAtMs: startedAtMs)));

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
    BackgroundCheckHandle handle,
    BackgroundCheckProgress progress, {
    BackgroundCheckState? state,
    BackgroundCheckReason? reason,
  }) =>
      _withBusyRetry(() async => (await _db).transaction((tx) =>
          writeBackgroundCheckEntry(tx, _now(), handle, progress,
              state: state, reason: reason)));

  Future<List<BackgroundCheckRecord>> backgroundChecks() => _withBusyRetry(
      () async => (await _db)
          .transaction((tx) => readBackgroundCheckEntries(tx, _now())));

  Future<NotificationPreferences> read() =>
      _withBusyRetry(() async => readNotificationPreferences(await _db));

  Future<NotificationInboxBaseline> inboxBaseline() =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await readNotificationPreferences(tx);
            final counters = {
              for (final row
                  in await tx.query('counters', columns: const ['kind', 'count']))
                row['kind']: row['count'] as int,
            };
            return NotificationInboxBaseline(
              directCounter: counters[NotificationKind.direct.name],
              groupsCounter: counters[NotificationKind.groups.name],
              lastRawDirect: prefs.lastRawDirect,
              lastRawGroups: prefs.lastRawGroups,
              clock: _now,
              mutedSignature: prefs.lastMutedSignature,
              lastInboxReadAtMs: prefs.lastInboxReadAtMs,
            );
          }));

  Future<List<int>> bind(NotificationIdentity? identity) =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final old = await readNotificationPreferences(tx);
            final oldIdentity = old.identity;
            if (oldIdentity == null && identity == null) return <int>[];
            if (oldIdentity != null &&
                identity != null &&
                oldIdentity.uid == identity.uid) {
              if (oldIdentity.fingerprint != identity.fingerprint ||
                  oldIdentity.userAgent != identity.userAgent) {
                await writeNotificationPreferences(
                    tx, old.copy(identity: identity));
              }
              return <int>[];
            }
            await retireNotificationIds(tx, old.ids);
            await writeNotificationPreferences(
              tx,
              old.copy(
                epoch: generateNotificationToken(_random),
                idBase: generateNotificationIdBase(_random),
                identity: identity,
                clearIdentity: identity == null,
              ),
              invalidate: true,
            );
            return old.ids;
          }));

  Future<bool> hasBaseline() => _withBusyRetry(() async => (await (await _db)
          .query('counters', columns: const ['kind'], limit: 1))
      .isNotEmpty);

  Future<List<int>> setEnabled(bool enabled) =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final old = await readNotificationPreferences(tx);
            if (old.enabled == enabled) return <int>[];
            await retireNotificationIds(tx, old.ids);
            await writeNotificationPreferences(
              tx,
              old.copy(
                enabled: enabled,
                epoch: generateNotificationToken(_random),
                idBase: generateNotificationIdBase(_random),
              ),
              invalidate: true,
            );
            return old.ids;
          }));

  Future<List<int>> setCategories(Set<NotificationKind> kinds) =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final old = await readNotificationPreferences(tx);
            if (old.kinds.length == kinds.length &&
                old.kinds.containsAll(kinds)) return <int>[];
            await retireNotificationIds(tx, old.ids);
            // A settings generation retires every in-flight payload atomically.
            await writeNotificationPreferences(
              tx,
              old.copy(
                kinds: Set.unmodifiable(kinds),
                epoch: generateNotificationToken(_random),
                idBase: generateNotificationIdBase(_random),
              ),
              invalidate: true,
            );
            return old.ids;
          }));

  Future<List<int>> pendingCancellations() => _withBusyRetry(() async => [
        for (final row
            in await (await _db).query('retired', columns: const ['id']))
          row['id'] as int,
      ]);

  Future<void> cancelled(int id) async {
    await _withBusyRetry(() async =>
        (await _db).delete('retired', where: 'id=?', whereArgs: [id]));
  }

  Future<void> setInAppBadges(bool value) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await readNotificationPreferences(tx);
            if (prefs.inAppBadges == value) return;
            await writeNotificationPreferences(
                tx, prefs.copy(inAppBadges: value));
          }));

  Future<void> setMutedChatBadge(MutedChatBadgeStyle value) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await readNotificationPreferences(tx);
            if (prefs.mutedChatBadge == value) return;
            await writeNotificationPreferences(
                tx, prefs.copy(mutedChatBadge: value));
          }));

  Future<void> setWifiOnly(bool value) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await readNotificationPreferences(tx);
            if (prefs.wifiOnly == value) return;
            await writeNotificationPreferences(
                tx, prefs.copy(wifiOnly: value));
          }));

  Future<void> setKeepAlive(bool value) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await readNotificationPreferences(tx);
            if (prefs.keepAlive == value) return;
            await writeNotificationPreferences(
                tx, prefs.copy(keepAlive: value));
          }));

  Future<void> setHideDetails(bool value) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await readNotificationPreferences(tx);
            if (prefs.hideDetails == value) return;
            if (value) {
              await tx.delete('outbox', where: 'chatId IS NOT NULL');
              await retireChatNotificationIds(tx);
              await retireNotificationIds(tx, [
                for (final kind in const [
                  NotificationKind.comments,
                  NotificationKind.mentions,
                ])
                  prefs.idBase + kind.index,
              ]);
            }
            await writeNotificationPreferences(
                tx, prefs.copy(hideDetails: value, clearInboxPoll: !value));
          }));

  Future<void> setQuietHours(bool value) async =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final prefs = await readNotificationPreferences(tx);
            if (prefs.quietHours == value) return;
            await writeNotificationPreferences(
                tx, prefs.copy(quietHours: value));
          }));

  Future<List<int>> restoreBackupPreferences({
    required bool enabled,
    required bool inAppBadges,
    required MutedChatBadgeStyle mutedChatBadge,
    required Set<NotificationKind> kinds,
    required bool wifiOnly,
    required bool keepAlive,
    required bool hideDetails,
    required bool quietHours,
  }) =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final old = await readNotificationPreferences(tx);
            final normalizedKinds = Set<NotificationKind>.unmodifiable(kinds);
            final retiring = old.enabled != enabled ||
                old.kinds.length != normalizedKinds.length ||
                !old.kinds.containsAll(normalizedKinds);
            if (retiring) {
              await retireNotificationIds(tx, old.ids);
            }
            if (!old.hideDetails && hideDetails) {
              await tx.delete('outbox', where: 'chatId IS NOT NULL');
              await retireChatNotificationIds(tx);
              if (!retiring) {
                await retireNotificationIds(tx, [
                  for (final kind in const [
                    NotificationKind.comments,
                    NotificationKind.mentions,
                  ])
                    old.idBase + kind.index,
                ]);
              }
            }
            final next = old.copy(
              enabled: enabled,
              inAppBadges: inAppBadges,
              mutedChatBadge: mutedChatBadge,
              kinds: normalizedKinds,
              wifiOnly: wifiOnly,
              keepAlive: keepAlive,
              hideDetails: hideDetails,
              quietHours: quietHours,
              clearInboxPoll: retiring || (old.hideDetails && !hideDetails),
              epoch: retiring ? generateNotificationToken(_random) : null,
              idBase: retiring ? generateNotificationIdBase(_random) : null,
            );
            await writeNotificationPreferences(tx, next, invalidate: retiring);
            return retiring ? old.ids : <int>[];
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
            final prefs = await readNotificationPreferences(tx);
            final until = active
                ? _now().add(foregroundWindow).millisecondsSinceEpoch
                : grace > Duration.zero
                    ? _now().add(grace).millisecondsSinceEpoch
                    : 0;
            if (prefs.foregroundUntil == until) return;
            await writeNotificationPreferences(
                tx, prefs.copy(foregroundUntil: until));
          }));

  Future<void> setLanguage(String value) async {
    if (!const ['system', 'zh', 'en'].contains(value)) return;
    await _withBusyRetry(() async => (await _db).transaction((tx) async {
          final prefs = await readNotificationPreferences(tx);
          if (prefs.language == value) return;
          await writeNotificationPreferences(tx, prefs.copy(language: value));
        }));
  }

  Future<NotificationLease?> acquire({
    NotificationPreferences? supersede,
    bool Function()? isActive,
  }) =>
      _withBusyRetry(() async => (await _db).transaction((tx) async {
            final row = await readNotificationConfigRow(tx);
            final prefs = row.preferences;
            if (!prefs.enabled ||
                prefs.identity == null ||
                isActive?.call() == false) {
              return null;
            }
            if (supersede != null &&
                (prefs.epoch != supersede.epoch ||
                    prefs.identity?.uid != supersede.identity?.uid ||
                    prefs.identity?.fingerprint !=
                        supersede.identity?.fingerprint)) {
              return null;
            }
            final nowMs = _now().millisecondsSinceEpoch;
            if (supersede == null && row.expires > nowMs) {
              return null;
            }
            final token = generateNotificationToken(_random);
            await tx.update(
              'config',
              {
                'lease': token,
                'expires': _now()
                    .add(const Duration(seconds: 90))
                    .millisecondsSinceEpoch,
              },
              where: 'id=1',
            );
            return NotificationLease(token, prefs);
          }));

  Future<bool> active(NotificationLease lease,
          {NotificationKind? kind, bool background = false}) =>
      _withBusyRetry(() async => isNotificationLeaseActive(
          await readNotificationConfigRow(await _db), lease, _now(),
          kind: kind, background: background));

  Future<bool> observe(
    NotificationLease lease,
    Map<NotificationKind, int?> counts, {
    List<ChatUnreadSummary>? chatSummaries,
    int? rawDirect,
    int? rawGroups,
    String? mutedSignature,
    required bool notify,
    bool Function()? isActive,
  }) async {
    void check() {
      if (isActive?.call() == false) throw const _StoppedObservation();
    }

    try {
      check();
      return await _withBusyRetry(
          () async => (await _db).transaction((tx) async {
                final configRow = await readNotificationConfigRow(tx);
                if (!isNotificationLeaseActive(configRow, lease, _now())) {
                  return false;
                }
                check();
                var written = false;
                final prefs = configRow.preferences;
                notify = notify &&
                    prefs.foregroundUntil <= _now().millisecondsSinceEpoch;
                if (!notify) await tx.delete('outbox');
                final existingCounters = {
                  for (final row in await tx.query('counters',
                      columns: const ['kind', 'count']))
                    row['kind'] as String: row['count'] as int,
                };
                final hadBaseline = existingCounters.isNotEmpty;
                final split = <NotificationKind>{};
                if (chatSummaries != null && chatSummaries.isNotEmpty) {
                  split.addAll(await observeChatUnreadSummaries(
                      tx,
                      prefs,
                      chatSummaries,
                      notify && hadBaseline && !prefs.hideDetails,
                      _random));
                } else {
                  await clearAbsentChatSummaries(tx, counts,
                      clearAllOutboxChats: chatSummaries != null);
                }
                final direct = rawDirect ?? counts[NotificationKind.direct];
                final groups = rawGroups ?? counts[NotificationKind.groups];
                if (chatSummaries != null) {
                  await writeNotificationPreferences(
                    tx,
                    prefs.copy(
                      lastInboxReadAtMs: _now().millisecondsSinceEpoch,
                      lastRawDirect: direct,
                      lastRawGroups: groups,
                      lastMutedSignature: mutedSignature,
                      clearMutedSignature: mutedSignature == null,
                    ),
                  );
                } else if (prefs.lastInboxReadAtMs > 0 &&
                    ((direct == 0 && prefs.lastRawDirect != 0) ||
                        (groups == 0 && prefs.lastRawGroups != 0))) {
                  await writeNotificationPreferences(
                    tx,
                    prefs.copy(
                      lastRawDirect: direct == 0 ? 0 : null,
                      lastRawGroups: groups == 0 ? 0 : null,
                    ),
                  );
                }
                final batch = tx.batch();
                var hasBatchOps = false;
                for (final e in counts.entries) {
                  final count = e.value;
                  if (count == null ||
                      count < 0 ||
                      !prefs.kinds.contains(e.key)) {
                    continue;
                  }
                  final before = existingCounters[e.key.name];
                  if (before != count) {
                    batch.insert(
                        'counters', {'kind': e.key.name, 'count': count},
                        conflictAlgorithm: ConflictAlgorithm.replace);
                    hasBatchOps = true;
                  }
                  written = true;
                  final id = prefs.idBase + e.key.index;
                  if (split.contains(e.key) ||
                      count == 0 ||
                      (before != null && count < before)) {
                    batch.delete('outbox', where: 'id=?', whereArgs: [id]);
                    hasBatchOps = true;
                  }
                  if (notify &&
                      !split.contains(e.key) &&
                      before != null &&
                      count > before) {
                    batch.insert(
                      'outbox',
                      {
                        'id': id,
                        'epoch': prefs.epoch,
                        'kind': e.key.name,
                        'count': count,
                        'version': _random.nextInt(0x7ffffffe) + 1,
                      },
                      conflictAlgorithm: ConflictAlgorithm.replace,
                    );
                    hasBatchOps = true;
                  }
                }
                if (hasBatchOps) {
                  await batch.commit(noResult: true);
                }
                check();
                return written;
              }));
    } on _StoppedObservation {
      return false;
    }
  }

  Future<List<NotificationNotice>> pending(NotificationLease lease) =>
      _withBusyRetry(() async {
        final db = await _db;
        final row = await readNotificationConfigRow(db);
        if (!isNotificationLeaseActive(row, lease, _now())) return [];
        return readPendingNotificationNotices(db, lease.preferences.epoch);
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

  Future<bool> takeTap(NotificationTap tap) =>
      _withBusyRetry(() async => (await _db).transaction((tx) async =>
          recordNotificationTapReceipt(
              tx, await readNotificationPreferences(tx), tap, _now())));

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await (await _opening)?.close();
  }
}
