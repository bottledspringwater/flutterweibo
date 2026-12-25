import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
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
import 'adaptive_polling_policy.dart';
import 'background_backoff.dart';
import 'notification_keepalive_bridge.dart';
import 'notification_types.dart';
export 'notification_background_runner.dart' show runNotificationWithinBudget;

const _notificationSettingsChannel =
    MethodChannel('weibo/notification_settings');

/// Cancels the periodic refresh job. On iOS the native side also re-submits
/// BGAppRefresh from `SceneDelegate` while its persisted flag stays on, so
/// that flag is turned off exactly like `SystemNotificationScheduler` does.
Future<void> cancelNotificationSchedule(
    {bool? ios,
    Future<void> Function()? cancelWork,
    Future<void> Function(bool enabled)? setBackgroundRefreshEnabled}) async {
  if (ios ?? Platform.isIOS) {
    try {
      await (setBackgroundRefreshEnabled ??
              (enabled) => _notificationSettingsChannel.invokeMethod<void>(
                  'setBackgroundRefreshEnabled', enabled))(false)
          .timeout(const Duration(seconds: 2));
    } catch (_) {/* Channel unavailable in this engine. */}
  } else {
    try {
      await NotificationKeepAliveBridge.instance
          .stop()
          .timeout(const Duration(seconds: 2));
    } catch (_) {/* Channel unavailable in this engine. */}
  }
  try {
    await (cancelWork ??
        () => Workmanager().cancelByUniqueName(notificationWorkName))();
  } catch (_) {}
}

Future<AppLocalizations> notificationLocalizations(
    NotificationStore store) async {
  final selection = (await store.read()).language;
  return lookupAppLocalizations(selection == 'system'
      ? resolveAppLocale(PlatformDispatcher.instance.locale)
      : Locale(selection));
}

const _defaultDeadline = Duration(seconds: 20);

Future<NotificationBackgroundRunner> runSingleBackgroundNotificationCheck({
  required NotificationStore store,
  Duration deadline = _defaultDeadline,
  NotificationDelivery? delivery,
  BackgroundBackoffStore? backoff,
  Future<void> Function()? stopSchedule,
  Future<bool> Function()? wifiAvailable,
  bool ignoreQuietHours = false,
  bool ignoreForeground = false,
  bool ignoreBackoff = false,
  Future<void> Function()? flushDiagnostics,
}) async {
  try {
    final check = await _runSingleCheck(
        store: store,
        deadline: deadline,
        delivery: delivery,
        backoff: backoff,
        stopSchedule: stopSchedule,
        wifiAvailable: wifiAvailable,
        ignoreQuietHours: ignoreQuietHours,
        ignoreForeground: ignoreForeground,
        ignoreBackoff: ignoreBackoff);
    return check.runner;
  } finally {
    if (flushDiagnostics != null) await _flushDiagnostics(flushDiagnostics);
  }
}

Future<({NotificationBackgroundRunner runner, bool completed})>
    _runSingleCheck({
  required NotificationStore store,
  Duration deadline = _defaultDeadline,
  NotificationDelivery? delivery,
  BackgroundBackoffStore? backoff,
  Future<void> Function()? stopSchedule,
  Future<bool> Function()? wifiAvailable,
  bool ignoreQuietHours = false,
  bool ignoreForeground = false,
  bool ignoreBackoff = false,
  void Function(NotificationBackgroundRunner)? onRunner,
}) async {
  final reader = NotificationUnreadReader();
  try {
    final runner = NotificationBackgroundRunner(
        store: store,
        deadline: deadline,
        delivery: delivery ??
            NotificationPlatform(
                loadSnippet: reader.readSnippet,
                localizations: () => notificationLocalizations(store)),
        load: (identity) async {
          final prefs = await store.read();
          return reader.read(identity,
              enabledKinds: prefs.kinds,
              baseline: ignoreBackoff ? null : await store.inboxBaseline());
        },
        diagnostics: DiagnosticLog.app,
        onCancel: reader.close,
        backoff: backoff ??
            FileBackgroundBackoffStore.standard(
                fallback: () => Directory.systemTemp),
        stopSchedule: stopSchedule,
        wifiAvailable: wifiAvailable ??
            () async => (await Connectivity().checkConnectivity())
                .contains(ConnectivityResult.wifi),
        ignoreQuietHours: ignoreQuietHours,
        ignoreForeground: ignoreForeground,
        ignoreBackoff: ignoreBackoff,
        versionInfo: () async {
          final info = await PackageInfo.fromPlatform();
          return (info.version, info.buildNumber);
        },
        prepare: delivery == null
            ? () async {
                final cache = await getApplicationCacheDirectory();
                await DiagnosticLog.app.attach(
                    File('${cache.path}/weibo-diagnostics-background.json'));
              }
            : null);
    onRunner?.call(runner);
    return (runner: runner, completed: await runner.run());
  } finally {
    reader.close();
  }
}

Future<void> _flushDiagnostics([Future<void> Function()? flush]) async {
  try {
    await (flush ?? DiagnosticLog.app.flush)()
        .timeout(const Duration(seconds: 2));
  } catch (_) {}
}

