import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// UI preferences are separate from account credentials and survive logout.
class AppLanguage extends ChangeNotifier {
  AppLanguage(
      {Future<String?> Function()? read, Future<void> Function(String)? write})
      : _read = read ??
            (() => AppPreferencesStore.instance.read(_key, legacy: _storage)),
        _write = write ??
            ((value) => AppPreferencesStore.instance
                .write(_key, value, legacy: _storage));
  static final instance = AppLanguage();
  static const _key = 'weibo.appearance.language';
  static const _storage = FlutterSecureStorage(
      aOptions:
          AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'));
  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  String _selection = 'system';
  String get selection => _selection;
  Locale? get locale => _selection == 'system' ? null : Locale(_selection);
  int _revision = 0;
  Future<void> _writes = Future.value();
  Future<void> restore() async {
    final revision = _revision;
    try {
      final saved = await _read();
      if (revision != _revision) return;
      if (const ['system', 'zh', 'en'].contains(saved)) {
        _selection = saved!;
        notifyListeners();
      }
    } catch (_) {/* Keep the system default if storage is unavailable. */}
  }

  Future<void> select(String value) async {
    if (!const ['system', 'zh', 'en'].contains(value)) {
      throw ArgumentError.value(value);
    }
    final revision = ++_revision;
    final previous = _selection;
    _selection = value;
    notifyListeners();
    final operation = _writes.then((_) => _write(value));
    _writes = operation.catchError((Object _) {});
    try {
      await operation;
    } catch (_) {
      if (revision == _revision) {
        _selection = previous;
        notifyListeners();
      }
      rethrow;
    }
  }
}

Locale resolveAppLocale(Locale? locale) =>
    locale?.languageCode == 'zh' ? const Locale('zh') : const Locale('en');
