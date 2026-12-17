import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

abstract final class ChatRecallSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.chat.recall_confirmed_once';
  static bool _confirmed = false;
  static bool get hasConfirmedOnce => _confirmed;

  static Future<void> load() async {
    try {
      _confirmed =
          await AppPreferencesStore.instance.read(_key, legacy: _storage) ==
              'true';
    } catch (_) {
      _confirmed = false;
    }
  }

  static Future<void> markConfirmed() async {
    _confirmed = true;
    try {
      await AppPreferencesStore.instance.write(_key, 'true', legacy: _storage);
    } catch (_) {
      // Keep the confirmation for this session if storage is unavailable.
    }
  }

  @visibleForTesting
  static void resetForTest({bool confirmedOnce = false}) =>
      _confirmed = confirmedOnce;
}
