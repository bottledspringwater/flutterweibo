import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/notifications/notification_background.dart';

void main() {
  test('the worker deadline includes stalled preflight, not only HTTP',
      () async {
    final preflight = Completer<void>();
    var cancelled = false;
    await expectLater(
        runNotificationWithinBudget(
            () => preflight.future, () => cancelled = true,
            deadline: const Duration(milliseconds: 1)),
        throwsA(isA<TimeoutException>()));
    expect(cancelled, true);
    preflight.complete();
  });
}
