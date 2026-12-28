import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

enum EmojiPickerTab { recent, popular, others, themes, more }

/// Persisted last-used category tab for the emoji picker panel.
abstract final class EmojiPickerPreferences {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.emoji.picker_tab';
  static final _tab = ValueNotifier<EmojiPickerTab?>(null);

  static ValueListenable<EmojiPickerTab?> get tab => _tab;

  static Future<void> load() async {
    try {
      final raw =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      _tab.value = EmojiPickerTab.values.asNameMap()[raw];
    } catch (_) {
      _tab.value = null;
    }
  }

  static Future<void> setTab(EmojiPickerTab? value) async {
    _tab.value = value;
    await AppPreferencesStore.instance
        .write(_key, value?.name ?? '', legacy: _storage);
  }

  @visibleForTesting
  static void resetForTest({EmojiPickerTab? tab}) {
    _tab.value = tab;
  }
}
