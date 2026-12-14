import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../messages/notifications/notification_platform.dart';
import '../settings/app_preferences_store.dart';
import '../ui/app_ui.dart';

class WelcomeOnboarding {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _prefKey = 'weibo.onboarding.welcome_seen_v1';

  static Future<bool> shouldShow({required bool isLoggedIn}) async {
    try {
      final seen =
          await AppPreferencesStore.instance.read(_prefKey, legacy: _storage) ==
              'true';
      if (isLoggedIn) {
        if (!seen) {
          await AppPreferencesStore.instance
              .write(_prefKey, 'true', legacy: _storage);
        }
        return false;
      }
      return !seen;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markSeen() async {
    try {
      await AppPreferencesStore.instance
          .write(_prefKey, 'true', legacy: _storage);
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
  });

  final bool Function() isLoggedIn;
  final Future<void> Function() onLogin;
  final Future<bool> Function()? checkNotificationPermission;
  final Future<bool> Function()? requestNotificationPermission;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> with WidgetsBindingObserver {
  bool? _notificationsGranted;
  bool? _batteryUnrestricted;
  bool _autoStartOpened = false;
  bool _openingLogin = false;
  bool _requestingNotifications = false;

  bool get _supportsBattery =>
      NotificationPlatform.supportsBatteryOptimizationSettings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatuses();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshStatuses();
    }
  }

  Future<void> _refreshStatuses() async {
    await Future.wait([
      _refreshNotificationStatus(),
      _refreshBatteryStatus(),
    ]);
  }

  Future<void> _refreshNotificationStatus() async {
    final check = widget.checkNotificationPermission;
    if (check == null) return;
    try {
      final granted = await check();
      if (mounted) {
        setState(() => _notificationsGranted = granted);
      }
    } catch (_) {
      // Ignore platform errors on unsupported environments.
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

  Future<void> _handleLogin() async {
    if (_openingLogin) return;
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
    if (request == null || _requestingNotifications) return;
    setState(() => _requestingNotifications = true);
    try {
      final granted = await request();
      if (mounted) {
        setState(() => _notificationsGranted = granted);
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
    try {
      await NotificationPlatform.openAutoStartSettings();
      if (mounted) setState(() => _autoStartOpened = true);
    } catch (_) {
      // Ignore unavailable OEM settings activities.
    }
  }

  bool _finishing = false;

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await WelcomeOnboarding.markSeen();
    } catch (_) {
      // Failing to persist the flag must not trap the user on this page.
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
    final notificationsDone = _notificationsGranted == true;
    final batteryDone = _batteryUnrestricted == true;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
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
                            actionLabel: loggedIn
                                ? strings.welcomeLoginDone
                                : strings.welcomeLoginAction,
                            onTap: _handleLogin,
                          ),
                          if (widget.requestNotificationPermission != null)
                            _OnboardingRow(
                              icon: Icons.notifications_outlined,
                              title: strings.welcomeNotificationTitle,
                              subtitle: notificationsDone
                                  ? strings.welcomeNotificationDoneSubtitle
                                  : strings.welcomeNotificationSubtitle,
                              done: notificationsDone,
                              actionLabel: notificationsDone
                                  ? strings.welcomeActionEnabled
                                  : strings.welcomeActionGoSettings,
                              onTap: _handleNotifications,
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
                          if (_supportsBattery)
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
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool done;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final doneColor = theme.brightness == Brightness.dark
        ? const Color(0xFF66BB6A)
        : const Color(0xFF2E7D32);

    return AppPressable(
      onPressed: onTap,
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
