import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// This onboarding hint is device-wide, independent of the signed-in account.
class LivePhotoHintStore {
  LivePhotoHintStore(
      {required Future<String?> Function() read,
      required Future<void> Function(String) write})
      : _read = read,
        _write = write;
  static const _key = 'weibo.ui.live_photo_hint_views';
  static const _storage = FlutterSecureStorage(
      aOptions:
          AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
      iOptions: IOSOptions(accountName: 'weibo_ui'));
  static final shared = LivePhotoHintStore(
      read: () => AppPreferencesStore.instance.read(_key, legacy: _storage),
      write: (value) =>
          AppPreferencesStore.instance.write(_key, value, legacy: _storage));
  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  Future<void> _pending = Future.value();
  bool _loaded = false;
  int _shown = 0;

  Future<bool> claim({bool Function()? isVisible}) {
    final result = _pending.then((_) async {
      if (!_loaded) {
        try {
          _shown = (int.tryParse(await _read() ?? '') ?? 0).clamp(0, 3);
        } catch (_) {/* Keep the session-local count. */}
        _loaded = true;
      }
      if (_shown >= 3 || isVisible?.call() == false) return false;
      _shown++;
      try {
        await _write('$_shown');
      } catch (_) {/* Never block viewing on hint storage. */}
      if (isVisible?.call() == false) {
        _shown--;
        try {
          await _write('$_shown');
        } catch (_) {
          /* Best-effort rollback for a viewer closed during persistence. */
        }
        return false;
      }
      return true;
    });
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
