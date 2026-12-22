import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workmanager/workmanager.dart';
import 'package:flutterweibo/messages/notifications/notification_keepalive_bridge.dart';
import 'package:flutterweibo/messages/notifications/notification_scheduler.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';

class _Work extends WorkmanagerPlatform {
  int registrations = 0, cancellations = 0;
  final existingPolicies = <ExistingPeriodicWorkPolicy?>[];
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
    existingPolicies.add(existingWorkPolicy);
    registeredConstraints.add(constraints);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Android keeps pending work on cold start and updates Wi-Fi changes',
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
    await SystemNotificationScheduler().reconcile(prefs.copy(wifiOnly: false));
    final cold = SystemNotificationScheduler();
    await cold.reconcile(prefs.copy(wifiOnly: false));
    await cold.reconcile(prefs.copy(wifiOnly: true));
    expect(work.existingPolicies, [
      ExistingPeriodicWorkPolicy.update,
      ExistingPeriodicWorkPolicy.keep,
      ExistingPeriodicWorkPolicy.update,
    ]);
  });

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

  test('Android syncs keepalive after cancel, register and existing work',
      () async {
    Workmanager();
    final previous = WorkmanagerPlatform.instance;
    final work = _Work();
    WorkmanagerPlatform.instance = work;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const keepAliveChannel = MethodChannel('weibo/notification_keepalive');
    const settingsChannel = MethodChannel('weibo/notification_settings');
    final calls = <MethodCall>[];
    final workAtSync = <(int, int)>[];
    final settingsCalls = <MethodCall>[];
    messenger.setMockMethodCallHandler(keepAliveChannel, (call) async {
      calls.add(call);
      workAtSync.add((work.registrations, work.cancellations));
      return true;
    });
    messenger.setMockMethodCallHandler(settingsChannel, (call) async {
      settingsCalls.add(call);
      return null;
    });
    addTearDown(() {
      WorkmanagerPlatform.instance = previous;
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(keepAliveChannel, null);
      messenger.setMockMethodCallHandler(settingsChannel, null);
    });
    var foreground = true;
    final scheduler =
        SystemNotificationScheduler(isForeground: () => foreground);
    const prefs = NotificationPreferences(
        epoch: 'a',
        idBase: 8,
        enabled: true,
        keepAlive: true,
        language: 'zh',
        identity:
            NotificationIdentity(uid: '1', fingerprint: 'fp', userAgent: 'a'));
    await scheduler.reconcile(prefs);
    foreground = false;
    await scheduler.reconcile(prefs.copy(language: 'en'));
    await scheduler.reconcile(prefs.copy(enabled: false));
    expect(workAtSync, [(1, 0), (1, 0), (1, 1)]);
    expect(calls.map((call) => call.method), ['sync', 'sync', 'sync']);
    expect(calls.map((call) => call.arguments['enabled']), [true, true, false]);
    expect(calls.map((call) => call.arguments['active']), [true, true, false]);
    expect(calls.map((call) => call.arguments['appInForeground']),
        [true, false, false]);
    expect(calls.first.arguments['title'], matches(RegExp(r'[一-龥]')));
    expect(calls[1].arguments['title'], matches(RegExp(r'^[A-Za-z]')));
    expect(settingsCalls, isEmpty);
    messenger.setMockMethodCallHandler(keepAliveChannel, null);
    await scheduler.reconcile(prefs);
    expect(work.registrations, 2);
  });

  test('keepalive bridge reads Android service status and lifecycle methods',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('test/notification_keepalive');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'getStatus' => {
            'isRunning': true,
            'hasAutoStartSettings': true,
            'nextCheckAtWallMs': 123,
            'lastCheckAtWallMs': 45,
            'lastTrigger': 'alarm',
          },
        'openAutoStartSettings' => true,
        _ => null,
      };
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    final bridge = NotificationKeepAliveBridge(channel: channel);
    final status = await bridge.getStatus();
    expect((status.running, status.hasAutoStart), (true, true));
    expect((status.nextCheckAtMs, status.lastCheckAtMs, status.lastTrigger),
        (123, 45, 'alarm'));
    expect(await bridge.openAutoStartSettings(), isTrue);
    await bridge.setAppForeground(true);
    await bridge.stop();
    expect(calls.map((call) => call.method),
        ['getStatus', 'openAutoStartSettings', 'setAppForeground', 'stop']);
    expect(calls[2].arguments, isTrue);
    messenger.setMockMethodCallHandler(channel, null);
    final missing = await bridge.getStatus();
    expect((missing.running, missing.hasAutoStart), (false, false));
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
