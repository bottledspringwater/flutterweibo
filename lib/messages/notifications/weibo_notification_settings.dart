import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../diagnostics/diagnostic_log.dart';
import '../../settings/app_preferences_store.dart';
import 'weibo_notification_preferences.dart';

typedef WeiboNotificationOwner = (String, int, int);

/// Read-only official preferences. This controller owns neither login state nor
/// local system-notification permissions and never writes to Weibo.
class WeiboNotificationSettings extends ChangeNotifier {
  WeiboNotificationSettings({
    required this.owner,
    required Future<Map<String, dynamic>> Function(Uri) getJson,
    Future<String?> Function(String)? readCache,
    Future<void> Function(String, String)? writeCache,
    DateTime Function()? now,
  })  : _getJson = getJson,
        _readCache = readCache ?? _read,
        _writeCache = writeCache ?? _write,
        _now = now ?? DateTime.now;
  static const syncTtl = Duration(hours: 72);
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static Future<String?> _read(String uid) => AppPreferencesStore.instance
      .read('notification.official.$uid', legacy: _storage);
  static Future<void> _write(String uid, String value) =>
      AppPreferencesStore.instance
          .write('notification.official.$uid', value, legacy: _storage);
  final WeiboNotificationOwner? Function() owner;
  final Future<Map<String, dynamic>> Function(Uri) _getJson;
  final Future<String?> Function(String) _readCache;
  final Future<void> Function(String, String) _writeCache;
  final DateTime Function() _now;
  WeiboNotificationPreferences? _preferences;
  WeiboNotificationPreferences? get preferences =>
      owner() == _owner ? _preferences : null;
  bool loading = false, failed = false, stale = false, _disposed = false;
  WeiboNotificationOwner? _owner;
  DateTime? _checked;
  DateTime? _lastFailure;
  int _version = 0;

  void accountChanged() {
    final next = owner();
    if (next == _owner) return;
    _owner = next;
    _version++;
    _preferences = null;
    _checked = null;
    _lastFailure = null;
    loading = failed = stale = false;
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh({bool force = false}) async {
    if (_disposed) return;
    accountChanged();
    final currentOwner = _owner;
    if (currentOwner == null || (loading && !force)) return;
    final currentTime = _now();
    if (!force &&
        _checked != null &&
        !_checked!.isAfter(currentTime) &&
        currentTime.difference(_checked!) < syncTtl) return;
    if (!force &&
        _lastFailure != null &&
        !_lastFailure!.isAfter(currentTime) &&
        currentTime.difference(_lastFailure!) < const Duration(minutes: 10)) {
      return;
    }
    final version = ++_version;
    bool current() =>
        !_disposed && version == _version && owner() == currentOwner;
    loading = true;
    failed = false;
    notifyListeners();
    final span = DiagnosticLog.app.begin(
        DiagnosticEvent.notificationPreferences,
        source: DiagnosticSource.desktop);
    try {
      if (preferences == null) {
        try {
          final cached = await _readCache(currentOwner.$1);
          if (!current()) return;
          if (cached != null) {
            final json = jsonDecode(cached);
            if (json is Map &&
                json['uid'] == currentOwner.$1 &&
                json['settings'] is Map) {
              _preferences = WeiboNotificationPreferences.fromJson(
                  Map<String, dynamic>.from(json['settings'] as Map));
              final rawChecked = json['checkedAt'];
              if (rawChecked is String) {
                _checked = DateTime.tryParse(rawChecked);
              }
              final checkTime = _now();
              final fresh = !force &&
                  _checked != null &&
                  !_checked!.isAfter(checkTime) &&
                  checkTime.difference(_checked!) < syncTtl;
              stale = !fresh;
              notifyListeners();
              if (fresh) {
                span.finish(DiagnosticOutcome.succeeded);
                return;
              }
            }
          }
        } catch (_) {/* Cache failure does not prevent a live read. */}
      }
      final result = await WeiboNotificationPreferencesApi((uri) async {
        if (!current()) throw StateError('Account changed');
        final json = await _getJson(uri);
        if (!current()) throw StateError('Account changed');
        return json;
      }).fetch(currentOwner.$1);
      if (!current()) return;
      _preferences = result;
      _checked = _now();
      _lastFailure = null;
      stale = false;
      span.finish(DiagnosticOutcome.succeeded);
      try {
        await _writeCache(
            currentOwner.$1,
            jsonEncode({
              'uid': currentOwner.$1,
              'checkedAt': _checked!.toUtc().toIso8601String(),
              'settings': result.toJson(),
            }));
      } catch (_) {/* Keep the confirmed in-memory result. */}
    } catch (_) {
      if (!current()) return;
      _lastFailure = _now();
      failed = true;
      stale = preferences != null;
      span.finish(DiagnosticOutcome.unavailable);
    } finally {
      if (!current()) span.finish(DiagnosticOutcome.cancelled);
      if (current()) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _version++;
    super.dispose();
  }
}
