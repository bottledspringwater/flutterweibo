import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Global "show IP location" preference (posts, comments and profiles).
abstract final class IpLocationSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.show_ip_location';
  static final _enabled = ValueNotifier(true);

  static ValueListenable<bool> get enabled => _enabled;

  static Future<void> load() async {
    try {
      _enabled.value = await _storage.read(key: _key) != 'false';
    } catch (_) {
      _enabled.value = true;
    }
  }

  static Future<void> setEnabled(bool value) async {
    await _storage.write(key: _key, value: '$value');
    _enabled.value = value;
  }
}
