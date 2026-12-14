import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workmanager/workmanager.dart';
import 'package:flutterweibo/messages/notifications/notification_scheduler.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';

class _Work extends WorkmanagerPlatform {
  int registrations = 0, cancellations = 0;
  final registeredConstraints = <Constraints?>[];

  @override
  Future<bool> isScheduledByUniqueName(String uniqueName) async =>
      registrations > 0;
  @override
  Future<void> initialize(Function callbackDispatcher,
      {bool isInDebugMode = false}) async {}
  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    cancellations++;
  }

  @override
  Future<void> registerPeriodicTask(String uniqueName, String taskName,
      {Duration? frequency,
      Duration? flexInterval,
      Map<String, dynamic>? inputData,
      Duration? initialDelay,
      Constraints? constraints,
      ExistingPeriodicWorkPolicy? existingWorkPolicy,
      BackoffPolicy? backoffPolicy,
      Duration? backoffPolicyDelay,
      String? tag,
      ForegroundServiceConfig? foregroundServiceConfig}) async {
    registrations++;
    registeredConstraints.add(constraints);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Android keeps network constraints without requiring battery not low',
      () async {
    Workmanager();
    final previous = WorkmanagerPlatform.instance;
    final work = _Work();
    WorkmanagerPlatform.instance = work;
    addTearDown(() => WorkmanagerPlatform.instance = previous);
    const prefs = NotificationPreferences(
        epoch: 'a',
        idBase: 8,
        enabled: true,
        identity:
            NotificationIdentity(uid: '1', fingerprint: 'fp', userAgent: 'a'));
    final scheduler = SystemNotificationScheduler();
    await scheduler.reconcile(prefs.copy(wifiOnly: false));
    await scheduler.reconcile(prefs.copy(wifiOnly: true));
    expect(work.registeredConstraints.map((c) => c?.networkType),
        [NetworkType.connected, NetworkType.unmetered]);
    expect(work.registeredConstraints.map((c) => c?.requiresBatteryNotLow),
        [false, false]);
  });

  test(
      'iOS reconciliation preserves pending deadline across lifecycle and cold starts',
      () async {
    Workmanager();
    final previous = WorkmanagerPlatform.instance;
    final work = _Work();
    WorkmanagerPlatform.instance = work;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    const channel = MethodChannel('weibo/notification_settings');
    var pending = true;
    final refreshEligibility = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setBackgroundRefreshEnabled') {
        refreshEligibility.add(call.arguments as bool);
        return null;
      }
      expect(call.method, 'isScheduled');
      return pending;
    });
    addTearDown(() {
      WorkmanagerPlatform.instance = previous;
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    const prefs = NotificationPreferences(
        epoch: 'a',
        idBase: 8,
        enabled: true,
        identity:
            NotificationIdentity(uid: '1', fingerprint: 'fp', userAgent: 'a'));
    final scheduler = SystemNotificationScheduler();
    await scheduler.reconcile(prefs);
    await scheduler.reconcile(prefs);
    await SystemNotificationScheduler().reconcile(prefs);
    expect(work.registrations, 0);
    pending = false;
    await scheduler.reconcile(prefs);
    expect(work.registrations, 1);
    await scheduler.reconcile(prefs.copy(enabled: false));
    expect(work.cancellations, 1);
    expect(refreshEligibility, [true, true, true, true, false]);
  });
}
