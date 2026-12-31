import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../../diagnostics/diagnostic_log.dart';
import '../../l10n/app_localizations.dart';
import 'notification_types.dart';
import 'notification_text.dart';

class NotificationPlatform
    implements NotificationDelivery, NotificationSnippetSource {
  @override
  final NotificationSnippetLoader? loadSnippet;
  NotificationPlatform(
      {required this.localizations,
      this.loadSnippet,
      FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();
  static const _settingsChannel = MethodChannel('weibo/notification_settings');
  static bool get supportsBatteryOptimizationSettings =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool?> ignoringBatteryOptimizations() async {
    if (!supportsBatteryOptimizationSettings) return null;
    return _settingsChannel.invokeMethod<bool>('ignoringBatteryOptimizations');
  }

  static Future<void> openBatteryOptimizationSettings() async {
    if (!supportsBatteryOptimizationSettings) return;
    await _settingsChannel
        .invokeMethod<void>('openBatteryOptimizationSettings');
  }

  static Future<bool> hasAutoStartSettings() async {
    if (!supportsBatteryOptimizationSettings) return false;
    try {
      return await _settingsChannel
              .invokeMethod<bool>('hasAutoStartSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openAutoStartSettings() async {
    if (!supportsBatteryOptimizationSettings) return false;
    final outcome =
        await _settingsChannel.invokeMethod<Object?>('openAutoStartSettings');
    return outcome == 'oem' || outcome == true;
  }

  static Future<void> openAppSettings() =>
      _settingsChannel.invokeMethod<void>('open');

  final Future<AppLocalizations> Function() localizations;
  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _initializing;
  void Function(NotificationTap)? onTap;
  Future<void> initialize() =>
      _initializing ??= _initialize().catchError((Object error) {
        _initializing = null;
        throw error;
      });
  Future<void> _initialize() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      _settingsChannel.setMethodCallHandler((call) async {
        if (call.method != 'onNotificationTap') return;
        if (call.arguments case final String raw) {
          final tap = NotificationTap.parse(raw);
          if (tap != null) onTap?.call(tap);
        }
      });
    }
    await _plugin.initialize(
        settings: const InitializationSettings(
            android: AndroidInitializationSettings('ic_notification'),
            iOS: DarwinInitializationSettings(
                requestAlertPermission: false,
                requestSoundPermission: false,
                requestBadgePermission: false,
                defaultPresentAlert: false,
                defaultPresentSound: false,
                defaultPresentBadge: false,
                defaultPresentBanner: false,
                defaultPresentList: false)),
        onDidReceiveNotificationResponse: (response) {
          final tap = NotificationTap.parse(response.payload);
          if (tap != null) onTap?.call(tap);
        });
    if (!supportsBatteryOptimizationSettings) return;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;
    for (final kind in NotificationKind.values) {
      try {
        await android.deleteNotificationChannel(
            channelId: 'weibo_messages_${kind.name}');
      } catch (_) {
        // Old channels may already be gone, and cleanup must not block delivery.
      }
    }
  }

  Future<NotificationTap?> launchTap() async {
    await initialize();
    String? nativePayload;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        nativePayload = await _settingsChannel
            .invokeMethod<String>('consumeLaunchTapPayload');
      } on MissingPluginException {
        // Older hosts only expose the plugin launch details.
      } on PlatformException {
        // Keep the plugin path available when the scene bridge fails.
      }
    }
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final pluginTap = launch?.didNotificationLaunchApp == true
        ? NotificationTap.parse(launch?.notificationResponse?.payload)
        : null;
    return pluginTap ?? NotificationTap.parse(nativePayload);
  }

  @override
  Future<bool> granted() async {
    await initialize();
    if (defaultTargetPlatform == TargetPlatform.android)
      return await _plugin
              .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>()
              ?.areNotificationsEnabled() ??
          false;
    if (defaultTargetPlatform == TargetPlatform.iOS)
      return (await _plugin
                  .resolvePlatformSpecificImplementation<
                      IOSFlutterLocalNotificationsPlugin>()
                  ?.checkPermissions())
              ?.isEnabled ??
          false;
    return false;
  }

  @override
  Future<bool> requestPermission() async {
    await initialize();
    if (defaultTargetPlatform == TargetPlatform.android)
      return await _plugin
              .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>()
              ?.requestNotificationsPermission() ??
          false;
    if (defaultTargetPlatform == TargetPlatform.iOS)
      return await _plugin
              .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin>()
              ?.requestPermissions(alert: true, sound: true, badge: false) ??
          false;
    return false;
  }

  @override
  Future<bool> sendTestNotification() async {
    if (!await granted() && !await requestPermission()) return false;
    final s = await localizations();
    await _plugin.show(
        // Regular IDs use a multiple of eight plus a category index (0–5).
        id: 0x7fffffff,
        title: s.notificationTestTitle,
        notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
                'weibo_messages_v2_test', s.notificationTestTitle,
                importance: Importance.high,
                priority: Priority.high,
                autoCancel: true),
            iOS: const DarwinNotificationDetails(
                presentAlert: true,
                presentBanner: true,
                presentList: true,
                presentSound: true,
                presentBadge: false)));
    return true;
  }

  @override
  Future<void> show(NotificationNotice notice) async {
    await initialize();
    final s = await localizations();
    final label = notificationKindLabel(s, notice.kind);
    final preview = notice.messagePreview;
    final body =
        notice.senderTitle != null && preview != null && preview.isNotEmpty
            ? (notice.count > 1 && notice.chatId != null
                ? '[${notice.count}] $preview'
                : preview)
            : notice.senderTitle == null &&
                    notice.kind == NotificationKind.followers
                ? s.notificationFollowerCount(notice.count)
                : s.notificationUnreadCount(notice.count);
    final span = DiagnosticLog.app.begin(DiagnosticEvent.notificationDelivery,
        target: DiagnosticTarget.background);
    try {
      await _plugin.show(
          id: notice.id,
          title: notice.senderTitle ?? label,
          body: body,
          payload: notice.encode(),
          notificationDetails: NotificationDetails(
              android: AndroidNotificationDetails(
                  'weibo_messages_v2_${notice.kind.name}', label,
                  groupKey: 'weibo.group.${notice.kind.name}',
                  importance: Importance.high,
                  priority: Priority.high,
                  visibility: NotificationVisibility.private,
                  autoCancel: true),
              iOS: DarwinNotificationDetails(
                  presentAlert: true,
                  presentBanner: true,
                  presentList: true,
                  presentSound: true,
                  presentBadge: false,
                  threadIdentifier: 'weibo.${notice.kind.name}')));
      span.finish(DiagnosticOutcome.succeeded, count: 1);
    } catch (_) {
      span.finish(DiagnosticOutcome.failed);
      rethrow;
    }
  }

  @override
  Future<void> cancel(int id) async {
    await initialize();
    await _plugin.cancel(id: id);
  }

  Future<void> openSettings() => openAppSettings();
}
