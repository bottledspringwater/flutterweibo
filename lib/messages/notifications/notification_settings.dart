import 'package:flutter/foundation.dart';
import 'background_backoff.dart';
import 'background_check_record.dart';
import 'notification_types.dart';
import 'notification_store.dart';
import 'notification_cleanup.dart';

class NotificationPermissionDenied implements Exception {
  const NotificationPermissionDenied();
}

class NotificationSettings extends ChangeNotifier {
  NotificationSettings(
      {required this.store,
      required this.delivery,
      this.onChanged,
      this.onBaselineNeeded,
      this.onManualCheck,
      this.onReadBackoff});
  final NotificationStore store;
  final NotificationDelivery delivery;
  final Future<void> Function()? onChanged;
  final Future<void> Function()? onBaselineNeeded;
  final Future<BackgroundCheckRecord?> Function()? onManualCheck;
  final Future<BackgroundBackoffState> Function()? onReadBackoff;
  NotificationPreferences? preferences;
  bool permission = false, _disposed = false;
  Future<void> refresh() async {
    preferences = await store.read();
    try {
      permission = await delivery.granted();
    } finally {
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _changed(List<int> cancelled,
      {bool seedBaseline = false}) async {
    final baseline =
        seedBaseline && cancelled.isNotEmpty ? onBaselineNeeded?.call() : null;
    await cancelRetiredNotifications(store, delivery);
    await baseline;
    await refresh();
    await onChanged?.call();
  }

  Future<void> setEnabled(bool enabled) async {
    if (enabled && !await delivery.requestPermission()) {
      permission = false;
      if (!_disposed) notifyListeners();
      throw const NotificationPermissionDenied();
    }
    await _changed(await store.setEnabled(enabled), seedBaseline: enabled);
  }

  Future<void> setKind(NotificationKind kind, bool enabled) async {
    final prefs = await store.read();
    final kinds = {...prefs.kinds};
    if (enabled) {
      kinds.add(kind);
    } else {
      kinds.remove(kind);
    }
    if (prefs.kinds.contains(kind) == enabled) return;
    await _changed(await store.setCategories(kinds), seedBaseline: true);
  }

  Future<void> sendTestNotification() async {
    permission = await delivery.sendTestNotification();
    if (!_disposed) notifyListeners();
    if (!permission) throw const NotificationPermissionDenied();
  }

  Future<void> setInAppBadges(bool value) async {
    await store.setInAppBadges(value);
    await _changed([]);
  }

  Future<void> setMutedChatBadge(MutedChatBadgeStyle value) async {
    await store.setMutedChatBadge(value);
    await _changed([]);
  }

  Future<void> setWifiOnly(bool value) async {
    await store.setWifiOnly(value);
    await _changed([]);
  }

  Future<void> setKeepAlive(bool value) async {
    await store.setKeepAlive(value);
    await _changed([]);
  }

  Future<void> setHideDetails(bool value) async {
    await store.setHideDetails(value);
    await _changed([]);
  }

  Future<BackupNotificationPreferences> readBackupPreferences() async {
    final prefs = await store.read();
    return (
      enabled: prefs.enabled,
      inAppBadges: prefs.inAppBadges,
      mutedChatBadge: prefs.mutedChatBadge,
      kinds: Set<NotificationKind>.unmodifiable(prefs.kinds),
      wifiOnly: prefs.wifiOnly,
      keepAlive: prefs.keepAlive,
      hideDetails: prefs.hideDetails,
      quietHours: prefs.quietHours,
    );
  }

  Future<void> restoreBackupPreferences(
      BackupNotificationPreferences value) async {
    final hasPermission = await delivery.granted();
    final effectiveEnabled = value.enabled && hasPermission;
    final cancelled = await store.restoreBackupPreferences(
      enabled: effectiveEnabled,
      inAppBadges: value.inAppBadges,
      mutedChatBadge: value.mutedChatBadge,
      kinds: value.kinds,
      wifiOnly: value.wifiOnly,
      keepAlive: value.keepAlive,
      hideDetails: value.hideDetails,
      quietHours: value.quietHours,
    );
    await _changed(cancelled, seedBaseline: effectiveEnabled);
  }

  Future<void> setQuietHours(bool value) async {
    await store.setQuietHours(value);
    await _changed([]);
  }

  Future<BackgroundCheckRecord?> runManualCheck() async =>
      await onManualCheck?.call();

  Future<BackgroundBackoffState> readBackoff() async =>
      await onReadBackoff?.call() ?? BackgroundBackoffState.none;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
