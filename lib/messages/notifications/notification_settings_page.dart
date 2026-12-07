import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import 'background_check_record.dart';
import 'background_check_status.dart';
import 'notification_types.dart';
import 'notification_platform.dart';
import 'notification_settings.dart';
import 'notification_text.dart';
import 'weibo_notification_settings.dart';
import 'weibo_notification_display.dart';
import '../../ui/app_ui.dart';

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage(
      {super.key,
      required this.settings,
      this.openSystemSettings,
      this.official,
      this.loadBackgroundChecks});
  final WeiboNotificationSettings? official;
  final NotificationSettings settings;
  final Future<void> Function()? openSystemSettings;
  final Future<BackgroundCheckHistory> Function()? loadBackgroundChecks;
  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  bool _busy = false, _loadFailed = false;
  AppLifecycleListener? _lifecycle;
  BackgroundCheckHistory? _history;
  String? _historyEpoch;
  int _historyRequest = 0;
  Timer? _statusTimer;
  bool? _batteryUnrestricted;
  int _batteryRequest = 0;

  Future<void> _refreshBatteryStatus() async {
    final request = ++_batteryRequest;
    bool? unrestricted;
    try {
      unrestricted = await NotificationPlatform.ignoringBatteryOptimizations();
    } catch (_) {
      // Keep the settings shortcut available when the status cannot be read.
    }
    if (mounted && request == _batteryRequest) {
      setState(() => _batteryUnrestricted = unrestricted);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_settingsChanged);
    unawaited(_refresh());
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_refresh()));
  }

  @override
  void dispose() {
    widget.settings.removeListener(_settingsChanged);
    _statusTimer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (NotificationPlatform.supportsBatteryOptimizationSettings) {
      unawaited(_refreshBatteryStatus());
    }
    final official = widget.official;
    if (official != null) unawaited(official.refresh(force: true));
    try {
      final request = _historyRequest;
      await widget.settings.refresh();
      if (mounted) setState(() => _loadFailed = false);
      if (request == _historyRequest) await _refreshHistory();
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  void _settingsChanged() {
    final epoch = widget.settings.preferences?.epoch;
    if (epoch == _historyEpoch) return;
    _historyEpoch = epoch;
    unawaited(_refreshHistory(clear: true));
  }

  Future<void> _refreshHistory({bool clear = false}) async {
    final request = ++_historyRequest;
    _statusTimer?.cancel();
    if (clear && mounted) setState(() => _history = null);
    BackgroundCheckHistory history;
    try {
      history = await (widget.loadBackgroundChecks?.call() ??
              widget.settings.store.backgroundChecks().then((records) =>
                  BackgroundCheckHistory(available: true, records: records)))
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      history = const BackgroundCheckHistory(available: false);
    }
    if (!mounted || request != _historyRequest) return;
    setState(() => _history = history);
    final latest = history.available ? history.records.firstOrNull : null;
    if (latest?.state == BackgroundCheckState.running) {
      final remaining = latest!.startedAtMs +
          const Duration(seconds: 30).inMilliseconds -
          DateTime.now().millisecondsSinceEpoch;
      if (remaining > 0) {
        _statusTimer = Timer(Duration(milliseconds: remaining + 1), () {
          if (mounted) unawaited(_refreshHistory());
        });
      }
    }
  }

  Future<void> _run(Future<void> Function() work,
      {String? success, String? failure}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
      if (mounted && success != null) {
        showAppToast(context, success, tone: AppToastTone.success);
      }
    } catch (error) {
      if (mounted) {
        final s = AppLocalizations.of(context)!;
        showAppToast(
            context,
            error is NotificationPermissionDenied
                ? s.notificationPermissionOff
                : failure ?? s.notificationSaveFailed,
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    return Scaffold(
        appBar: AppBar(title: Text(s.notificationSettingsTitle)),
        body: AnimatedBuilder(
            animation: widget.settings,
            builder: (context, _) {
              final prefs = widget.settings.preferences;
              if (prefs == null) {
                if (_loadFailed)
                  return Center(
                      child: TextButton(
                          onPressed: () => unawaited(_refresh()),
                          child: UiText(Copy.retry)));
                return const Center(child: CircularProgressIndicator());
              }
              return ListView(padding: const EdgeInsets.all(16), children: [
                if (widget.official case final official?) ...[
                  WeiboNotificationPreferencesSection(settings: official),
                  const SizedBox(height: 18),
                ],
                AppSection(title: s.notificationLocalTitle, children: [
                  AppSwitchRow(
                      title: s.notificationEnable,
                      value: prefs.enabled,
                      onChanged: _busy
                          ? null
                          : (v) => _run(() => widget.settings.setEnabled(v))),
                  if (!widget.settings.permission)
                    AppRow(
                        title: s.notificationPermissionOff,
                        trailing: widget.openSystemSettings == null
                            ? null
                            : TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _run(widget.openSystemSettings!),
                                child: Text(s.notificationOpenSettings))),
                ]),
                const SizedBox(height: 18),
                AppSection(children: [
                  for (final kind in NotificationKind.values)
                    AppSwitchRow(
                        title: notificationKindLabel(s, kind),
                        value: prefs.kinds.contains(kind),
                        onChanged: _busy
                            ? null
                            : (v) =>
                                _run(() => widget.settings.setKind(kind, v))),
                ]),
                const SizedBox(height: 18),
                AppSection(children: [
                  AppSwitchRow(
                      title: s.notificationWifiOnly,
                      value: prefs.wifiOnly,
                      onChanged: _busy
                          ? null
                          : (v) => _run(() => widget.settings.setWifiOnly(v))),
                  if (NotificationPlatform.supportsBatteryOptimizationSettings)
                    AppRow(
                        title: s.notificationBatteryRestrictions,
                        subtitle: switch (_batteryUnrestricted) {
                          true => s.notificationBatteryUnrestricted,
                          false => s.notificationBatteryRestricted,
                          null => null,
                        },
                        onTap: _busy
                            ? null
                            : () => _run(NotificationPlatform
                                .openBatteryOptimizationSettings)),
                  AppRow(
                      title: s.backgroundCheckLatest,
                      subtitle: switch (_history) {
                        null => s.backgroundCheckLoading,
                        BackgroundCheckHistory(available: false) =>
                          s.backgroundCheckUnavailable,
                        BackgroundCheckHistory(records: final records)
                            when records.isEmpty =>
                          s.backgroundCheckEmpty,
                        BackgroundCheckHistory(records: final records) =>
                          '${backgroundCheckTime(context, records.first)} · '
                              '${backgroundCheckSummary(s, records.first)}',
                      }),
                  AppRow(
                      title: s.notificationSendTest,
                      onTap: _busy
                          ? null
                          : () => _run(widget.settings.sendTestNotification,
                              success: s.notificationTestSent,
                              failure: s.notificationTestFailed)),
                ]),
                Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(s.notificationBackgroundNote,
                        style: Theme.of(context).textTheme.bodySmall)),
              ]);
            }));
  }
}
