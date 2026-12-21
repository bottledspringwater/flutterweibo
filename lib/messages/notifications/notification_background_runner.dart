import 'dart:async';
import 'dart:io';
import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../unread_counts.dart';
import 'adaptive_polling_policy.dart';
import 'background_backoff.dart';
import 'background_check_record.dart';
import 'notification_cleanup.dart';
import 'notification_store.dart';
import 'notification_sync.dart';
import 'notification_types.dart';

Future<void> runNotificationWithinBudget(
        Future<void> Function() work, void Function() cancel,
        {Duration deadline = const Duration(seconds: 20)}) =>
    work().timeout(deadline, onTimeout: () {
      cancel();
      throw TimeoutException('Notification check expired');
    });

class _BackgroundStopped implements Exception {
  const _BackgroundStopped();
}

/// The real Workmanager callback uses this same orchestration as fixture tests.
/// Reporting is best effort; failure to write evidence cannot disable checks.
class NotificationBackgroundRunner {
  NotificationBackgroundRunner(
      {required this.store,
      required this.delivery,
      required this.load,
      required this.wifiAvailable,
      required this.diagnostics,
      this.prepare,
      this.versionInfo,
      this.onCancel,
      this.backoff,
      this.stopSchedule,
      this.ignoreQuietHours = false,
      this.ignoreForeground = false,
      this.ignoreBackoff = false,
      this.deadline = const Duration(seconds: 20),
      this.version = 'unknown',
      this.build = 'unknown',
      DateTime Function()? now})
      : _now = now ?? DateTime.now;
  final NotificationStore store;
  final NotificationDelivery delivery;
  final Future<UnreadCounts> Function(NotificationIdentity) load;
  final Future<bool> Function() wifiAvailable;
  final Future<void> Function()? prepare;
  final Future<(String, String)> Function()? versionInfo;
  final void Function()? onCancel;

  /// Persists consecutive network failures so a dead network does not wake the
  /// radio and a headless engine at the full 15-minute cadence.
  final BackgroundBackoffStore? backoff;

  /// Called when nothing can be checked until the user opens the app again
  /// (session expired, signed out, or notifications disabled). The app's
  /// scheduler re-registers the periodic job from `reconcile`.
  final Future<void> Function()? stopSchedule;
  final bool ignoreQuietHours, ignoreForeground, ignoreBackoff;
  final DiagnosticLog diagnostics;
  final Duration deadline;
  final String version, build;
  final DateTime Function() _now;
  final _stopped = Completer<void>();
  bool _cancelled = false;
  bool _finishedRecord = false;
  Future<bool>? _running;
  Future<void> _recordQueue = Future.value();
  BackgroundCheckHandle? _handle;
  var _progress = const BackgroundCheckProgress();
  BackgroundCheckState? _terminal;
  BackgroundCheckReason _reason = BackgroundCheckReason.none;
  BackgroundBackoffState _backoffState = BackgroundBackoffState.none;
  BackgroundBackoffState? _nextBackoffState;
  bool _backoffClamped = false;
  bool _networkFailed = false;
  bool _rateLimitFailed = false;
  int? _localPauseUntilMs;
  String? _epoch;
  final _leases = NotificationLeaseTracker();
  late final int _startedAtMs;

  /// The notification epoch this run checked, once preferences were read.
  String? get checkedEpoch => _epoch;

  static bool stopsSchedule(BackgroundCheckReason reason) =>
      reason == BackgroundCheckReason.sessionExpired ||
      reason == BackgroundCheckReason.signedOut ||
      reason == BackgroundCheckReason.disabled;

  /// Re-checked against freshly read preferences right before the periodic
  /// job is cancelled: if the user signed in again, switched accounts or
  /// re-enabled notifications meanwhile (a new epoch), the job now belongs to
  /// that session and must survive.
  static bool shouldStopSchedule(
          NotificationPreferences current, String? expectedEpoch) =>
      !current.enabled ||
      current.identity == null ||
      (expectedEpoch != null && current.epoch == expectedEpoch);

  /// The unread reader reports a different signed-in account (fingerprint
  /// mismatch) with this copy; the session itself has not expired.
  static bool isAccountChange(FeedException error) =>
      error.displayMessage == Copy.yourAccountHasChanged;

  bool get _active => !_cancelled && _terminal == null;
  void _cancelReader() {
    try {
      onCancel?.call();
    } catch (_) {}
  }

  void cancel() {
    _cancelled = true;
    _cancelReader();
    if (!_stopped.isCompleted) _stopped.complete();
  }

  Future<bool> run() => _running ??= _run();

