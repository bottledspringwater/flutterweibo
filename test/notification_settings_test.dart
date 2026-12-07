import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/notifications/notification_store.dart';
import 'package:flutterweibo/messages/notifications/notification_types.dart';
import 'package:flutterweibo/messages/notifications/notification_settings.dart';

class _Permission implements NotificationDelivery {
  bool allowed = false;
  int requests = 0;
  @override
  Future<bool> granted() async => allowed;
  @override
  Future<bool> requestPermission() async {
    requests++;
    return allowed;
  }

  @override
  Future<void> cancel(int id) async {}
  @override
  Future<bool> sendTestNotification() async => false;
  @override
  Future<void> show(NotificationNotice notice) async {}
}

void main() {
  test(
      'settings request permission only on enable and persist category choices after disabling',
      () async {
    final dir = await Directory.systemTemp.createTemp('notification-settings-');
    final store = NotificationStore(path: '${dir.path}/state.db');
    addTearDown(() async {
      await store.close();
      await dir.delete(recursive: true);
    });
    final permission = _Permission();
    var schedules = 0;
    final settings = NotificationSettings(
        store: store,
        delivery: permission,
        onChanged: () async {
          schedules++;
        });
    addTearDown(settings.dispose);
    await settings.refresh();
    expect(permission.requests, 0);
    expect(settings.preferences!.enabled, false);
    await expectLater(settings.setEnabled(true),
        throwsA(isA<NotificationPermissionDenied>()));
    expect((await store.read()).enabled, false);
    expect(schedules, 0);
    permission.allowed = true;
    await settings.setEnabled(true);
    await settings.setKind(NotificationKind.likes, false);
    await settings.setWifiOnly(true);
    await settings.setEnabled(false);
    final saved = await store.read();
    expect(saved.enabled, false);
    expect(saved.kinds, isNot(contains(NotificationKind.likes)));
    expect(saved.wifiOnly, true);
    expect(permission.requests, 2);
    expect(schedules, 4);
  });
}
