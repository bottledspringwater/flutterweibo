import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../messages/notifications/notification_platform.dart';
import '../messages/notifications/notification_settings.dart';
import '../settings/app_preferences_store.dart';
import '../ui/app_ui.dart';

class WelcomeOnboarding {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _prefKey = 'weibo.onboarding.welcome_seen_v1';
  static const _inProgressKey = 'weibo.onboarding.in_progress_v1';
  static const _autoStartOpenedKey = 'weibo.onboarding.auto_start_opened_v1';

  static Future<({bool seen, bool inProgress})?> readFlags() async {
    try {
      final values = await Future.wait([
        AppPreferencesStore.instance.read(_prefKey, legacy: _storage),
        AppPreferencesStore.instance.read(_inProgressKey, legacy: _storage),
      ]);
      return (seen: values[0] == 'true', inProgress: values[1] == 'true');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> shouldShow({
    required bool isLoggedIn,
    bool hasLocalCredentials = false,
  }) async {
    try {
      final flags = await readFlags();
      if (flags == null) return false;
      if (flags.seen) return false;
      if (flags.inProgress) return true;
      if (isLoggedIn || hasLocalCredentials) {
        await AppPreferencesStore.instance
            .write(_prefKey, 'true', legacy: _storage);
        return false;
      }
      await AppPreferencesStore.instance
          .write(_inProgressKey, 'true', legacy: _storage);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markInProgress() async {
    try {
      final seen =
          await AppPreferencesStore.instance.read(_prefKey, legacy: _storage) ==
              'true';
      if (seen) return;
      await AppPreferencesStore.instance
          .write(_inProgressKey, 'true', legacy: _storage);
    } catch (_) {
      // Ignore storage write errors so onboarding never blocks startup.
    }
  }

  static Future<void> markSeen() async {
    try {
      await AppPreferencesStore.instance
          .write(_prefKey, 'true', legacy: _storage);
      await AppPreferencesStore.instance
          .delete(_inProgressKey, legacy: _storage);
    } catch (_) {
      // Ignore storage write errors so the user is never blocked.
    }
  }

  static Future<bool> isAutoStartOpened() async {
    try {
      return await AppPreferencesStore.instance
              .read(_autoStartOpenedKey, legacy: _storage) ==
          'true';
    } catch (_) {
      return false;
    }
  }

  static Future<void> markAutoStartOpened() async {
    try {
      await AppPreferencesStore.instance
          .write(_autoStartOpenedKey, 'true', legacy: _storage);
    } catch (_) {
      // Ignore storage write errors so the user is never blocked.
    }
  }
}

class WelcomePage extends StatefulWidget {
  const WelcomePage({
    super.key,
    required this.isLoggedIn,
    required this.onLogin,
    this.checkNotificationPermission,
    this.requestNotificationPermission,
    this.checkNotificationEnabled,
    this.enableNotifications,
    this.openNotificationSettings,
    this.hasAutoStartSettings,
    this.openAutoStartSettings,
    this.fromSettings = false,
  });

  final bool Function() isLoggedIn;
  final Future<void> Function() onLogin;
  final Future<bool> Function()? checkNotificationPermission;
  final Future<bool> Function()? requestNotificationPermission;
  final Future<bool> Function()? checkNotificationEnabled;
  final Future<void> Function()? enableNotifications;
  final Future<void> Function()? openNotificationSettings;
  final Future<bool> Function()? hasAutoStartSettings;
  final Future<bool> Function()? openAutoStartSettings;
  final bool fromSettings;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> with WidgetsBindingObserver {
  bool? _notificationsGranted;
  bool? _notificationsEnabled;
  bool? _batteryUnrestricted;
  bool _hasAutoStart = false;
  bool _autoStartOpened = false;
  bool _pendingAutoStartReturn = false;
  bool _pendingNotificationSettingsReturn = false;
  bool _openingLogin = false;
  bool _requestingNotifications = false;
  bool _openingAutoStart = false;

  bool get _supportsBattery =>
      NotificationPlatform.supportsBatteryOptimizationSettings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!widget.fromSettings) {
      unawaited(WelcomeOnboarding.markInProgress());
    }
    unawaited(_refreshStatuses());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_handleAppResumed());
    }
  }

  Future<void> _handleAppResumed() async {
    if (_pendingAutoStartReturn) {
      _pendingAutoStartReturn = false;
      await WelcomeOnboarding.markAutoStartOpened();
      if (mounted) {
        setState(() => _autoStartOpened = true);
      }
    }
    await _refreshStatuses(resumed: true);
  }

  Future<void> _refreshStatuses({bool resumed = false}) async {
    await Future.wait([
      _refreshNotificationStatus(resumed: resumed),
      _refreshBatteryStatus(),
      _refreshAutoStartStatus(),
    ]);
  }

  Future<void> _refreshNotificationStatus({bool resumed = false}) async {
    final checkPermission = widget.checkNotificationPermission;
    final checkEnabled = widget.checkNotificationEnabled;
    bool? granted = _notificationsGranted;
    bool? enabled = checkEnabled == null ? _notificationsEnabled : null;
    if (checkPermission != null) {
      try {
        granted = await checkPermission();
      } catch (_) {
        // Ignore platform errors on unsupported environments.
      }
    }
    if (resumed &&
        _pendingNotificationSettingsReturn &&
        granted == true &&
        widget.enableNotifications != null) {
      _pendingNotificationSettingsReturn = false;
      var alreadyEnabled = false;
      if (checkEnabled != null) {
        try {
          alreadyEnabled = await checkEnabled();
        } catch (_) {}
      }
      if (!alreadyEnabled) {
        try {
          await widget.enableNotifications!();
          if (checkEnabled == null) {
            enabled = true;
          }
        } catch (_) {
          // Leave status for the next read if enabling failed.
        }
      }
    } else if (resumed) {
      _pendingNotificationSettingsReturn = false;
    }
    if (checkEnabled != null) {
      try {
        enabled = await checkEnabled();
      } catch (_) {
        // Ignore storage errors on unsupported environments.
      }
    }
    if (mounted) {
      setState(() {
        _notificationsGranted = granted;
        if (checkEnabled != null || enabled != null) {
          _notificationsEnabled = enabled;
        }
      });
    }
  }

  Future<void> _refreshBatteryStatus() async {
    if (!_supportsBattery) return;
    try {
      final unrestricted =
          await NotificationPlatform.ignoringBatteryOptimizations();
      if (mounted) {
        setState(() => _batteryUnrestricted = unrestricted);
      }
    } catch (_) {
      // Ignore platform errors on unsupported devices.
    }
  }

  Future<void> _refreshAutoStartStatus() async {
    var hasAutoStart = false;
    try {
      hasAutoStart = await (widget.hasAutoStartSettings ??
          NotificationPlatform.hasAutoStartSettings)();
    } catch (_) {
      hasAutoStart = false;
    }
    final opened =
        hasAutoStart ? await WelcomeOnboarding.isAutoStartOpened() : false;
    if (mounted) {
      setState(() {
        _hasAutoStart = hasAutoStart;
        _autoStartOpened = opened;
      });
    }
  }

  Future<void> _handleLogin() async {
    if (_openingLogin || widget.isLoggedIn()) return;
    setState(() => _openingLogin = true);
    try {
      await widget.onLogin();
    } finally {
      if (mounted) {
        setState(() => _openingLogin = false);
      }
    }
  }

  Future<void> _handleNotifications() async {
    final request = widget.requestNotificationPermission;
    final enable = widget.enableNotifications;
    if ((request == null && enable == null) || _requestingNotifications) return;
    setState(() => _requestingNotifications = true);
    try {
      var granted = _notificationsGranted == true;
      if (request != null) {
        granted = await request();
      }
      if (granted && enable != null) {
        try {
          await enable();
        } on NotificationPermissionDenied {
          granted = false;
        }
      }
      var enabled = widget.checkNotificationEnabled == null
          ? (granted && enable != null ? true : _notificationsEnabled)
          : _notificationsEnabled;
      if (granted && widget.checkNotificationEnabled != null) {
        enabled = await widget.checkNotificationEnabled!();
      }
      if (mounted) {
        setState(() {
          _notificationsGranted = granted;
          _notificationsEnabled = enabled;
        });
      }
      if (!granted) {
        _pendingNotificationSettingsReturn = true;
        try {
          await (widget.openNotificationSettings ??
              NotificationPlatform.openAppSettings)();
        } catch (_) {
          _pendingNotificationSettingsReturn = false;
        }
      }
    } catch (_) {
      // Ignore platform errors.
    } finally {
      if (mounted) {
        setState(() => _requestingNotifications = false);
      }
    }
  }

  Future<void> _handleBatterySettings() async {
    try {
      await NotificationPlatform.openBatteryOptimizationSettings();
    } catch (_) {
      // Ignore unavailable OEM settings activities.
    }
    await _refreshBatteryStatus();
  }

  Future<void> _handleAutoStartSettings() async {
    if (_openingAutoStart) return;
    _openingAutoStart = true;
    try {
      final launchedOem = await (widget.openAutoStartSettings ??
          NotificationPlatform.openAutoStartSettings)();
      if (launchedOem) {
        _pendingAutoStartReturn = true;
      }
    } catch (_) {
      // Ignore unavailable OEM settings activities.
    } finally {
      _openingAutoStart = false;
    }
  }

  bool _finishing = false;

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    if (!widget.fromSettings) {
      try {
        await WelcomeOnboarding.markSeen();
      } catch (_) {
        // Failing to persist the flag must not trap the user on this page.
      }
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
      _finishing = false;
      return;
    }
    // Stay latched: the route is being popped, further taps must not pop again.
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final loggedIn = widget.isLoggedIn();
    final notificationsDone = _notificationsGranted == true &&
        (widget.checkNotificationEnabled == null
            ? _notificationsEnabled != false
            : _notificationsEnabled == true);
    final batteryDone = _batteryUnrestricted == true;

    return PopScope(
      canPop: widget.fromSettings,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !widget.fromSettings) _finish();
      },
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: AppPressable(
                    onPressed: _finish,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      child: Text(
                        strings.welcomeSkip,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 12),
                      Column(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Icon(
                              Icons.waving_hand_rounded,
                              size: 32,
                              color: colors.primary,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            strings.welcomeTitle,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            strings.welcomeSubtitle,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      AppSection(
                        children: [
                          _OnboardingRow(
                            icon: Icons.person_outline_rounded,
                            title: strings.welcomeLoginTitle,
                            subtitle: loggedIn
                                ? strings.welcomeLoginDoneSubtitle
                                : strings.welcomeLoginSubtitle,
                            done: loggedIn,
                            loading: _openingLogin,
                            actionLabel: loggedIn
                                ? strings.welcomeLoginDone
                                : strings.welcomeLoginAction,
                            onTap: loggedIn ? null : _handleLogin,
                          ),
                          if (widget.requestNotificationPermission != null ||
                              widget.enableNotifications != null)
                            _OnboardingRow(
                              icon: Icons.notifications_outlined,
                              title: strings.welcomeNotificationTitle,
                              subtitle: notificationsDone
                                  ? strings.welcomeNotificationDoneSubtitle
                                  : strings.welcomeNotificationSubtitle,
                              done: notificationsDone,
                              loading: _requestingNotifications,
                              actionLabel: notificationsDone
                                  ? strings.welcomeActionEnabled
                                  : strings.welcomeActionGoSettings,
                              onTap: notificationsDone
                                  ? null
                                  : _handleNotifications,
                            ),
                          if (_supportsBattery)
                            _OnboardingRow(
                              icon: Icons.battery_charging_full_rounded,
                              title: strings.welcomeBatteryTitle,
                              subtitle: batteryDone
                                  ? strings.welcomeBatteryDoneSubtitle
                                  : strings.welcomeBatterySubtitle,
                              done: batteryDone,
                              actionLabel: batteryDone
                                  ? strings.welcomeActionEnabled
                                  : strings.welcomeActionGoSettings,
                              onTap: _handleBatterySettings,
                            ),
                          if (_hasAutoStart)
                            _OnboardingRow(
                              icon: Icons.rocket_launch_outlined,
                              title: strings.welcomeAutoStartTitle,
                              subtitle: _autoStartOpened
                                  ? strings.welcomeAutoStartDoneSubtitle
                                  : strings.welcomeAutoStartSubtitle,
                              done: _autoStartOpened,
                              actionLabel: _autoStartOpened
                                  ? strings.welcomeActionConfigured
                                  : strings.welcomeActionGoSettings,
                              onTap: _handleAutoStartSettings,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: AppPillButton(
                  label: Text(strings.welcomeStart),
                  onPressed: _finish,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingRow extends StatelessWidget {
  const _OnboardingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.done,
    required this.actionLabel,
    required this.onTap,
    this.loading = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool done;
  final String actionLabel;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final doneColor = theme.brightness == Brightness.dark
        ? const Color(0xFF66BB6A)
        : const Color(0xFF2E7D32);

    return AppPressable(
      onPressed: loading ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: (done ? doneColor : colors.primary)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                done ? Icons.check_circle_rounded : icon,
                size: 22,
                color: done ? doneColor : colors.primary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (loading)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    actionLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: done ? doneColor : colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!done) ...[
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colors.primary,
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}
