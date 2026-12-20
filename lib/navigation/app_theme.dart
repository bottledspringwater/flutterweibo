import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/app_preferences_store.dart';

/// Device-wide appearance preferences, independent of account login and logout.
class AppTheme extends ChangeNotifier {
  AppTheme({
    Future<String?> Function()? read,
    Future<void> Function(String)? write,
    Future<String?> Function()? readPureBlack,
    Future<void> Function(String)? writePureBlack,
  })  : _read = read ??
            (() =>
                AppPreferencesStore.instance.read(_modeKey, legacy: _storage)),
        _write = write ??
            ((value) => AppPreferencesStore.instance
                .write(_modeKey, value, legacy: _storage)),
        _readPureBlack = readPureBlack ??
            (() => AppPreferencesStore.instance
                .read(_pureBlackKey, legacy: _storage)),
        _writePureBlack = writePureBlack ??
            ((value) => AppPreferencesStore.instance
                .write(_pureBlackKey, value, legacy: _storage));

  static final instance = AppTheme();
  static const _modeKey = 'weibo.appearance.theme_mode';
  static const _pureBlackKey = 'weibo.appearance.pure_black';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  final Future<String?> Function() _readPureBlack;
  final Future<void> Function(String) _writePureBlack;

  ThemeMode _mode = ThemeMode.system;
  ThemeMode _persistedMode = ThemeMode.system;
  bool _pureBlack = false;
  bool _persistedPureBlack = false;
  ThemeMode get mode => _mode;
  bool get pureBlack => _pureBlack;

  int _modeRevision = 0;
  int _pureBlackRevision = 0;
  bool _disposed = false;
  Future<void> _writes = Future.value();

  Future<void> restore() async {
    await Future.wait([
      if (_modeRevision == 0)
        _restore(_read, (saved) {
          if (_modeRevision != 0) return;
          _mode = _persistedMode = ThemeMode.values
                  .where((mode) => mode.name == saved)
                  .firstOrNull ??
              ThemeMode.system;
        }),
      if (_pureBlackRevision == 0)
        _restore(_readPureBlack, (saved) {
          if (_pureBlackRevision != 0) return;
          _pureBlack = _persistedPureBlack = saved == 'true';
        }),
    ]);
    if (!_disposed) notifyListeners();
  }

  Future<void> _restore(
    Future<String?> Function() read,
    void Function(String?) apply,
  ) async {
    try {
      final saved = await read();
      if (!_disposed) apply(saved);
    } catch (_) {
      // Keep the current preference if this key cannot be read.
    }
  }

  Future<void> select(ThemeMode mode) => _save(mode: mode);

  Future<void> setPureBlack(bool enabled) => _save(
        mode: enabled && _mode == ThemeMode.light ? ThemeMode.dark : null,
        pureBlack: enabled,
      );

  Future<void> restoreAppearance(ThemeMode mode, bool pureBlack) =>
      _save(mode: mode, pureBlack: pureBlack);

  Future<void> _save({ThemeMode? mode, bool? pureBlack}) async {
    if (_disposed) return;
    final modeRevision = mode == null ? null : ++_modeRevision;
    final pureBlackRevision = pureBlack == null ? null : ++_pureBlackRevision;
    if (mode != null) _mode = mode;
    if (pureBlack != null) _pureBlack = pureBlack;

    final operation = _writes.then((_) async {
      final previousMode = _persistedMode;
      if (mode != null) {
        await _write(mode.name);
        _persistedMode = mode;
      }
      if (pureBlack != null) {
        try {
          await _writePureBlack(pureBlack.toString());
          _persistedPureBlack = pureBlack;
        } catch (_) {
          if (_persistedMode != previousMode) {
            await _write(previousMode.name);
            _persistedMode = previousMode;
          }
          rethrow;
        }
      }
    });
    _writes = operation.catchError((Object _) {});
    notifyListeners();

    try {
      await operation;
    } catch (_) {
      if (!_disposed) {
        if (modeRevision == _modeRevision) _mode = _persistedMode;
        if (pureBlackRevision == _pureBlackRevision) {
          _pureBlack = _persistedPureBlack;
        }
        notifyListeners();
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
