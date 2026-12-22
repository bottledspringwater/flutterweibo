import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../feed/floating_video_overlay.dart';
import '../l10n/app_language.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../messages/notifications/notification_runtime.dart';
import '../navigation/app_theme.dart';
import '../navigation/client_shell.dart';
import '../navigation/glass_bottom_navigation.dart' show wrapWithAppLiquidGlass;
import '../performance/background_work.dart';
import '../ui/app_ui.dart';
import '../ui/background_blur_shield.dart';
import 'content_link_router.dart';
import 'feed_probe_page.dart';

class WeiboProbeApp extends StatefulWidget {
  const WeiboProbeApp({super.key, this.notifications, this.shellPreferences});
  final ClientShellPreferences? shellPreferences;
  final NotificationRuntime? notifications;
  @override
  State<WeiboProbeApp> createState() => _WeiboProbeAppState();
}

class _WeiboProbeAppState extends State<WeiboProbeApp> with ContentLinkRouter {
  Timer? _storageStartup;
  Timer? _deferredServices;

  @override
  void initState() {
    super.initState();
    AppLanguage.instance.addListener(_notificationLanguageChanged);
    _notificationLanguageChanged();
    _deferredServices = scheduleStartupTask(
      defaultTargetPlatform == TargetPlatform.iOS
          ? const Duration(milliseconds: 450)
          : Duration.zero,
      () {
        if (!mounted) return;
        timelineImages.start();
        unawaited(readingText.initialize());
        unawaited(keywordFilters.initialize());
        unawaited(emojiStore.initialize());
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _storageStartup =
          scheduleStartupTask(const Duration(milliseconds: 2800), () {
        if (mounted) {
          unawaited(reading.initializeStorage().catchError((Object _) {}));
        }
      });
    });
  }

  void _notificationLanguageChanged() {
    final runtime = widget.notifications;
    if (runtime != null)
      unawaited(runtime
          .setLanguage(AppLanguage.instance.selection)
          .catchError((Object _) {}));
  }

  @override
  void dispose() {
    _deferredServices?.cancel();
    _storageStartup?.cancel();
    draftsBox.dispose();
    AppLanguage.instance.removeListener(_notificationLanguageChanged);
    if (widget.notifications case final runtime?) unawaited(runtime.dispose());
    timelineImages.dispose();
    keywordFilters.dispose();
    blockTransport.close();
    desktopSession.dispose();
    readingText.dispose();
    reading.dispose();
    emojiStore.dispose();
    actionTransport.close();
    mobileSession.dispose();
    super.dispose();
  }

  final _presentation =
      Listenable.merge([AppLanguage.instance, AppTheme.instance]);

  @override
  Widget build(BuildContext context) => wrapWithAppLiquidGlass(
        ListenableBuilder(
          listenable: _presentation,
          builder: (context, _) => MaterialApp(
            navigatorKey: navigatorKey,
            restorationScopeId: 'weibo',
            locale: AppLanguage.instance.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localeResolutionCallback: (locale, supported) =>
                resolveAppLocale(locale),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            onGenerateTitle: (context) => ui(context, Copy.weibo),
            builder: (context, child) => buildContentScopes(
              context,
              BackgroundBlurShield(
                child: FloatingVideoHost(
                  navigatorKey: navigatorKey,
                  child: child!,
                ),
              ),
            ),
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(Brightness.light),
            darkTheme: buildAppTheme(
              Brightness.dark,
              pureBlack: AppTheme.instance.pureBlack,
            ),
            themeMode: AppTheme.instance.mode,
            home: FeedProbePage(
              key: feedPageKey,
              notifications: widget.notifications,
              shellPreferences: widget.shellPreferences,
              filters: keywordFilters,
              session: mobileSession,
              desktopSession: desktopSession,
              reading: reading,
              draftsBox: draftsBox,
              emojiStore: emojiStore,
              themeMode: AppTheme.instance.mode,
              onThemeChanged: AppTheme.instance.select,
              pureBlackDark: AppTheme.instance.pureBlack,
              onPureBlackChanged: AppTheme.instance.setPureBlack,
            ),
          ),
        ),
      );
}
