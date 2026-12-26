import '../unread_counts.dart';
import 'notification_types.dart';
import 'notification_store.dart';
import 'background_check_record.dart';

class NotificationSyncResult {
  const NotificationSyncResult(this.reason, this.progress);
  final BackgroundCheckReason reason;
  final BackgroundCheckProgress progress;
}

/// Shares the lease held by a [NotificationSync.run] with its owner so the
/// owner can release it when the run is abandoned (timeout or OS stop) before
/// the run's own `finally` gets a chance, e.g. before the store is closed.
/// Every release is idempotent per lease and never throws.
class NotificationLeaseTracker {
  NotificationStore? _store;
  NotificationLease? _lease;
  Future<NotificationLease?>? _acquiring;
  Future<void>? _closing;
  final _releases = <String, Future<void>>{};

  /// The lease currently held by the tracked run, if any.
  NotificationLease? get lease => _lease;
  bool get closed => _closing != null;

  Future<NotificationLease?> _acquire(NotificationStore store,
      Future<NotificationLease?> Function() acquire) async {
    if (closed) return null;
    final pending = _acquiring = acquire();
    final NotificationLease? lease;
    try {
      lease = await pending;
    } finally {
      if (identical(_acquiring, pending)) _acquiring = null;
    }
    if (lease == null) return null;
    if (closed) {
      // The owner gave up while the acquire transaction was in flight.
      await _releaseOnce(store, lease);
      return null;
    }
    _store = store;
    _lease = lease;
    return lease;
  }

  Future<void> _releaseOnce(NotificationStore store, NotificationLease lease) {
    if (identical(_lease, lease)) {
      _lease = null;
      _store = null;
    }
    return _releases[lease.token] ??= () async {
      try {
        await store.release(lease);
      } catch (_) {/* Already released or the store is closed. */}
    }();
  }

  /// Releases the held lease now (idempotent).
  Future<void> release() {
    final store = _store, lease = _lease;
    if (store == null || lease == null) return Future.value();
    return _releaseOnce(store, lease);
  }

  /// Stops tracking: releases the held lease, and a lease whose acquire is
  /// still in flight once it lands (waiting at most [wait] for it).
  Future<void> close({Duration wait = const Duration(seconds: 1)}) =>
      _closing ??= () async {
        final pending = _acquiring;
        if (pending != null) {
          try {
            await pending.timeout(wait);
          } catch (_) {}
          // The acquiring run releases what it got once it sees `closed`;
          // wait for that release too.
          await Future.wait(_releases.values.toList());
        }
        await release();
      }();
}

class NotificationSync {
  const NotificationSync({required this.store, required this.delivery});
  final NotificationStore store;
  final NotificationDelivery delivery;
  Future<NotificationSyncResult> run(
      {UnreadCounts? observed,
      Future<UnreadCounts> Function(NotificationIdentity)? load,
      NotificationSnippetLoader? loadSnippet,
      bool background = true,
      NotificationPreferences? expected,
      bool supersedeLease = false,
      bool Function()? isActive,
      NotificationLeaseTracker? leases,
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
    Future<NotificationLease?> acquire() => store.acquire(
        supersede: supersedeLease ? expected : null, isActive: current);
    final lease = leases == null
        ? await acquire()
        : await leases._acquire(store, acquire);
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
          chatSummaries: counts.inboxFetched ? counts.chatPreviews : null,
          rawDirect: counts.rawDirect,
          rawGroups: counts.rawGroups,
          mutedSignature: counts.mutedSignature,
          notify: background && permitted,
          isActive: current);
      if (!current()) return result(BackgroundCheckReason.sessionChanged);
      if (persisted) emit(const BackgroundCheckProgress(persisted: true));
      if (!persisted)
        return result(await store.active(lease)
            ? BackgroundCheckReason.noData
            : BackgroundCheckReason.sessionChanged);
      if (!permitted) return result(BackgroundCheckReason.permissionOff);
      if (!background) return result(BackgroundCheckReason.none);
      // The background runner forwards its delivery adapter unchanged.
      if (delivery case NotificationSnippetSource(loadSnippet: final loader)) {
        loadSnippet ??= loader;
      }
      for (var notice in await store.pending(lease)) {
        if (!current() ||
            !await store.active(lease, kind: notice.kind, background: true) ||
            !current()) continue;
        var submitted = false;
        try {
          if (!lease.preferences.hideDetails &&
              notice.senderTitle == null &&
              (notice.kind == NotificationKind.comments ||
                  notice.kind == NotificationKind.mentions) &&
              loadSnippet != null) {
            try {
              final snippet =
                  await loadSnippet(lease.preferences.identity!, notice.kind);
              if (snippet != null) {
                notice = NotificationNotice(
                    epoch: notice.epoch,
                    kind: notice.kind,
                    id: notice.id,
                    count: notice.count,
                    version: notice.version,
                    senderTitle: snippet.title,
                    messagePreview: snippet.body);
              }
            } catch (_) {
              // A preview is optional. Keep the original count on failure.
            }
            if (!current() ||
                !await store.active(lease,
                    kind: notice.kind, background: true) ||
                !current()) continue;
          }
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
      if (leases == null) {
        await store.release(lease);
      } else {
        await leases._releaseOnce(store, lease);
      }
    }
  }
}
