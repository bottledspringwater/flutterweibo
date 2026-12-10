import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Persisted preferences for automatic timeline refresh behavior.
abstract final class FeedRefreshSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );

  static const _autoRefreshOnColdStartKey =
      'weibo.feed.auto_refresh_on_cold_start';

  static final _autoRefreshOnColdStart = ValueNotifier<bool>(true);

  static ValueListenable<bool> get autoRefreshOnColdStart =>
      _autoRefreshOnColdStart;

  static Future<void> load() async {
    try {
      final raw = await AppPreferencesStore.instance
          .read(_autoRefreshOnColdStartKey, legacy: _storage);
      _autoRefreshOnColdStart.value = raw == null ? true : raw != 'false';
    } catch (_) {
      _autoRefreshOnColdStart.value = true;
    }
  }

  static Future<void> setAutoRefreshOnColdStart(bool value) async {
    await AppPreferencesStore.instance
        .write(_autoRefreshOnColdStartKey, '$value', legacy: _storage);
    _autoRefreshOnColdStart.value = value;
  }

  @visibleForTesting
  static void resetForTest({bool autoRefreshOnColdStart = true}) {
    _autoRefreshOnColdStart.value = autoRefreshOnColdStart;
  }
}
