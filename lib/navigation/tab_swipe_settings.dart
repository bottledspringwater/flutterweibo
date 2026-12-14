import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// Persists the shared preference for switching tabs with a horizontal swipe.
abstract final class TabSwipeSettings {
  static const _legacyStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.navigation.tab_horizontal_swipe';
  static final _enabled = ValueNotifier<bool>(true);
  static Future<void>? _pendingWrite;

  static ValueListenable<bool> get enabled => _enabled;

  static Future<void> load() async {
    try {
      await _pendingWrite?.catchError((Object _) {});
      final store = AppPreferencesStore.instance;
      final saved = await store.read(_key, legacy: _legacyStorage);
      if (saved != null) {
        _enabled.value = saved == 'true';
        return;
      }

      // Older ClientShell builds stored these options under appearance.
      const legacy = FlutterSecureStorage(
        aOptions: AndroidOptions(resetOnError: false),
      );
      Future<String?> readPrevious(String option) async =>
          await store.read('weibo.navigation.$option', legacy: legacy) ??
          await store.read('weibo.appearance.$option', legacy: _legacyStorage);

      final home = await readPrevious('home_horizontal_swipe');
      final messages = await readPrevious('messages_horizontal_swipe');
      _enabled.value = home != 'false' && messages != 'false';
    } catch (_) {
      _enabled.value = true;
    }
  }

  static Future<void> setEnabled(bool value) {
    Future<void> write() async {
      await AppPreferencesStore.instance
          .write(_key, value ? 'true' : 'false', legacy: _legacyStorage);
      _enabled.value = value;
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
