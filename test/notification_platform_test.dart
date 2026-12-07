import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_runtime.dart';
import 'notification_runtime_test.dart' show TestScheduler;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutterweibo/l10n/app_localizations_en.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/notification_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final calls = <MethodCall>[];
  late bool permitted, allowRequest;
  setUp(() {
    calls.clear();
    permitted = true;
    allowRequest = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'getNotificationAppLaunchDetails')
        return {'notificationLaunchedApp': false};
      if (call.method == 'deleteNotificationChannel' &&
          call.arguments == 'weibo_messages_comments') {
        throw PlatformException(code: 'delete_failed');
      }
      if (call.method == 'checkPermissions') return {'isEnabled': permitted};
      if (call.method == 'areNotificationsEnabled') return permitted;
      if (call.method == 'requestNotificationsPermission' ||
          call.method == 'requestPermissions') return allowRequest;
      return true;
    });
  });
  for (final target in [TargetPlatform.android, TargetPlatform.iOS]) {
    test('$target test notification has high visibility and no tap payload',
        () async {
      debugDefaultTargetPlatformOverride = target;
      if (target == TargetPlatform.android) {
        AndroidFlutterLocalNotificationsPlugin.registerWith();
      } else {
        IOSFlutterLocalNotificationsPlugin.registerWith();
      }
      final platform =
          NotificationPlatform(localizations: () async => AppLocalizationsEn());
      permitted = false;
      allowRequest = false;
      expect(await platform.sendTestNotification(), isFalse);
      expect(calls.where((c) => c.method == 'show'), isEmpty);
      allowRequest = true;
      expect(await platform.sendTestNotification(), isTrue);
      expect(
          calls.where((c) =>
              c.method ==
              (target == TargetPlatform.android
                  ? 'requestNotificationsPermission'
                  : 'requestPermissions')),
          hasLength(2));
      final args =
          calls.singleWhere((c) => c.method == 'show').arguments as Map;
      expect(args['id'], 0x7fffffff);
      expect(args['payload'], anyOf(isNull, isEmpty));
      final details = args['platformSpecifics'] as Map;
      if (target == TargetPlatform.android) {
        expect(details['channelId'], 'weibo_messages_v2_test');
        expect(details['importance'], Importance.high.value);
        expect(details['priority'], Priority.high.value);
        expect(details['autoCancel'], isTrue);
      } else {
        expect(details['presentAlert'], isTrue);
        expect(details['presentBanner'], isTrue);
        expect(details['presentList'], isTrue);
        expect(details['presentSound'], isTrue);
        expect(details['presentBadge'], isFalse);
      }
    });
  }
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  test('battery optimization controls are Android only', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    const settingsChannel = MethodChannel('weibo/notification_settings');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(settingsChannel, (call) async {
      fail('Unexpected native call: ${call.method}');
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(settingsChannel, null));
    expect(await NotificationPlatform.ignoringBatteryOptimizations(), isNull);
    await NotificationPlatform.openBatteryOptimizationSettings();
  });
  test('cold launch tap survives an unavailable background scheduler',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    final dir = await Directory.systemTemp.createTemp('notification-cold-');
    final store = NotificationStore(path: '${dir.path}/state.db');
    await store.bind(const NotificationIdentity(
        uid: '1', fingerprint: 'fp', userAgent: 'a'));
    await store.setEnabled(true);
    final prefs = await store.read();
    final payload =
        NotificationTap(prefs.epoch, NotificationKind.comments, version: 9)
            .encode();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getNotificationAppLaunchDetails')
        return {
          'notificationLaunchedApp': true,
          'notificationResponse': {
            'payload': payload,
            'notificationResponseType': 0
          }
        };
      if (call.method == 'checkPermissions') return {'isEnabled': true};
      return true;
    });
    final runtime = NotificationRuntime(
        store: store,
        delivery: NotificationPlatform(
            localizations: () async => AppLocalizationsEn()),
        scheduler: _UnavailableScheduler());
    addTearDown(() async {
      await runtime.dispose();
      await dir.delete(recursive: true);
    });
    await runtime.initialize();
    expect(runtime.pendingTap.value?.kind, NotificationKind.comments);
    expect(await runtime.takeTap(verifiedUid: '1', verifiedFingerprint: 'fp'),
        isNotNull);
  });
  test(
      'iOS initialization is silent and permission is requested only explicitly',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    final platform =
        NotificationPlatform(localizations: () async => AppLocalizationsEn());
    await platform.initialize();
    final settings =
        calls.singleWhere((c) => c.method == 'initialize').arguments as Map;
    expect(settings['requestAlertPermission'], false);
    expect(settings['requestSoundPermission'], false);
    expect(calls.where((c) => c.method == 'requestPermissions'), isEmpty);
    expect(await platform.requestPermission(), true);
    expect(calls.where((c) => c.method == 'requestPermissions'), hasLength(1));
  });
  test(
      'notification payload is bounded routing data and Android requests normal notification permission',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final platform =
        NotificationPlatform(localizations: () async => AppLocalizationsEn());
    await platform.initialize();
    await platform.requestPermission();
    final notice = NotificationNotice(
        epoch: 'a' * 32,
        kind: NotificationKind.comments,
        id: 12,
        count: 3,
        version: 4);
    await platform.show(notice);
    final args = calls.singleWhere((c) => c.method == 'show').arguments as Map;
    final android = (args['platformSpecifics'] as Map);
    expect(android['channelId'], 'weibo_messages_v2_comments');
    expect(android['importance'], Importance.high.value);
    expect(android['priority'], Priority.high.value);
    expect(
        calls
            .where((c) => c.method == 'deleteNotificationChannel')
            .map((c) => c.arguments),
        NotificationKind.values.map((kind) => 'weibo_messages_${kind.name}'));
    expect(args['payload'], isNot(contains('credential')));
    expect(NotificationTap.parse(args['payload'])!.kind,
        NotificationKind.comments);
    expect(calls.where((c) => c.method == 'requestNotificationsPermission'),
        hasLength(1));
    expect(NotificationTap.parse('https://example.com'), isNull);
    expect(NotificationTap.parse('x' * 300), isNull);
  });
}

class _UnavailableScheduler extends TestScheduler {
  @override
  Future<void> reconcile(NotificationPreferences prefs) async =>
      throw StateError('Native unavailable');
}
