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

  static final _autoRefreshOnColdStart = ValueNotifier<bool>(false);

  static ValueListenable<bool> get autoRefreshOnColdStart =>
      _autoRefreshOnColdStart;

  static const _resumeKey = 'weibo.feed.auto_refresh_on_resume';
  static final _resume = ValueNotifier<bool>(false);
  static ValueListenable<bool> get autoRefreshOnResume => _resume;

  static Future<void> setAutoRefreshOnResume(bool value) async {
    await AppPreferencesStore.instance
        .write(_resumeKey, '$value', legacy: _storage);
    _resume.value = value;
  }

  static Future<void> load() async {
    try {
      _resume.value = await AppPreferencesStore.instance
              .read(_resumeKey, legacy: _storage) ==
          'true';
    } catch (_) {
      _resume.value = false;
    }
    try {
      final raw = await AppPreferencesStore.instance
          .read(_autoRefreshOnColdStartKey, legacy: _storage);
      _autoRefreshOnColdStart.value = raw == 'true';
    } catch (_) {
      _autoRefreshOnColdStart.value = false;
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
    _resume.value = false;
    _autoRefreshOnColdStart.value = autoRefreshOnColdStart;
  }
}
