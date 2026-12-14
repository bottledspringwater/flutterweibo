import 'background_backoff.dart';

class AdaptivePollingPolicy {
  static const quietStartHour = 1;
  static const quietEndHour = 8;
  static const _minDelay = Duration(minutes: 2);
  static const _maxDelay = Duration(hours: 8);

  static bool isInQuietHours(DateTime localNow) =>
      localNow.hour >= quietStartHour && localNow.hour < quietEndHour;

  static DateTime nextQuietHoursEnd(DateTime localNow) => DateTime(
      localNow.year,
      localNow.month,
      localNow.day + (localNow.hour < quietEndHour ? 0 : 1),
      quietEndHour);

  static Duration idleInterval(int consecutiveEmpty) =>
      switch (consecutiveEmpty) {
        < 2 => _minDelay,
        < 4 => const Duration(minutes: 3),
        < 6 => const Duration(minutes: 5),
        _ => const Duration(minutes: 10),
      };

  static Duration nextDelay({
    required DateTime localNow,
    required bool quietHoursEnabled,
    required int consecutiveEmpty,
    required BackgroundBackoffState backoff,
  }) {
    final nowMs = localNow.millisecondsSinceEpoch;
    var delay = backoff.waiting(nowMs)
        ? Duration(milliseconds: backoff.retryAtMs - nowMs)
        : idleInterval(consecutiveEmpty);
    if (delay < _minDelay) delay = _minDelay;
    if (quietHoursEnabled) {
      final candidate = localNow.add(delay);
      if (isInQuietHours(localNow) || isInQuietHours(candidate)) {
        delay = nextQuietHoursEnd(candidate).difference(localNow);
      }
    }
    if (delay < _minDelay) return _minDelay;
    if (delay > _maxDelay) return _maxDelay;
    return delay;
  }
}
