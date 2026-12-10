import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Persists whether double-tapping the selected top navigation tab scrolls to top.
abstract final class TopTabDoubleTapSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.top_tab_double_tap_top';
  static final _enabled = ValueNotifier(true);
  static Future<void>? _pendingWrite;

  static ValueListenable<bool> get enabled => _enabled;

  static Future<void> load() async {
    try {
      await _pendingWrite?.catchError((Object _) {});
      final raw =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      _enabled.value = raw != 'false';
    } catch (_) {
      _enabled.value = true;
    }
  }

  static Future<void> setEnabled(bool enabled) {
    Future<void> write() async {
      await AppPreferencesStore.instance
          .write(_key, '$enabled', legacy: _storage);
      _enabled.value = enabled;
    }

    final previous = _pendingWrite;
    final operation = previous == null
        ? write()
        : previous.then((_) => write(), onError: (Object _) => write());
    late final Future<void> tracked;
    tracked = operation.whenComplete(() {
      if (identical(_pendingWrite, tracked)) _pendingWrite = null;
    });
    return _pendingWrite = tracked;
  }

  @visibleForTesting
  static void resetForTest({bool enabled = true}) {
    _enabled.value = enabled;
    _pendingWrite = null;
  }
}
