import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:workmanager/workmanager.dart';
import 'notification_types.dart';
import 'notification_background.dart';

const notificationWorkName = 'com.flutterweibo.app.messageRefresh';

abstract class NotificationScheduler {
  Future<void> initialize();
  Future<void> reconcile(NotificationPreferences prefs);
}

class SystemNotificationScheduler implements NotificationScheduler {
  Future<void>? _initializing;
  Future<void> _changes = Future.value();
  (bool, bool)? _configuration;
  @override
  Future<void> initialize() => _initializing ??= Workmanager()
          .initialize(notificationCallbackDispatcher)
          .catchError((Object error) {
        _initializing = null;
        throw error;
      });
  @override
  Future<void> reconcile(NotificationPreferences prefs) {
    final work = _changes.then((_) => _reconcile(prefs));
    _changes = work.catchError((Object _) {});
    return work;
  }

  Future<void> _reconcile(NotificationPreferences prefs) async {
    await initialize();
    final enabled =
        prefs.enabled && prefs.identity != null && prefs.kinds.isNotEmpty;
    final configuration = (enabled, prefs.wifiOnly);
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    const settingsChannel = MethodChannel('weibo/notification_settings');
    if (ios) {
      await settingsChannel.invokeMethod<void>(
          'setBackgroundRefreshEnabled', enabled);
    }
    if (!enabled) {
      await Workmanager().cancelByUniqueName(notificationWorkName);
      _configuration = configuration;
      return;
    }
    final pending = ios
        ? await settingsChannel.invokeMethod<bool>('isScheduled') ?? false
        : await Workmanager().isScheduledByUniqueName(notificationWorkName);
    // iOS has no OS constraints for this refresh job; Wi-Fi is checked by
    // the worker. Preserve an existing request's earliestBeginDate.
    if (pending && (ios || _configuration == configuration)) return;
    await Workmanager().registerPeriodicTask(
        notificationWorkName, notificationWorkName,
        frequency: const Duration(minutes: 15),
        initialDelay: const Duration(minutes: 5),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        constraints: Constraints(
            networkType:
                prefs.wifiOnly ? NetworkType.unmetered : NetworkType.connected,
            requiresBatteryNotLow: false));
    _configuration = configuration;
  }
}
