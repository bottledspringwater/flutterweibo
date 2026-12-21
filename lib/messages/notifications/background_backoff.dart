import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Consecutive background network failures and the earliest time the next
/// background check may touch the network again.
///
/// [epoch] ties the backoff to the notification epoch that produced it: a
/// sign-in, account switch or re-enable rotates the epoch, which clears any
/// backoff left over from the previous session.
class BackgroundBackoffState {
  const BackgroundBackoffState(
      {this.failures = 0,
      this.retryAtMs = 0,
      this.epoch,
      this.rateLimited = false});
  final int failures, retryAtMs;
  final String? epoch;
  final bool rateLimited;
  static const none = BackgroundBackoffState();
  bool get isIdle => failures == 0 && retryAtMs == 0;

  /// The periodic job fires every 15 minutes. The first failure keeps that
  /// cadence (one minute of slack), then waits 30, 60 and finally 120 minutes.
  static const period = Duration(minutes: 15);
  static const slack = Duration(minutes: 1);
  static const maxDelay = Duration(hours: 2);

  BackgroundBackoffState failed(int nowMs, {String? epoch}) {
    final next = failures + 1;
    final factor = 1 << (next - 1).clamp(0, 6);
    var delay = period * factor - slack;
    if (delay > maxDelay) delay = maxDelay;
    return BackgroundBackoffState(
        failures: next,
        retryAtMs: nowMs + delay.inMilliseconds,
        epoch: epoch ?? this.epoch);
  }

  /// Inherit a scheduler pause without counting a new server rejection.
  BackgroundBackoffState deferUntil(int untilMs, int nowMs, {String? epoch}) {
    final limit = nowMs + maxDelay.inMilliseconds;
    final target = untilMs > limit ? limit : untilMs;
    final nextRetry = target > retryAtMs ? target : retryAtMs;
    return BackgroundBackoffState(
        failures: failures,
        retryAtMs: nextRetry,
        epoch: epoch ?? this.epoch,
        rateLimited: rateLimited || nextRetry > nowMs);
  }

  BackgroundBackoffState rateLimitFailed(int nowMs, {String? epoch}) {
    final delay = const Duration(minutes: 30) * (1 << failures.clamp(0, 4));
    return BackgroundBackoffState(
        failures: failures + 1,
        retryAtMs: nowMs + (delay > maxDelay ? maxDelay : delay).inMilliseconds,
        epoch: epoch ?? this.epoch,
        rateLimited: true);
  }

  /// A backoff persisted for another epoch (or by a build that did not record
  /// one) belongs to an earlier session and is treated as cleared.
  BackgroundBackoffState forEpoch(String epoch) =>
      this.epoch == epoch ? this : none;

  /// A backward wall-clock jump (NTP correction, manual change) can leave
  /// `retryAtMs` far in the future. No legitimate wait exceeds [maxDelay], so
  /// clamp the remaining wait to it.
  BackgroundBackoffState clamped(int nowMs) {
    final limit = nowMs + maxDelay.inMilliseconds;
    return retryAtMs > limit
        ? BackgroundBackoffState(
            failures: failures,
            retryAtMs: limit,
            epoch: epoch,
            rateLimited: rateLimited)
        : this;
  }

  bool waiting(int nowMs) => clamped(nowMs).retryAtMs > nowMs;
}

abstract class BackgroundBackoffStore {
  Future<BackgroundBackoffState> read();
  Future<void> write(BackgroundBackoffState state);
}

class MemoryBackgroundBackoffStore implements BackgroundBackoffStore {
  MemoryBackgroundBackoffStore([this.state = BackgroundBackoffState.none]);
  BackgroundBackoffState state;
  @override
  Future<BackgroundBackoffState> read() async => state;
  @override
  Future<void> write(BackgroundBackoffState value) async => state = value;
}

const backgroundBackoffFileName = 'weibo-notification-backoff.json';

/// A tiny JSON file next to the background diagnostics. It needs no schema
/// change in the notification database.
class FileBackgroundBackoffStore implements BackgroundBackoffStore {
  FileBackgroundBackoffStore(this._file);

  /// The file shared by the background worker and the foreground runtime.
  /// Without a support directory (tests, missing plugin) [fallback] decides
  /// where to keep it; with no fallback the store fails and callers ignore it.
  factory FileBackgroundBackoffStore.standard(
          {Directory Function()? fallback}) =>
      FileBackgroundBackoffStore(() async {
        Directory dir;
        try {
          dir = await getApplicationSupportDirectory();
        } catch (_) {
          if (fallback == null) rethrow;
          dir = fallback();
        }
        return File('${dir.path}/$backgroundBackoffFileName');
      });

  final FutureOr<File> Function() _file;

  @override
  Future<BackgroundBackoffState> read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return BackgroundBackoffState.none;
      final json = jsonDecode(await file.readAsString());
      if (json is Map &&
          json['failures'] is int &&
          json['retryAtMs'] is int &&
          (json['failures'] as int) >= 0) {
        final epoch = json['epoch'];
        return BackgroundBackoffState(
            failures: json['failures'] as int,
            retryAtMs: json['retryAtMs'] as int,
            epoch: epoch is String ? epoch : null,
            rateLimited: json['rateLimited'] == true);
      }
    } catch (_) {}
    return BackgroundBackoffState.none;
  }

  @override
  Future<void> write(BackgroundBackoffState state) async {
    final file = await _file();
    if (state.isIdle) {
      if (await file.exists()) await file.delete();
      return;
    }
    await file.writeAsString(
        jsonEncode({
          'failures': state.failures,
          'retryAtMs': state.retryAtMs,
          'rateLimited': state.rateLimited,
          if (state.epoch != null) 'epoch': state.epoch,
        }),
        flush: true);
  }
}
