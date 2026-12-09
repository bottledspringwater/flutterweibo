import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

enum ReadingPositionOption { home, profileRecording, profilePrompt }

abstract final class ReadingPositionSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static final _values = {
    for (final option in ReadingPositionOption.values)
      option: ValueNotifier(true),
  };

  static String _key(ReadingPositionOption option) =>
      'weibo.appearance.reading_position.${option.name}';

  static ValueListenable<bool> enabled(ReadingPositionOption option) =>
      _values[option]!;

  static Future<void> load() async {
    await Future.wait(_values.entries.map((entry) async {
      try {
        entry.value.value = await AppPreferencesStore.instance
                .read(_key(entry.key), legacy: _storage) !=
            'false';
      } catch (_) {
        entry.value.value = true;
      }
    }));
  }

  static Future<void> setEnabled(
      ReadingPositionOption option, bool enabled) async {
    await AppPreferencesStore.instance
        .write(_key(option), '$enabled', legacy: _storage);
    _values[option]!.value = enabled;
  }
}
