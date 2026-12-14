import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/notifications/adaptive_polling_policy.dart';
import 'package:flutterweibo/messages/notifications/background_backoff.dart';

void main() {
  test('quiet hours use local calendar boundaries', () {
    expect(AdaptivePollingPolicy.isInQuietHours(DateTime(2026, 12, 31, 0, 59)),
        isFalse);
    expect(AdaptivePollingPolicy.isInQuietHours(DateTime(2026, 12, 31, 1)),
        isTrue);
    expect(AdaptivePollingPolicy.isInQuietHours(DateTime(2026, 12, 31, 7, 59)),
        isTrue);
    expect(AdaptivePollingPolicy.isInQuietHours(DateTime(2026, 12, 31, 8)),
        isFalse);
    expect(AdaptivePollingPolicy.nextQuietHoursEnd(DateTime(2026, 12, 31, 7)),
        DateTime(2026, 12, 31, 8));
    expect(AdaptivePollingPolicy.nextQuietHoursEnd(DateTime(2026, 12, 31, 8)),
        DateTime(2027, 1, 1, 8));
  });

  test('idle interval increases at each pair of empty checks', () {
    expect(
        List.generate(
            8, (empty) => AdaptivePollingPolicy.idleInterval(empty).inMinutes),
        [2, 2, 3, 3, 5, 5, 10, 10]);
  });

  Duration delay(DateTime now,
          {bool quiet = true,
          int empty = 0,
          BackgroundBackoffState backoff = BackgroundBackoffState.none}) =>
      AdaptivePollingPolicy.nextDelay(
          localNow: now,
          quietHoursEnabled: quiet,
          consecutiveEmpty: empty,
          backoff: backoff);

  test('a poll landing in quiet hours waits until 08:00', () {
    expect(delay(DateTime(2026, 12, 14, 0, 59)),
        const Duration(hours: 7, minutes: 1));
    expect(delay(DateTime(2026, 12, 14, 4)), const Duration(hours: 4));
    expect(delay(DateTime(2026, 12, 14, 4), quiet: false, empty: 6),
        const Duration(minutes: 10));
  });

  test('quiet hours use the candidate calendar day and the eight-hour cap', () {
    expect(delay(DateTime(2026, 12, 14, 7, 59)), const Duration(hours: 8));
    final now = DateTime(2026, 12, 14, 23, 50);
    expect(
        delay(now,
            backoff: BackgroundBackoffState(
                retryAtMs: now
                    .add(const Duration(minutes: 80))
                    .millisecondsSinceEpoch)),
        const Duration(hours: 8));
  });

  test(
      'an active backoff takes precedence over idle and has a two-minute floor',
      () {
    final now = DateTime(2026, 12, 14, 12);
    BackgroundBackoffState backoff(Duration remaining) =>
        BackgroundBackoffState(
            retryAtMs: now.add(remaining).millisecondsSinceEpoch);
    expect(delay(now, empty: 6, backoff: backoff(const Duration(seconds: 30))),
        const Duration(minutes: 2));
    expect(delay(now, backoff: backoff(const Duration(minutes: 30))),
        const Duration(minutes: 30));
    expect(delay(now, empty: 4, backoff: backoff(const Duration(seconds: -1))),
        const Duration(minutes: 5));
  });
}
