import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_preferences_store.dart';

abstract final class BackgroundBlurSettings {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.background_blur';
  static const _channel = MethodChannel('weibo/recents_privacy');
  static final _enabled = ValueNotifier(false);
  static final _screenLockedOrOff = ValueNotifier(false);
  static bool _handlerBound = false;

  static ValueListenable<bool> get enabled => _enabled;

  /// True while the platform reports the display is turning off or locked,
  /// avoiding painting a stale blur frame into the window buffer before wake.
  static ValueListenable<bool> get screenLockedOrOff => _screenLockedOrOff;

  static void ensurePlatformListener() {
    if (_handlerBound || kIsWeb) return;
    _handlerBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'screenLockState' && call.arguments is bool) {
        _screenLockedOrOff.value = call.arguments as bool;
      }
      return null;
    });
  }

  @visibleForTesting
  static void setScreenLockedOrOffForTest(bool locked) {
    _screenLockedOrOff.value = locked;
  }

  static Future<void> load() async {
    ensurePlatformListener();
    try {
      _enabled.value =
          await AppPreferencesStore.instance.read(_key, legacy: _storage) ==
              'true';
    } catch (_) {
      _enabled.value = false;
    }
    await _updateRecentsPrivacy();
  }

  static Future<void> setEnabled(bool enabled) async {
    await AppPreferencesStore.instance
        .write(_key, '$enabled', legacy: _storage);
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
