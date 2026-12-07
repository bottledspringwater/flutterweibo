import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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
        entry.value.value =
            await _storage.read(key: _key(entry.key)) != 'false';
      } catch (_) {
        entry.value.value = true;
      }
    }));
  }

  static Future<void> setEnabled(
      ReadingPositionOption option, bool enabled) async {
    await _storage.write(key: _key(option), value: '$enabled');
    _values[option]!.value = enabled;
  }
}
