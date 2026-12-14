import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../settings/app_preferences_store.dart';

/// UI preferences are separate from account credentials and survive logout.
class AppLanguage extends ChangeNotifier {
  AppLanguage(
      {Future<String?> Function()? read, Future<void> Function(String)? write})
      : _read = read,
        _write = write ??
            ((value) => AppPreferencesStore.instance
                .write(_key, value, legacy: _storage));
  static final instance = AppLanguage();
  static const _key = 'weibo.appearance.language';
  static const _legacyIosCheckedKey =
      'weibo.appearance.language.ios_legacy_checked';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _legacyDefaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
  );
  final Future<String?> Function()? _read;
  final Future<void> Function(String) _write;
  String _selection = 'system';
  String get selection => _selection;
  Locale? get locale => _selection == 'system' ? null : Locale(_selection);
  int _revision = 0;
  bool _checkedLegacyIos = false;
  Future<void> _writes = Future.value();
  Future<void> restore() async {
    final revision = _revision;
    try {
      final read = _read;
      final saved = read != null
          ? await read()
          : await _defaultRead(() => revision == _revision);
      if (revision != _revision) return;
      if (const ['system', 'zh', 'en'].contains(saved)) {
        _selection = saved!;
        notifyListeners();
      }
    } catch (_) {/* Keep the system default if storage is unavailable. */}
  }

  Future<String?> _defaultRead(bool Function() isCurrent) async {
    final store = AppPreferencesStore.instance;
    final saved = await store.read(_key, legacy: _storage);
    if (saved != null ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS ||
        _checkedLegacyIos ||
        !isCurrent()) {
      return saved;
    }
    _checkedLegacyIos = true;
    try {
      if (await store.read(_legacyIosCheckedKey) == 'true') {
        return null;
      }
    } catch (_) {
      return null;
    }
    if (!isCurrent()) return null;
    String? legacySaved;
    try {
      legacySaved = await _legacyDefaultStorage.read(key: _key);
    } catch (_) {
      // Leave unchecked so transient Keychain lockouts can retry on next launch.
      return null;
    }
    if (!isCurrent()) return null;
    if (const ['system', 'zh', 'en'].contains(legacySaved)) {
      try {
        await store.write(_key, legacySaved!, legacy: _storage);
      } catch (_) {}
      try {
        await store.write(_legacyIosCheckedKey, 'true');
      } catch (_) {}
      return legacySaved;
    }
    try {
      await store.write(_legacyIosCheckedKey, 'true');
    } catch (_) {}
    return null;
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
