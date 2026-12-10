import 'dart:io';
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:workmanager/workmanager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../diagnostics/diagnostic_log.dart';
import '../../l10n/app_language.dart';
import '../../l10n/app_localizations.dart';
import 'notification_store.dart';
import 'notification_platform.dart';
import 'notification_scheduler.dart' show notificationWorkName;
import 'notification_unread_reader.dart';
import 'notification_background_runner.dart';
import 'background_backoff.dart';
export 'notification_background_runner.dart' show runNotificationWithinBudget;

Future<AppLocalizations> notificationLocalizations(
    NotificationStore store) async {
  final selection = (await store.read()).language;
  return lookupAppLocalizations(selection == 'system'
      ? resolveAppLocale(PlatformDispatcher.instance.locale)
      : Locale(selection));
}

@pragma('vm:entry-point')
void notificationCallbackDispatcher() {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  NotificationBackgroundRunner? activeRunner;
  Workmanager().executeTask((task, input) async {
    final store = NotificationStore();
    final delivery = NotificationPlatform(
        localizations: () => notificationLocalizations(store));
    final reader = NotificationUnreadReader();
    var stopSchedule = false;
    Directory backoffDir;
    try {
      backoffDir = await getApplicationSupportDirectory();
    } catch (_) {
      backoffDir = Directory.systemTemp;
    }
    final runner = activeRunner = NotificationBackgroundRunner(
        store: store,
        delivery: delivery,
        load: (identity) async {
          final prefs = await store.read();
          return reader.read(identity, enabledKinds: prefs.kinds);
        },
        diagnostics: DiagnosticLog.app,
        onCancel: reader.close,
        backoff: FileBackgroundBackoffStore(() => File(
            '${backoffDir.path}/weibo-notification-backoff.json')),
        // Cancelling here would tear down this very task before diagnostics
        // are flushed, so the cancel happens in `finally`.
        stopSchedule: () async => stopSchedule = true,
        wifiAvailable: () async => (await Connectivity().checkConnectivity())
            .contains(ConnectivityResult.wifi),
        versionInfo: () async {
          final info = await PackageInfo.fromPlatform();
          return (info.version, info.buildNumber);
        },
        prepare: () async {
          final cache = await getApplicationCacheDirectory();
          await DiagnosticLog.app
              .attach(File('${cache.path}/weibo-diagnostics-background.json'));
        });
    try {
      return await runner.run();
    } finally {
      reader.close();
      if (identical(activeRunner, runner)) activeRunner = null;
      try {
        await DiagnosticLog.app.flush().timeout(const Duration(seconds: 2));
      } catch (_) {}
      try {
        await store.close().timeout(const Duration(seconds: 2));
      } catch (_) {}
      if (stopSchedule) {
        // Nothing to check until the app is opened again; `reconcile`
        // re-registers the job then.
        try {
          await Workmanager().cancelByUniqueName(notificationWorkName);
        } catch (_) {}
      }
    }
  }, onTaskStopped: (task, reason) async {
    activeRunner?.cancel();
  });
}
