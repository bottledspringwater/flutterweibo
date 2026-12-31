import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../diagnostics/diagnostic_log.dart';
import '../unread_counts.dart';
import 'notification_types.dart';
import 'notification_store.dart';
import 'notification_platform.dart';
import 'notification_settings.dart';
import 'notification_scheduler.dart';
import 'notification_background.dart';
import 'notification_sync.dart';
import 'notification_cleanup.dart';
import 'background_backoff.dart';
import 'background_check_record.dart';
import 'notification_background_runner.dart';
import 'notification_keepalive_bridge.dart';

typedef ForegroundBaselineReader
    = Future<({UnreadCounts counts, bool Function() isCurrent})?> Function(
        NotificationIdentity identity);

class NotificationRuntime {
  NotificationRuntime(
      {NotificationStore? store,
      NotificationDelivery? delivery,
      NotificationScheduler? scheduler,
      BackgroundBackoffStore? backoff,
      NotificationKeepAliveBridge? keepAlive}) {
    // Production (default store) shares the background worker's backoff file;
    // injected stores (tests) opt in by passing [backoff].
    this.backoff = backoff ??
        (store == null ? FileBackgroundBackoffStore.standard() : null);
    this.store = store ?? NotificationStore();
    this.delivery = delivery ??
        NotificationPlatform(
            localizations: () => notificationLocalizations(this.store));
    _keepAlive = keepAlive ?? NotificationKeepAliveBridge.instance;
    this.scheduler = scheduler ??
        SystemNotificationScheduler(
            keepAlive: _keepAlive, isForeground: () => _foreground);
    settings = NotificationSettings(
        store: this.store,
        delivery: this.delivery,
        onChanged: reconcile,
        onBaselineNeeded: _seedForegroundBaseline,
        onManualCheck: _runManualCheck,
        onReadBackoff: _readBackoff);
    sync = NotificationSync(store: this.store, delivery: this.delivery);
    if (this.delivery case final NotificationPlatform platform) {
      platform.onTap = queueTap;
    }
    try {
      _keepAlive.setTickHandler(_handleKeepAliveTick);
    } catch (_) {
      // The keepalive channel is optional for the foreground runtime.
    }
  }
  late final NotificationStore store;
  late final NotificationDelivery delivery;
  late final NotificationScheduler scheduler;
  late final NotificationSettings settings;
  late final NotificationSync sync;
  late final BackgroundBackoffStore? backoff;
  late final NotificationKeepAliveBridge _keepAlive;
  final _fallbackBackoff = MemoryBackgroundBackoffStore();
  ForegroundBaselineReader? loadForegroundBaseline;
  final pendingTap = ValueNotifier<NotificationTap?>(null);
  Future<void>? _starting;
  Future<void> _bindings = Future.value();
  bool _disposed = false, _foreground = true;
  int _reconcileRevision = 0, _observationRevision = 0, _foregroundRevision = 0;
  Future<void> _foregroundWrites = Future.value();
  Future<void> _checks = Future.value();
  int _consecutiveEmptyChecks = 0;
  String? _deferredBaselineEpoch;
  Timer? _heartbeat;
  Future<void> initialize() =>
      _starting ??= _initialize().catchError((Object error) {
        _starting = null;
        throw error;
      });
  Future<void>? _capturingLaunchTap;
  Future<void> captureLaunchTap() =>
      _capturingLaunchTap ??= _captureLaunchTap().catchError((Object error) {
        _capturingLaunchTap = null;
        throw error;
      });

  Future<void> _captureLaunchTap() async {
    if (delivery case final NotificationPlatform platform) {
      await platform.initialize();
      final tap = await platform.launchTap();
      if (!_disposed && tap != null && pendingTap.value == null) queueTap(tap);
    }
  }

  Future<void> _initialize() async {
    await captureLaunchTap();
    await settings.refresh();
    await _writeForeground(_foreground);
    await reconcile();
  }

