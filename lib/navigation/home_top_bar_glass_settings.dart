import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract final class HomeTopBarGlassSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.home_top_bar_glass';
  static final _enabled = ValueNotifier(true);
  static ValueListenable<bool> get enabled => _enabled;

  static Future<void> load() async {
    try {
      _enabled.value = await _storage.read(key: _key) != 'false';
    } catch (_) {
      _enabled.value = true;
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    await _storage.write(key: _key, value: '$enabled');
    _enabled.value = enabled;
  }
}
