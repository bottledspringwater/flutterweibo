import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract final class BackgroundBlurSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.background_blur';
  static const _channel = MethodChannel('weibo/recents_privacy');
  static final _enabled = ValueNotifier(false);
  static ValueListenable<bool> get enabled => _enabled;

  static Future<void> load() async {
    try {
      _enabled.value = await _storage.read(key: _key) == 'true';
    } catch (_) {
      _enabled.value = false;
    }
    await _updateRecentsPrivacy();
  }

  static Future<void> setEnabled(bool enabled) async {
    await _storage.write(key: _key, value: '$enabled');
    _enabled.value = enabled;
    await _updateRecentsPrivacy();
  }

  static Future<void> _updateRecentsPrivacy() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('setRecentsPrivacy', _enabled.value);
    } on MissingPluginException {
      // The Flutter shield also works without the optional native channel.
    }
  }
}