KeepAliveTickResult buildKeepAliveTickResult({
  required NotificationBackgroundRunner runner,
  required NotificationPreferences prefs,
  required int consecutiveEmpty,
  required DateTime localNow,
}) {
  final backoff = runner.nextBackoffState
      .forEpoch(prefs.epoch)
      .clamped(localNow.millisecondsSinceEpoch);
  final retryAt =
      backoff.waiting(localNow.millisecondsSinceEpoch) ? backoff.retryAtMs : 0;
  final stopService = !prefs.keepAlive ||
      !prefs.enabled ||
      prefs.identity == null ||
      prefs.kinds.isEmpty ||
      (NotificationBackgroundRunner.stopsSchedule(runner.terminalReason) &&
          NotificationBackgroundRunner.shouldStopSchedule(
              prefs, runner.checkedEpoch));
  return KeepAliveTickResult(
      notificationsSubmitted: runner.notificationsSubmitted,
      nextDelayMs: AdaptivePollingPolicy.nextDelay(
              localNow: localNow,
              quietHoursEnabled: prefs.quietHours,
              consecutiveEmpty: consecutiveEmpty,
              backoff: backoff)
          .inMilliseconds,
      stopService: stopService,
      cooldownUntilMs: backoff.rateLimited ? 0 : retryAt,
      rateLimitedUntilMs: backoff.rateLimited ? retryAt : 0);
}

@visibleForTesting
({int previousEmpty, Duration deadline}) parseKeepAliveEntrypointArgs(
    List<String> args) {
  final empty = int.tryParse(args.elementAtOrNull(1) ?? '') ?? 1;
  final ms = int.tryParse(args.elementAtOrNull(2) ?? '');
  return (
    previousEmpty: empty.clamp(0, 1000),
    deadline:
        ms != null && ms > 0 ? Duration(milliseconds: ms) : _defaultDeadline
  );
}

@pragma('vm:entry-point')
Future<void> notificationKeepAliveEntrypoint(
    [List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final store = NotificationStore();
  final KeepAliveTickResult outcome;
  try {
    final parsed = parseKeepAliveEntrypointArgs(args);
    final runner = await runSingleBackgroundNotificationCheck(
        store: store, deadline: parsed.deadline);
    final nextEmpty =
        runner.notificationsSubmitted > 0 ? 0 : parsed.previousEmpty + 1;
    outcome = buildKeepAliveTickResult(
        runner: runner,
        prefs: await store.read(),
        consecutiveEmpty: nextEmpty,
        localNow: DateTime.now());
  } finally {
    try {
      await store.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
    await _flushDiagnostics();
  }
  // The native service may destroy this engine as soon as it receives the result.
  try {
    await const MethodChannel('weibo/notification_keepalive_headless')
        .invokeMethod<void>('reportOutcome', outcome.toMap());
  } on MissingPluginException {
    // The service already stopped.
  }
}

@pragma('vm:entry-point')
void notificationCallbackDispatcher() {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  bindNotificationDispatcher(Workmanager().executeTask);
}

@visibleForTesting
void bindNotificationDispatcher(
  void Function(
    BackgroundTaskHandler backgroundTaskHandler, {
    BackgroundTaskStoppedHandler? onTaskStopped,
  }) executeTask, {
  NotificationStore Function()? createStore,
  NotificationBackgroundRunner Function(
          NotificationStore store, Future<void> Function() stopSchedule)?
      createRunner,
  Future<void> Function()? flushDiagnostics,
  Future<void> Function()? cancelSchedule,
  Duration stopTimeout = const Duration(milliseconds: 1500),
}) {
  NotificationBackgroundRunner? activeRunner;
  Completer<void>? activeDone;
  executeTask((task, input) async {
    final done = activeDone = Completer<void>();
    NotificationStore? store;
    NotificationBackgroundRunner? runner;
    var stopSchedule = false;
    try {
      final activeStore = store = (createStore ?? NotificationStore.new)();
      Future<void> requestStop() async => stopSchedule = true;
      if (createRunner != null) {
        final created =
            runner = activeRunner = createRunner(activeStore, requestStop);
        return await created.run();
      }
      final check = await _runSingleCheck(
          store: activeStore,
          onRunner: (created) => runner = activeRunner = created,
          ignoreQuietHours: Platform.isIOS,
          // Cancelling here would stop this task before diagnostics are flushed.
          stopSchedule: requestStop);
      return check.completed;
    } finally {
      if (runner != null && identical(activeRunner, runner)) {
        activeRunner = null;
      }
      await _flushDiagnostics(flushDiagnostics);
      if (stopSchedule && store != null) {
        // Re-read right before cancelling: if the app re-bound another
        // account or re-enabled notifications (new epoch) meanwhile, the
        // periodic job belongs to that session now.
        try {
          final current =
              await store.read().timeout(const Duration(seconds: 2));
          stopSchedule = NotificationBackgroundRunner.shouldStopSchedule(
              current, runner?.checkedEpoch);
        } catch (_) {
          stopSchedule = false;
        }
      }
      if (store != null) {
        try {
          await store.close().timeout(const Duration(seconds: 2));
        } catch (_) {}
      }
      if (stopSchedule) {
        // Nothing to check until the app is opened again; `reconcile`
        // re-registers the job then.
        await (cancelSchedule ?? cancelNotificationSchedule)();
      }
      if (!done.isCompleted) done.complete();
      if (identical(activeDone, done)) activeDone = null;
    }
  }, onTaskStopped: (task, reason) async {
    activeRunner?.cancel();
    await activeDone?.future.timeout(stopTimeout, onTimeout: () {});
  });
}