  /// All `foregroundUntil` writes go through one queue. A lifecycle
  /// transition ([transition]) takes a new revision; a write superseded by a
  /// newer transition before it reaches SQLite is skipped, so concurrent
  /// foreground/background changes can never commit out of order.
  Future<void> _writeForeground(bool active,
      {Duration grace = Duration.zero, bool transition = false}) {
    final revision = transition ? ++_foregroundRevision : _foregroundRevision;
    final write = _foregroundWrites.then((_) async {
      if (_disposed || revision != _foregroundRevision) return;
      if (grace == Duration.zero) {
        await store.foreground(active);
      } else {
        await store.foregroundWithGrace(active, grace: grace);
      }
    });
    _foregroundWrites = write.catchError((Object _) {});
    return write;
  }

  /// A successful foreground sync proves the network and session work, so a
  /// transient network failure may clear. A rate limit must still expire.
  void _clearBackoff(NotificationSyncResult result) {
    final backoffStore = backoff;
    if (backoffStore == null || !result.progress.persisted) return;
    unawaited(() async {
      try {
        final previous = await backoffStore.read();
        if (previous.isIdle || previous.rateLimited) return;
        await backoffStore.write(BackgroundBackoffState.none);
      } catch (_) {}
    }());
  }

  void queueTap(NotificationTap tap) {
    if (!_disposed) pendingTap.value = tap;
  }

  Future<void> _bind(NotificationIdentity? identity,
      {bool waitForPlatform = true, void Function()? onOwnerBound}) {
    // Only durable state transitions are serialized; a stalled plugin cannot
    // hold revocation behind an earlier native call.
    _reconcileRevision++;
    _observationRevision++;
    _deferredBaselineEpoch = null;
    _heartbeat?.cancel();
    final core = _bindings.then((_) async {
      if (_disposed) return;
      await store.bind(identity);
    });
    _bindings = core.catchError((Object _) {});
    Future<void> updatePlatform() async {
      if (_disposed) return;
      try {
        await cancelRetiredNotifications(store, delivery);
        await initialize().timeout(const Duration(seconds: 3));
        if (_disposed) return;
        await settings.refresh().timeout(const Duration(seconds: 3));
        await reconcile().timeout(const Duration(seconds: 3));
        if (!_disposed && identity != null) {
          final current = await store.read();
          if (!_disposed &&
              current.enabled &&
              current.identity?.uid == identity.uid &&
              !await store.hasBaseline()) {
            unawaited(_seedForegroundBaseline(expectedEpoch: current.epoch));
          }
        }
      } catch (_) {
        DiagnosticLog.app.record(
            DiagnosticEvent.notificationCheck, DiagnosticOutcome.unavailable,
            target: DiagnosticTarget.background);
      }
    }

    return core.then((_) async {
      if (identity != null && onOwnerBound != null && !_disposed) {
        unawaited(() async {
          await captureLaunchTap()
              .timeout(const Duration(seconds: 2))
              .catchError((Object _) {});
          if (!_disposed) onOwnerBound();
        }());
      }
      if (waitForPlatform) {
        await updatePlatform();
      } else {
        unawaited(updatePlatform());
      }
    });
  }

  Future<void> bindVerifiedOwner(NotificationIdentity identity,
          {void Function()? onOwnerBound}) =>
      _bind(identity, onOwnerBound: onOwnerBound);
  Future<void> suspend({bool waitForPlatform = true}) =>
      _bind(null, waitForPlatform: waitForPlatform);
  Future<void> reconcile() async {
    if (_disposed) return;
    final revision = ++_reconcileRevision;
    bool active() => !_disposed && revision == _reconcileRevision;
    await cancelRetiredNotifications(store, delivery);
    if (!active()) return;
    final current = await store.read();
    if (!active()) return;
    _heartbeat?.cancel();
    if (_foreground && current.enabled && current.identity != null) {
      await _writeForeground(true);
      if (!active()) return;
      _heartbeat =
          Timer.periodic(NotificationStore.foregroundRefreshInterval, (_) {
        if (!_disposed && _foreground)
          unawaited(_writeForeground(true).catchError((Object _) {}));
      });
    }
    try {
      await scheduler.reconcile(current).timeout(const Duration(seconds: 3));
    } catch (_) {
      DiagnosticLog.app.record(
          DiagnosticEvent.notificationCheck, DiagnosticOutcome.unavailable,
          target: DiagnosticTarget.background);
    }
  }

