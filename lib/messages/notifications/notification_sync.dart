import '../unread_counts.dart';
import 'notification_types.dart';
import 'notification_store.dart';
import 'background_check_record.dart';

class NotificationSyncResult {
  const NotificationSyncResult(this.reason, this.progress);
  final BackgroundCheckReason reason;
  final BackgroundCheckProgress progress;
}

class NotificationSync {
  const NotificationSync({required this.store, required this.delivery});
  final NotificationStore store;
  final NotificationDelivery delivery;
  Future<NotificationSyncResult> run(
      {UnreadCounts? observed,
      Future<UnreadCounts> Function(NotificationIdentity)? load,
      bool background = true,
      NotificationPreferences? expected,
      bool supersedeLease = false,
      bool Function()? isActive,
      void Function(BackgroundCheckProgress)? onProgress}) async {
    var progress = const BackgroundCheckProgress();
    NotificationSyncResult result(BackgroundCheckReason reason) =>
        NotificationSyncResult(reason, progress);
    void emit(BackgroundCheckProgress value) {
      progress = progress.merge(value);
      try {
        onProgress?.call(progress);
      } catch (_) {/* Diagnostics cannot break delivery. */}
    }

    bool current() => isActive?.call() != false;
    if (!current()) return result(BackgroundCheckReason.sessionChanged);
    final lease = await store.acquire(
        supersede: supersedeLease ? expected : null, isActive: current);
    if (lease == null) {
      return result(current()
          ? BackgroundCheckReason.busy
          : BackgroundCheckReason.sessionChanged);
    }
    try {
      if (!current() ||
          (expected != null &&
              (expected.epoch != lease.preferences.epoch ||
                  expected.identity?.uid != lease.preferences.identity?.uid ||
                  expected.identity?.fingerprint !=
                      lease.preferences.identity?.fingerprint)))
        return result(BackgroundCheckReason.sessionChanged);
      final counts = observed ?? await load?.call(lease.preferences.identity!);
      if (!current()) return result(BackgroundCheckReason.sessionChanged);
      if (counts != null && observed == null && load != null) {
        emit(const BackgroundCheckProgress(readSucceeded: true));
      }
      if (counts == null) return result(BackgroundCheckReason.noData);
      if (!await store.active(lease) || !current())
        return result(BackgroundCheckReason.sessionChanged);
      final permitted = !background || await delivery.granted();
      if (!current()) return result(BackgroundCheckReason.sessionChanged);
      final persisted = await store.observe(lease, counts.notificationCounters,
          notify: background && permitted, isActive: current);
      if (!current()) return result(BackgroundCheckReason.sessionChanged);
      if (persisted) emit(const BackgroundCheckProgress(persisted: true));
      if (!persisted)
        return result(await store.active(lease)
            ? BackgroundCheckReason.noData
            : BackgroundCheckReason.sessionChanged);
      if (!permitted) return result(BackgroundCheckReason.permissionOff);
      if (!background) return result(BackgroundCheckReason.none);
      for (final notice in await store.pending(lease)) {
        if (!current() ||
            !await store.active(lease, kind: notice.kind, background: true) ||
            !current()) continue;
        var submitted = false;
        try {
          await delivery.show(notice);
          if (!current() ||
              !await store.active(lease, kind: notice.kind, background: true) ||
              !current()) {
            await delivery.cancel(notice.id);
            continue;
          }
          submitted = true;
          emit(BackgroundCheckProgress(
              notificationsSubmitted: progress.notificationsSubmitted + 1));
          await store.acknowledge(notice);
        } catch (_) {
          // Keep durable outbox for the next scheduled attempt.
          if (current() && !submitted)
            emit(BackgroundCheckProgress(
                notificationFailures: progress.notificationFailures + 1));
        }
      }
      if (!current() || !await store.active(lease))
        return result(BackgroundCheckReason.sessionChanged);
      return result(progress.notificationFailures > 0
          ? BackgroundCheckReason.deliveryFailed
          : BackgroundCheckReason.none);
    } finally {
      await store.release(lease);
    }
  }
}