  BackgroundCheckState? get terminalState => _terminal;
  BackgroundCheckReason get terminalReason => _reason;
  int get notificationsSubmitted => _progress.notificationsSubmitted;
  BackgroundBackoffState get nextBackoffState =>
      _nextBackoffState ?? _backoffState;
  String? get checkRecordId => _handle?.id;

  Future<void> _record(Future<void> Function() work) {
    final next = _recordQueue.then((_) async {
      try {
        await work().timeout(const Duration(seconds: 2));
      } catch (_) {}
    });
    _recordQueue = next;
    return next;
  }

  void _update(BackgroundCheckProgress value) {
    if (!_active) return;
    _progress = _progress.merge(value);
    final handle = _handle;
    if (handle != null)
      unawaited(_record(() => store.updateBackgroundCheck(handle, _progress)));
  }

  Future<void> _finishRecord() async {
    if (_finishedRecord) return;
    final handle = _handle, state = _terminal;
    if (handle != null && state != null) {
      _finishedRecord = true;
      await _record(
          () => store.finishBackgroundCheck(handle, state, _reason, _progress));
    }
  }

  Future<void> _work() async {
    if (!_active) return;
    var version = this.version, build = this.build;
    try {
      if (versionInfo case final get?) {
        (version, build) = await get().timeout(const Duration(seconds: 1));
      }
    } catch (_) {/* Keep unknown rather than assigning another version. */}
    if (!_active) return;
    // Do not hold useful work behind a diagnostic write. If a slow begin lands
    // after timeout, finish that exact handle with the already-final outcome.
    await _record(() async {
      _handle = await store.beginBackgroundCheck(
          version: version, build: build, startedAtMs: _startedAtMs);
      final handle = _handle, state = _terminal;
      if (!_active && !_finishedRecord && handle != null && state != null) {
        _finishedRecord = true;
        try {
          await store.finishBackgroundCheck(handle, state, _reason, _progress);
        } catch (_) {}
      }
    });
    if (!_active) return;
    await _record(() async {
      await prepare?.call();
    });
    if (!_active) return;
    await cancelRetiredNotifications(store, delivery);
    final prefs = await store.read();
    _epoch = prefs.epoch;
    if (!_active) return;
    final backoffStore = backoff;
    if (backoffStore != null) {
      try {
        _backoffState =
            await backoffStore.read().timeout(const Duration(seconds: 1));
      } catch (_) {
        _backoffState = BackgroundBackoffState.none;
      }
      // Backoff from another session is cleared; a wait stretched by a
      // backward clock jump is clamped (and persisted) to the maximum delay.
      _backoffState = _backoffState.forEpoch(prefs.epoch);
      final clamped = _backoffState.clamped(_now().millisecondsSinceEpoch);
      if (!identical(clamped, _backoffState)) {
        _backoffState = clamped;
        _backoffClamped = true;
      }
      if (!_active) return;
    }
    BackgroundCheckReason? skip;
    if (_handle != null && _handle!.epoch != prefs.epoch) {
      skip = BackgroundCheckReason.sessionChanged;
    } else if (!prefs.enabled) {
      skip = BackgroundCheckReason.disabled;
    } else if (prefs.identity == null) {
      skip = BackgroundCheckReason.signedOut;
    } else if (prefs.kinds.isEmpty) {
      skip = BackgroundCheckReason.noCategories;
    } else if (!ignoreForeground &&
        prefs.foregroundUntil > _now().millisecondsSinceEpoch) {
      skip = BackgroundCheckReason.foreground;
    } else if (!ignoreQuietHours &&
        prefs.quietHours &&
        AdaptivePollingPolicy.isInQuietHours(_now().toLocal())) {
      skip = BackgroundCheckReason.quietHours;
    } else if (prefs.wifiOnly && !await wifiAvailable()) {
      skip = BackgroundCheckReason.wifiRequired;
    } else if (!ignoreBackoff &&
        _backoffState.waiting(_now().millisecondsSinceEpoch)) {
      // Network has been failing: stay quiet until the backoff expires.
      skip = _backoffState.rateLimited
          ? BackgroundCheckReason.rateLimited
          : BackgroundCheckReason.network;
    }
    if (!_active) return;
    if (skip != null) {
      _reason = skip;
      return;
    }
    final result = await NotificationSync(store: store, delivery: delivery).run(
        load: load,
        expected: prefs,
        isActive: () => _active,
        leases: _leases,
        onProgress: _update);
    if (!_active) return;
    _progress = _progress.merge(result.progress);
    _reason = result.reason;
  }