  Future<void> observeForeground(UnreadCounts counts,
      {required String uid,
      required String fingerprint,
      String? expectedEpoch,
      bool afterMarkRead = false,
      bool Function()? isCurrent}) async {
    if (afterMarkRead) _observationRevision++;
    final revision = _observationRevision;
    final binding = _bindings;
    bool current() =>
        !_disposed &&
        identical(binding, _bindings) &&
        (afterMarkRead || (_foreground && revision == _observationRevision)) &&
        isCurrent?.call() != false;
    if (!current()) return;
    await binding;
    if (!current()) return;
    final prefs = await store.read();
    if (!current() ||
        (expectedEpoch != null && prefs.epoch != expectedEpoch) ||
        prefs.identity?.uid != uid ||
        prefs.identity?.fingerprint != fingerprint) return;
    _clearBackoff(await sync.run(
        observed: counts,
        background: false,
        expected: prefs,
        // A read begun before the server reset must lose its lease before it
        // can write stale counters or dispatch a notification.
        supersedeLease: afterMarkRead,
        isActive: current));
  }

  Future<void> _seedForegroundBaseline({String? expectedEpoch}) async {
    final load = loadForegroundBaseline;
    final binding = _bindings;
    if (load == null || _disposed) return;
    try {
      await binding;
      if (_disposed || !identical(binding, _bindings)) return;
      final prefs = await store.read();
      final identity = prefs.identity;
      if (_disposed ||
          !identical(binding, _bindings) ||
          (expectedEpoch != null && prefs.epoch != expectedEpoch) ||
          !prefs.enabled ||
          prefs.kinds.isEmpty ||
          identity == null) return;
      if (!_foreground) {
        // A system permission dialog can finish before Flutter resumes.
        _deferredBaselineEpoch = prefs.epoch;
        return;
      }
      final revision = _observationRevision;
      bool current() =>
          !_disposed && _foreground && revision == _observationRevision;
      final result = await load(identity).timeout(const Duration(seconds: 8));
      if (result == null || !current() || !result.isCurrent()) return;
      _clearBackoff(await sync.run(
          observed: result.counts,
          background: false,
          expected: prefs,
          isActive: () => current() && result.isCurrent()));
    } catch (_) {
      // A transient unread failure does not roll back the saved preference.
      DiagnosticLog.app.record(
          DiagnosticEvent.notificationCheck, DiagnosticOutcome.unavailable,
          target: DiagnosticTarget.foreground);
    }
  }

