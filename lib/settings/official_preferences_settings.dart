import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../messages/notifications/weibo_notification_settings.dart';
import 'app_preferences_store.dart';
import 'official_preferences.dart';

/// Account and both session generations fence all requests, cache reads and UI.
/// Only settings-page opening and an explicit refresh should call [refresh].
class OfficialPreferencesSettings extends ChangeNotifier {
  OfficialPreferencesSettings(
      {required this.owner,
      required Future<Map<String, dynamic>> Function(Uri) getJson,
      Future<String?> Function(String)? readCache,
      Future<void> Function(String, String)? writeCache,
      DateTime Function()? now})
      : _getJson = getJson,
        _readCache = readCache ?? _read,
        _writeCache = writeCache ?? _write,
        _now = now ?? DateTime.now;
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static Future<String?> _read(String uid) => AppPreferencesStore.instance
      .read('settings.official.summary.$uid', legacy: _storage);
  static Future<void> _write(String uid, String value) =>
      AppPreferencesStore.instance
          .write('settings.official.summary.$uid', value, legacy: _storage);
  final WeiboNotificationOwner? Function() owner;
  final Future<Map<String, dynamic>> Function(Uri) _getJson;
  final Future<String?> Function(String) _readCache;
  final Future<void> Function(String, String) _writeCache;
  final DateTime Function() _now;
  WeiboNotificationOwner? _owner;
  OfficialPreferences? _preferences;
  DateTime? _checkedAt;
  bool loading = false, failed = false, stale = false, _disposed = false;
  int _version = 0;
  OfficialPreferences? get preferences =>
      owner() == _owner ? _preferences : null;
  DateTime? get checkedAt => owner() == _owner ? _checkedAt : null;
  bool get expired =>
      checkedAt == null ||
      _now().difference(checkedAt!) >= const Duration(hours: 6);

  void accountChanged() {
    final next = owner();
    if (next == _owner) return;
    _owner = next;
    _version++;
    _preferences = null;
    _checkedAt = null;
    loading = failed = stale = false;
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh({bool force = false}) async {
    if (_disposed) return;
    accountChanged();
    final active = _owner;
    if (active == null || loading && !force) return;
    final version = ++_version;
    bool current() => !_disposed && version == _version && owner() == active;
    loading = true;
    failed = false;
    notifyListeners();
    try {
      if (_preferences == null) {
        try {
          final cached = await _readCache(active.$1);
          if (!current()) return;
          if (cached != null) {
            final json = jsonDecode(cached);
            if (json is Map &&
                json['uid'] == active.$1 &&
                json['mobileGeneration'] == active.$2 &&
                json['desktopGeneration'] == active.$3 &&
                json['privacy'] is Map &&
                json['watermark'] is Map &&
                json['checkedAt'] is String) {
              final checked = DateTime.tryParse(json['checkedAt'] as String);
              if (checked != null && !checked.isAfter(_now())) {
                final restored = OfficialPreferences(
                    privacy: OfficialPrivacyPreferences.fromJson(
                        Map<String, dynamic>.from(json['privacy'] as Map)),
                    watermark: OfficialWatermarkPreferences.fromJson(
                        Map<String, dynamic>.from(json['watermark'] as Map)));
                _preferences = restored;
                _checkedAt = checked;
                stale = expired;
                notifyListeners();
                if (!force && !expired) return;
              }
            }
          }
        } catch (_) {/* A damaged cache never prevents a fresh read. */}
      }
      if (!force && _preferences != null && !expired) {
        stale = false;
        return;
      }
      final result = await OfficialPreferencesApi((uri) async {
        if (!current()) throw StateError('Account changed');
        final json = await _getJson(uri);
        if (!current()) throw StateError('Account changed');
        return json;
      }).fetch(active.$1);
      if (!current()) return;
      _preferences = result;
      _checkedAt = _now();
      stale = false;
      try {
        await _writeCache(
            active.$1,
            jsonEncode({
              'uid': active.$1,
              'mobileGeneration': active.$2,
              'desktopGeneration': active.$3,
              'checkedAt': _checkedAt!.toUtc().toIso8601String(),
              'privacy': result.privacy.toJson(),
              'watermark': result.watermark.toJson()
            }));
      } catch (_) {/* Preserve the confirmed live summary. */}
    } catch (_) {
      if (!current()) return;
      failed = true;
      stale = _preferences != null;
    } finally {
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
