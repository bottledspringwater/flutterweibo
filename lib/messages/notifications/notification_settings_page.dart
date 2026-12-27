import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../l10n/app_localizations.dart';

import '../../ui/app_ui.dart';
import 'background_backoff.dart';
import 'background_check_record.dart';
import 'background_check_status.dart';
import 'notification_keepalive_bridge.dart';
import 'notification_types.dart';
import 'notification_platform.dart';
import 'notification_settings.dart';
import 'notification_text.dart';
import 'weibo_notification_settings.dart';
import 'weibo_notification_display.dart';

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage(
      {super.key,
      required this.settings,
      this.openSystemSettings,
      this.official,
      this.loadBackgroundChecks,
      this.keepAliveBridge});
  final WeiboNotificationSettings? official;
  final NotificationSettings settings;
  final Future<void> Function()? openSystemSettings;
  final Future<BackgroundCheckHistory> Function()? loadBackgroundChecks;
  final NotificationKeepAliveBridge? keepAliveBridge;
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
  KeepAliveStatus? _keepAliveStatus;
  BackgroundBackoffState? _backoffState;
  int _diagnosticsRequest = 0;
  final _diagnosticsRevision = ValueNotifier(0);
  bool _checkingNow = false, _manualCheckFailed = false;

  NotificationKeepAliveBridge get _bridge =>
      widget.keepAliveBridge ?? NotificationKeepAliveBridge.instance;

  void _updateDiagnostics(VoidCallback update) {
    setState(update);
    _diagnosticsRevision.value++;
  }

  Future<void> _refreshDiagnostics() async {
    final request = ++_diagnosticsRequest;
    final status = _bridge.supportsKeepAlive
        ? _tryRead(_bridge.getStatus)
        : Future<KeepAliveStatus?>.value();
    final backoff = await _tryRead(widget.settings.readBackoff);
    final keepAlive = await status;
    if (!mounted || request != _diagnosticsRequest) return;
    _updateDiagnostics(() {
      _keepAliveStatus = keepAlive;
      _backoffState = backoff;
    });
  }

  Future<T?> _tryRead<T>(Future<T> Function() read) async {
    try {
      return await read().timeout(const Duration(seconds: 2));
    } catch (_) {
      return null;
    }
  }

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
    _lifecycle = AppLifecycleListener(
        onResume: () => unawaited(_refresh(forceOfficial: false)));
  }

  @override
  void dispose() {
    widget.settings.removeListener(_settingsChanged);
    _statusTimer?.cancel();
    _lifecycle?.dispose();
    _diagnosticsRevision.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool forceOfficial = true}) async {
    unawaited(_refreshDiagnostics());
    if (NotificationPlatform.supportsBatteryOptimizationSettings) {
      unawaited(_refreshBatteryStatus());
    }
    final official = widget.official;
    if (official != null) unawaited(official.refresh(force: forceOfficial));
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
    if (clear && mounted) _updateDiagnostics(() => _history = null);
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
    _updateDiagnostics(() => _history = history);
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

  Future<void> _pickMutedChatBadge(MutedChatBadgeStyle current) async {
    final s = AppLocalizations.of(context)!;
    final selected = await showAppBottomSheet<MutedChatBadgeStyle>(
      context,
      title: s.notificationMutedChatBadge,
      builder: (context) => AppSection(children: [
        for (final style in MutedChatBadgeStyle.values)
          AppRow(
            title: _badgeLabel(s, style),
            showChevron: false,
            trailing: style == current ? const Icon(Icons.check_rounded) : null,
            onTap: () => Navigator.of(context).pop(style),
          ),
      ]),
    );
    if (mounted && selected != null && selected != current) {
      await _run(() => widget.settings.setMutedChatBadge(selected));
    }
  }

  String _badgeLabel(AppLocalizations s, MutedChatBadgeStyle style) =>
      style == MutedChatBadgeStyle.mutedGray
          ? s.notificationMutedChatBadgeGray
          : s.notificationMutedChatBadgeHidden;

  Future<void> _checkNow() async {
    if (_checkingNow) return;
    _updateDiagnostics(() {
      _checkingNow = true;
      _manualCheckFailed = false;
    });
    bool failed;
    try {
      failed = await widget.settings.runManualCheck() == null;
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    await Future.wait([_refreshHistory(), _refreshDiagnostics()]);
    if (!mounted) return;
    _updateDiagnostics(() {
      _checkingNow = false;
      _manualCheckFailed = failed;
    });
  }

  void _openDiagnostics() {
    final s = AppLocalizations.of(context)!;
    unawaited(showAppBottomSheet<void>(
      context,
      title: s.backgroundCheckDiagnostics,
      builder: (context) => ListenableBuilder(
        listenable: _diagnosticsRevision,
        builder: (context, _) => _buildDiagnostics(context),
      ),
    ));
  }

  Widget _buildDiagnostics(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final status = _keepAliveStatus;
    final trigger = switch (status?.lastTrigger) {
      'alarm' => s.backgroundCheckTriggerAlarm,
      'user_present' => s.backgroundCheckTriggerUnlock,
      'network_reconnect' => s.backgroundCheckTriggerNetwork,
      _ => null,
    };
    final statusDetails = [
      if (status?.nextCheckAtMs case final next?)
        s.backgroundCheckNextAt(backgroundCheckTimestamp(context, next)),
      if (status?.lastCheckAtMs case final last?)
        s.backgroundCheckLastAt(backgroundCheckTimestamp(context, last)),
      if (trigger != null) s.backgroundCheckLastTrigger(trigger),
    ];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final backoff = _backoffState?.clamped(nowMs);
    final history = _history;
    final records =
        history?.records.take(20) ?? const <BackgroundCheckRecord>[];

    return ListView(
      primary: false,
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        if (_bridge.supportsKeepAlive) ...[
          AppSection(children: [
            AppRow(
              title: s.notificationKeepAlive,
              value: switch (status?.running) {
                true => s.backgroundCheckKeepAliveRunning,
                false => s.backgroundCheckCancelled,
                null => null,
              },
              subtitle: statusDetails.isEmpty ? null : statusDetails.join('\n'),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Text(s.backgroundCheckNotificationTip,
                style: theme.textTheme.bodySmall),
          ),
        ],
        if (backoff != null && backoff.waiting(nowMs))
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AppInlineBanner(
                message: (backoff.rateLimited
                        ? s.backgroundCheckRateLimitUntil
                        : s.backgroundCheckNetworkRetryAt)(
                    backgroundCheckTimestamp(context, backoff.retryAtMs)),
              )),
        FilledButton(
          onPressed: _checkingNow ? null : _checkNow,
          child: Text(s.backgroundCheckNow),
        ),
        if (_checkingNow) const LinearProgressIndicator(),
        if (_manualCheckFailed)
          Text(s.backgroundCheckManualFailed,
              style: TextStyle(color: theme.colorScheme.error)),
        const SizedBox(height: 12),
        AppSection(title: s.backgroundCheckRecentHistory, children: [
          if (records.isEmpty)
            AppRow(
              title: switch (history) {
                null => s.backgroundCheckLoading,
                BackgroundCheckHistory(available: false) =>
                  s.backgroundCheckUnavailable,
                _ => s.backgroundCheckEmpty,
              },
            ),
          for (final record in records)
            AppRow(
              title: backgroundCheckTime(context, record),
              subtitle: backgroundCheckStatus(s, record),
              value: s.backgroundCheckSubmitted(record.notificationsSubmitted),
            ),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    return Scaffold(
        appBar: AppBar(title: Text(s.settingsBackgroundNotifications)),
        body: AnimatedBuilder(
            animation: widget.settings,
            builder: (context, _) {
              final prefs = widget.settings.preferences;
              if (prefs == null) {
                if (_loadFailed)
                  return Center(
                      child: AppStateView(
                          title: s.unableToLoadPleaseTryAgainLater,
                          onRetry: () => unawaited(_refresh())));
                return const Center(child: CircularProgressIndicator());
              }
              return ListView(padding: appPagePadding(context), children: [
                if (widget.official case final official?) ...[
                  WeiboNotificationPreferencesSection(settings: official),
                  const SizedBox(height: 18),
                ],
                Column(children: [
                  AppSection(title: s.notificationLocalTitle, children: [
                    AppSwitchRow(
                        title: s.notificationInAppBadges,
                        subtitle: s.notificationInAppBadgesSubtitle,
                        value: prefs.inAppBadges,
                        onChanged: _busy
                            ? null
                            : (v) =>
                                _run(() => widget.settings.setInAppBadges(v))),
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
                      Opacity(
                        opacity: prefs.hasActiveCategories ? 1.0 : 0.45,
                        child: AppSwitchRow(
                            title: notificationKindLabel(s, kind),
                            value: prefs.kinds.contains(kind),
                            onChanged: _busy || !prefs.hasActiveCategories
                                ? null
                                : (v) => _run(
                                    () => widget.settings.setKind(kind, v))),
                      ),
                    AppRow(
                      title: s.notificationMutedChatBadge,
                      value: _badgeLabel(s, prefs.mutedChatBadge),
                      onTap: _busy
                          ? null
                          : () => _pickMutedChatBadge(prefs.mutedChatBadge),
                    ),
                  ]),
                  const SizedBox(height: 18),
                  AppSection(children: [
                    AppSwitchRow(
                        title: s.notificationWifiOnly,
                        value: prefs.wifiOnly,
                        onChanged: _busy
                            ? null
                            : (v) =>
                                _run(() => widget.settings.setWifiOnly(v))),
                    if (NotificationPlatform
                        .supportsBatteryOptimizationSettings)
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
                        onTap: _openDiagnostics,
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
                ]),
                const SizedBox(height: 18),
                AppSection(children: [
                  if (_bridge.supportsKeepAlive)
                    AppSwitchRow(
                      title: s.notificationKeepAlive,
                      subtitle: s.notificationKeepAliveSubtitle,
                      value: prefs.keepAlive,
                      onChanged: _busy
                          ? null
                          : (value) => _run(() async {
                                await widget.settings.setKeepAlive(value);
                                await _refreshDiagnostics();
                              }),
                    ),
                  AppSwitchRow(
                    title: s.notificationHideDetails,
                    subtitle: s.notificationHideDetailsSubtitle,
                    value: prefs.hideDetails,
                    onChanged: _busy
                        ? null
                        : (v) => _run(() => widget.settings.setHideDetails(v)),
                  ),
                  AppSwitchRow(
                    title: s.notificationQuietHours,
                    value: prefs.quietHours,
                    onChanged: _busy
                        ? null
                        : (value) =>
                            _run(() => widget.settings.setQuietHours(value)),
                  ),
                  if (_bridge.supportsKeepAlive &&
                      _keepAliveStatus?.hasAutoStart == true)
                    AppRow(
                      title: s.notificationAutoStart,
                      onTap: _busy
                          ? null
                          : () => _run(() async {
                                if (!await _bridge.openAutoStartSettings()) {
                                  throw StateError(
                                      'Auto-start settings unavailable');
                                }
                              }, failure: s.backgroundCheckServiceUnavailable),
                    ),
                ]),
                Padding(
                    padding: appPagePadding(context),
                    child: Text(s.notificationBackgroundNote,
                        style: Theme.of(context).textTheme.bodySmall)),
              ]);
            }));
  }
}