  Future<void> _updateBackoff() async {
    final BackgroundBackoffState next;
    if (_rateLimitFailed) {
      next = _backoffState.rateLimitFailed(_now().millisecondsSinceEpoch,
          epoch: _epoch ?? _handle?.epoch);
    } else if (_localPauseUntilMs case final localUntil?) {
      final deferred = _backoffState.deferUntil(
          localUntil, _now().millisecondsSinceEpoch,
          epoch: _epoch ?? _handle?.epoch);
      if (deferred.retryAtMs <= _now().millisecondsSinceEpoch &&
          _backoffState.isIdle) {
        return;
      }
      next = deferred;
    } else if (_networkFailed) {
      next = _backoffState.failed(_now().millisecondsSinceEpoch,
          epoch: _epoch ?? _handle?.epoch);
    } else if (_terminal == BackgroundCheckState.checked &&
        !_backoffState.isIdle) {
      next = BackgroundBackoffState.none;
    } else if (_backoffClamped) {
      next = _backoffState;
    } else {
      return;
    }
    _nextBackoffState = next;
    final backoffStore = backoff;
    if (backoffStore == null) return;
    try {
      await backoffStore.write(next).timeout(const Duration(milliseconds: 500));
    } catch (_) {}
  }

  Future<void> _stopScheduleIfIdle() async {
    final stop = stopSchedule;
    if (stop == null || !stopsSchedule(_reason)) return;
    try {
      final current = await store.read().timeout(const Duration(seconds: 1));
      if (!shouldStopSchedule(current, _epoch)) return;
    } catch (_) {
      // Unknown state: keep the job; the worst case is one more quiet wake.
      return;
    }
    try {
      await stop().timeout(const Duration(seconds: 1));
    } catch (_) {}
  }

  Future<bool> _run() async {
    _startedAtMs = _now().millisecondsSinceEpoch;
    final span = diagnostics.begin(DiagnosticEvent.notificationCheck,
        target: DiagnosticTarget.background);
    var completed = true;
    try {
      await Future.any<void>([
        runNotificationWithinBudget(_work, () {
          _cancelled = true;
          _cancelReader();
        }, deadline: deadline),
        _stopped.future.then<void>((_) => throw const _BackgroundStopped()),
      ]);
      _terminal = _progress.readSucceeded &&
              _progress.persisted &&
              _reason != BackgroundCheckReason.sessionChanged
          ? BackgroundCheckState.checked
          : BackgroundCheckState.skipped;
      span.finish(_terminal == BackgroundCheckState.checked
          ? DiagnosticOutcome.succeeded
          : DiagnosticOutcome.empty);
    } on _BackgroundStopped {
      _terminal = BackgroundCheckState.cancelled;
      span.finish(DiagnosticOutcome.cancelled);
      completed = false;
    } on TimeoutException {
      _networkFailed = true;
      _terminal = BackgroundCheckState.timedOut;
      span.finish(DiagnosticOutcome.timedOut);
      completed = false;
    } on FeedException catch (error) {
      if (error.rateLimited) {
        _terminal = BackgroundCheckState.failed;
        _reason = BackgroundCheckReason.rateLimited;
        if (error.localPauseUntilMs != null) {
          _localPauseUntilMs = error.localPauseUntilMs;
        } else {
          _rateLimitFailed = true;
        }
        span.finish(DiagnosticOutcome.failed);
      } else if (isAccountChange(error)) {
        // Another account is signed in now: its schedule is not ours to stop.
        _terminal = BackgroundCheckState.skipped;
        _reason = BackgroundCheckReason.sessionChanged;
        span.finish(DiagnosticOutcome.empty);
      } else {
        final expired = error.needsSession;
        _terminal = BackgroundCheckState.failed;
        _reason = expired
            ? BackgroundCheckReason.sessionExpired
            : BackgroundCheckReason.network;
        _networkFailed = !expired;
        span.finish(expired
            ? DiagnosticOutcome.needsSession
            : DiagnosticOutcome.failed);
      }
    } on SocketException {
      _networkFailed = true;
      _terminal = BackgroundCheckState.failed;
      _reason = BackgroundCheckReason.network;
      span.finish(DiagnosticOutcome.failed);
    } catch (_) {
      _terminal = BackgroundCheckState.failed;
      _reason = BackgroundCheckReason.unavailable;
      span.finish(DiagnosticOutcome.unavailable);
    } finally {
      // An abandoned sync (timeout / OS stop) must not keep the lease past
      // this run: the store is closed right after we return.
      await _leases.close();
      await _finishRecord();
      await _recordQueue.timeout(const Duration(seconds: 2), onTimeout: () {});
      await _updateBackoff();
      await _stopScheduleIfIdle();
    }
    return completed;
  }
}
