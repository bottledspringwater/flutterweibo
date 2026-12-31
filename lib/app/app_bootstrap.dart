import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show LiquidGlassWidgets;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../detail/composer_preferences.dart';
import '../detail/detail_action_bar_settings.dart';
import '../detail/detail_order_settings.dart';
import '../diagnostics/diagnostic_log.dart';
import '../diagnostics/native_diagnostics.dart';
import '../emoji/emoji_picker_preferences.dart';
import '../feed/feed_actions_settings.dart';
import '../feed/feed_refresh_settings.dart';
import '../feed/ip_location_settings.dart';
import '../feed/media_system_control.dart';
import '../feed/repost_grouping_settings.dart';
import '../feed/saved_image_tracker.dart';
import '../feed/stream_muxer.dart' show registerStreamMuxerLicenses;
import '../feed/video_playback_settings.dart';
import '../identity/identity_display_settings.dart';
import '../l10n/app_language.dart';
import '../messages/chat_recall_settings.dart';
import '../messages/notifications/notification_runtime.dart';
import '../navigation/app_theme.dart';
import '../navigation/client_shell.dart';
import '../navigation/home_top_bar_glass_settings.dart';
import '../navigation/tab_swipe_settings.dart';
import '../navigation/top_tab_double_tap_settings.dart';
import '../performance/background_work.dart';
import '../reading/reading_position_settings.dart';
import '../search/hot_search_preferences.dart';
import '../session/session_credential_vault.dart';
import '../session/web_dark_mode.dart';
import '../settings/app_preferences_store.dart';
import '../settings/background_blur_settings.dart';
import '../settings/photo_exif_settings.dart';
import '../sharing/poster/poster_options_settings.dart';
import '../supertopics/super_topic_preferences.dart';
import '../ui/app_ui.dart';
import 'weibo_probe_app.dart';

Future<void> _loadSecondaryPreferences() => Future.wait([
      IdentityDisplaySettings.instance.restore(),
      AppHaptics.load(),
      RepostGroupingSettings.load(),
      FeedActionsSettings.load(),
      IpLocationSettings.load(),
      ReadingPositionSettings.load(),
      BackgroundBlurSettings.load(),
      PhotoExifSettings.load(),
      DetailActionBarSettings.load(),
      TabSwipeSettings.load(),
      TopTabDoubleTapSettings.load(),
      SystemLongPressTimeout.load(),
      DisplayCornerRadius.load(),
      VideoPlaybackSettings.load(),
      PosterOptionsSettings.load(),
      DetailOrderSettings.load(),
      WebDarkModeSettings.load(),
      ComposerPreferences.load(),
      HotSearchPreferences.load(),
      SuperTopicPreferences.load(),
      EmojiPickerPreferences.load(),
    ]);

@visibleForTesting
void configureStartupImageCache() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    PaintingBinding.instance.imageCache.maximumSizeBytes = 80 << 20;
    PaintingBinding.instance.imageCache.maximumSize = 400;
  }
}

@visibleForTesting
Duration startupPostFrameDelay(TargetPlatform platform) => switch (platform) {
      TargetPlatform.iOS => const Duration(milliseconds: 420),
      TargetPlatform.android => const Duration(milliseconds: 250),
      _ => Duration.zero,
    };

Future<void> runWeiboApp() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureStartupImageCache();
  registerStreamMuxerLicenses();
  await AppPreferencesStore.instance.preload();
  await SessionCredentialVault.instance.preload();
  await SavedImageTracker.instance.preload();
  final loadedSecondaryEarly = AppPreferencesStore.instance.hasPersistedFile;
  final shellPreferences = ClientShellPreferences.load();
  await Future.wait([
    AppLanguage.instance.restore(),
    AppTheme.instance.restore(),
    HomeTopBarGlassSettings.load(),
    FeedRefreshSettings.load(),
    ChatRecallSettings.load(),
    if (loadedSecondaryEarly) _loadSecondaryPreferences(),
  ]);
  final notifications = NotificationRuntime();
  runApp(WeiboProbeApp(
      notifications: notifications, shellPreferences: await shellPreferences));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(notifications.captureLaunchTap().catchError((Object _) {}));
    scheduleStartupTask(
      startupPostFrameDelay(defaultTargetPlatform),
      () {
        unawaited(RuntimeDiagnostics.app.start());
        // WebView callback URLs can contain session tokens, even in debug builds.
        PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
        DiagnosticLog.app
            .record(DiagnosticEvent.startup, DiagnosticOutcome.started);
        unawaited(_initializeGlass());
        if (!loadedSecondaryEarly) {
          unawaited(_loadSecondaryPreferences().whenComplete(() =>
              unawaited(AppPreferencesStore.instance.flushLegacyChecks())));
        }
        MediaSystemControl.ensureInitialized();
        unawaited(notifications.initialize().catchError((Object _) {
          DiagnosticLog.app.record(
              DiagnosticEvent.notificationCheck, DiagnosticOutcome.unavailable,
              target: DiagnosticTarget.coldStart);
        }));
        unawaited(_openDiagnosticCache());
        unawaited(openNativeDiagnosticArchive());
      },
    );
  });
}

Future<void> _initializeGlass() async {
  try {
    // Release still uses adaptive quality. The debug monitor treats synthetic
    // and software-rendered frames as real-device performance failures.
    await LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);
  } catch (_) {
    DiagnosticLog.app
        .record(DiagnosticEvent.startup, DiagnosticOutcome.unavailable);
  }
}

Future<void> _openDiagnosticCache() async {
  try {
    final directory = await getApplicationCacheDirectory();
    await DiagnosticLog.app
        .attach(File('${directory.path}/weibo-diagnostics.json'));
    await DiagnosticLog.app.importFile(
        File('${directory.path}/weibo-diagnostics-background.json'));
  } catch (_) {
    // In-memory diagnostics remain available if the platform cache is unavailable.
  }
}
