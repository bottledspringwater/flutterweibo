import 'dart:async';
import 'dart:ui' show Locale;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:workmanager/workmanager.dart';
import '../../l10n/app_localizations.dart';
import 'notification_types.dart';
import 'notification_background.dart';
import 'notification_keepalive_bridge.dart';

const notificationWorkName = 'com.flutterweibo.app.messageRefresh';

abstract class NotificationScheduler {
  Future<void> initialize();
  Future<void> reconcile(NotificationPreferences prefs);
}

class SystemNotificationScheduler implements NotificationScheduler {
  SystemNotificationScheduler({
    NotificationKeepAliveBridge? keepAlive,
    bool Function()? isForeground,
  })  : _keepAlive = keepAlive ?? NotificationKeepAliveBridge.instance,
        _isForeground = isForeground;

  final NotificationKeepAliveBridge _keepAlive;
  final bool Function()? _isForeground;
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
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    const settingsChannel = MethodChannel('weibo/notification_settings');
    if (ios) {
      await settingsChannel.invokeMethod<void>(
          'setBackgroundRefreshEnabled', enabled);
    }
    await _reconcileWork(prefs, enabled, ios, settingsChannel);
    if (!ios) {
      final language = prefs.language == 'system'
          ? PlatformDispatcher.instance.locale.languageCode
          : prefs.language;
      final strings = lookupAppLocalizations(
        Locale(language == 'zh' ? 'zh' : 'en'),
      );
      try {
        await _keepAlive
            .sync(
                enabled: prefs.keepAlive,
                active: enabled && prefs.keepAlive,
                title: strings.keepAliveNotificationTitle,
                subtitle: strings.keepAliveNotificationSubtitle,
                appInForeground: _isForeground?.call() ?? false)
            .timeout(const Duration(seconds: 2));
      } catch (_) {
        // The periodic job remains available when keepalive cannot start.
      }
    }
  }

  Future<void> _reconcileWork(NotificationPreferences prefs, bool enabled,
      bool ios, MethodChannel settingsChannel) async {
    final configuration = (enabled, prefs.wifiOnly);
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
    final policy = pending && _configuration == null
        ? ExistingPeriodicWorkPolicy.keep
        : ExistingPeriodicWorkPolicy.update;
    await Workmanager().registerPeriodicTask(
        notificationWorkName, notificationWorkName,
        frequency: const Duration(minutes: 15),
        initialDelay: const Duration(minutes: 5),
        existingWorkPolicy: policy,
        constraints: Constraints(
            networkType:
                prefs.wifiOnly ? NetworkType.unmetered : NetworkType.connected,
            requiresBatteryNotLow: false));
    _configuration = configuration;
  }
}