  Future<BackgroundBackoffState> _readBackoff() async {
    try {
      final state = await (backoff ?? _fallbackBackoff).read();
      final current = await store.read();
      return state
          .forEpoch(current.epoch)
          .clamped(DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      return BackgroundBackoffState.none;
    }
  }

  Future<T> _queueCheck<T>(Future<T> Function() check) {
    final next = _checks.then((_) => check());
    _checks = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<NotificationBackgroundRunner> _runCheck({bool manual = false}) =>
      runSingleBackgroundNotificationCheck(
          store: store,
          delivery: delivery,
          backoff: backoff ?? _fallbackBackoff,
          ignoreQuietHours: manual,
          ignoreForeground: manual,
          ignoreBackoff: manual);

  Future<BackgroundCheckRecord?> _runManualCheck() => _queueCheck(() async {
        if (_disposed) return null;
        final runner = await _runCheck(manual: true);
        final id = runner.checkRecordId;
        if (id == null) return null;
        return (await store.backgroundChecks())
            .where((record) => record.id == id)
            .firstOrNull;
      });

  Future<KeepAliveTickResult> _handleKeepAliveTick(String trigger) =>
      _queueCheck(() async {
        if (_disposed) {
          // A replacement runtime or headless engine can handle the next tick.
          throw StateError('Notification runtime disposed');
        }
        final revision = _foregroundRevision;
        final runner = await _runCheck();
        if (revision == _foregroundRevision) {
          _consecutiveEmptyChecks = runner.notificationsSubmitted > 0
              ? 0
              : _consecutiveEmptyChecks + 1;
        }
        return buildKeepAliveTickResult(
            runner: runner,
            prefs: await store.read(),
            consecutiveEmpty: _consecutiveEmptyChecks,
            localNow: DateTime.now());
      });

  Future<void> _notifyAppForeground(bool active, int revision) async {
    if (_disposed || revision != _foregroundRevision) return;
    try {
      await _keepAlive
          .setAppForeground(active)
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  Future<void> setForeground(bool active,
      {Duration grace = Duration.zero}) async {
    if (_disposed) return;
    _reconcileRevision++;
    _observationRevision++;
    _heartbeat?.cancel();
    _foreground = active;
    if (!active) _consecutiveEmptyChecks = 0;
    final write = _writeForeground(active,
        grace: active ? Duration.zero : grace, transition: true);
    final revision = _foregroundRevision;
    await write;
    await _notifyAppForeground(active, revision);
    final epoch = _deferredBaselineEpoch;
    if (active && _foreground && epoch != null) {
      _deferredBaselineEpoch = null;
      await _seedForegroundBaseline(expectedEpoch: epoch);
    }
    await reconcile();
  }

  Future<void> dispatchTap(
          {required String verifiedUid,
          required String verifiedFingerprint,
          required bool Function() current,
          required void Function(NotificationKind) open}) =>
      dispatchNotificationTap(
          verifiedUid: verifiedUid,
          verifiedFingerprint: verifiedFingerprint,
          current: current,
          open: (tap) => open(tap.kind));

  Future<void> dispatchNotificationTap(
      {required String verifiedUid,
      required String verifiedFingerprint,
      required bool Function() current,
      required void Function(NotificationTap) open}) async {
    final tap = await takeTap(
        verifiedUid: verifiedUid, verifiedFingerprint: verifiedFingerprint);
    if (!_disposed && tap != null && current()) open(tap);
  }

  Future<void> setLanguage(String selection) => store.setLanguage(selection);
  Future<NotificationTap?> takeTap(
      {required String verifiedUid,
      required String verifiedFingerprint}) async {
    final tap = pendingTap.value;
    if (_disposed || tap == null) return null;
    // A tap can be dispatched while `bindVerifiedOwner` is still committing;
    // reading SQLite before that lands would see the previous identity and
    // discard the tap. Wait until no binding is queued.
    var binding = _bindings;
    while (true) {
      await binding;
      if (_disposed) return null;
      if (identical(binding, _bindings)) break;
      binding = _bindings;
    }
    final prefs = await store.read();
    if (_disposed) return null;
    final matches = prefs.identity?.uid == verifiedUid &&
        prefs.identity?.fingerprint == verifiedFingerprint;
    final accepted = matches && await store.takeTap(tap);
    if (_disposed) return null;
    if (identical(pendingTap.value, tap)) pendingTap.value = null;
    return accepted ? tap : null;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _heartbeat?.cancel();
    try {
      _keepAlive.setTickHandler(null);
    } catch (_) {}
    if (delivery case final NotificationPlatform platform)
      platform.onTap = null;
    settings.dispose();
    pendingTap.dispose();
    await _bindings;
    await _checks;
    await store.close();
  }
}
