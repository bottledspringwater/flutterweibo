import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

enum FeedRefreshOrder { newestFirst, oldestFirst }

/// Persisted preferences for automatic timeline refresh behavior.
abstract final class FeedRefreshSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );

  static const _autoRefreshOnColdStartKey =
      'weibo.feed.auto_refresh_on_cold_start';

  static const _refreshOrderKey = 'weibo.feed.refresh_order';
  static final _refreshOrder =
      ValueNotifier<FeedRefreshOrder>(FeedRefreshOrder.newestFirst);
  static ValueListenable<FeedRefreshOrder> get refreshOrder => _refreshOrder;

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
    try {
      final raw = await AppPreferencesStore.instance
          .read(_refreshOrderKey, legacy: _storage);
      _refreshOrder.value = raw == FeedRefreshOrder.oldestFirst.name
          ? FeedRefreshOrder.oldestFirst
          : FeedRefreshOrder.newestFirst;
    } catch (_) {
      _refreshOrder.value = FeedRefreshOrder.newestFirst;
    }
  }

  static Future<void> setRefreshOrder(FeedRefreshOrder value) async {
    await AppPreferencesStore.instance
        .write(_refreshOrderKey, value.name, legacy: _storage);
    _refreshOrder.value = value;
  }

  static Future<void> setAutoRefreshOnColdStart(bool value) async {
    await AppPreferencesStore.instance
        .write(_autoRefreshOnColdStartKey, '$value', legacy: _storage);
    _autoRefreshOnColdStart.value = value;
  }

  @visibleForTesting
  static void resetForTest(
      {bool autoRefreshOnColdStart = true,
      FeedRefreshOrder refreshOrder = FeedRefreshOrder.newestFirst}) {
    _refreshOrder.value = refreshOrder;
    _autoRefreshOnColdStart.value = autoRefreshOnColdStart;
  }
}
