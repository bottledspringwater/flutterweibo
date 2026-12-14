import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/app_preferences_store.dart';

/// A device preference; account identity and membership permissions stay intact.
class IdentityDisplaySettings extends ChangeNotifier {
  IdentityDisplaySettings(
      {Future<String?> Function()? read, Future<void> Function(String)? write})
      : _read = read ??
            (() => AppPreferencesStore.instance.read(_key, legacy: _storage)),
        _write = write ??
            ((value) => AppPreferencesStore.instance
                .write(_key, value, legacy: _storage));

  static final instance = IdentityDisplaySettings();
  static const _key = 'weibo.appearance.show_membership';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  bool _showMembership = true;
  bool _persisted = true;
  bool get showMembership => _showMembership;
  int _revision = 0;
  int _persistedRevision = 0;
  bool _disposed = false;
  Future<void> _writes = Future.value();
  Future<void>? _restoring;

  Future<void> restore() {
    if (_revision != 0 || _disposed) return Future.value();
    return _restoring ??= _restore().whenComplete(() => _restoring = null);
  }

  Future<void> _restore() async {
    try {
      final saved = await _read();
      if (_disposed || _persistedRevision != 0) return;
      _persisted = saved != 'false';
      if (_revision != 0) return;
      _showMembership = _persisted;
      notifyListeners();
    } catch (_) {
      // An unavailable store must not prevent startup.
    }
  }

  Future<void> setShowMembership(bool show) async {
    if (_disposed) return;
    final revision = ++_revision;
    _showMembership = show;
    final operation = _writes.then((_) async {
      await _write('$show');
      _persisted = show;
      _persistedRevision = revision;
    });
    _writes = operation.catchError((Object _) {});
    notifyListeners();
    try {
      await operation;
    } catch (_) {
      if (!_disposed && revision == _revision) await _restoring;
      if (!_disposed && revision == _revision) {
        _showMembership = _persisted;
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

class IdentityDisplayScope extends InheritedWidget {
  const IdentityDisplayScope(
      {super.key, required this.settings, required super.child});
  final IdentityDisplaySettings settings;

  static IdentityDisplaySettings of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<IdentityDisplayScope>()
          ?.settings ??
      IdentityDisplaySettings.instance;

  @override
  bool updateShouldNotify(IdentityDisplayScope oldWidget) =>
      oldWidget.settings != settings;
}
