import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Persists whether horizontal swipes switch profile/Me tabs (off by default).
abstract final class ProfileTabSwipeSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.profile_horizontal_swipe';
  static final _enabled = ValueNotifier(false);
  static Future<void>? _pendingWrite;

  static ValueListenable<bool> get enabled => _enabled;

  static Future<void> load() async {
    try {
      await _pendingWrite?.catchError((Object _) {});
      _enabled.value =
          await AppPreferencesStore.instance.read(_key, legacy: _storage) ==
              'true';
    } catch (_) {
      _enabled.value = false;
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
}
