import 'package:flutter/foundation.dart';
import '../feed/feed_data.dart';
import '../l10n/copy.dart';
import '../messages/notifications/weibo_notification_settings.dart';
import 'official_profile.dart';

final _htmlTag = RegExp(r'<[^>]*>');
final _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _relationshipCode = RegExp(r'^(?:[0-9]|10)$');

class _Rejected implements Exception {
  const _Rejected([this.message]);
  final String? message;
}

/// Writes occur only after an explicit user save, once, then are read back.
/// Account/session fencing also runs inside the transport immediately before
/// sending. Private profile fields are never persisted by this controller.
class OfficialProfileSettings extends ChangeNotifier {
  OfficialProfileSettings(
      {required this.owner,
      required Future<Map<String, dynamic>> Function(Uri) getJson,
      required Future<Map<String, dynamic>> Function(
              Uri, Map<String, dynamic>, void Function())
          guardedPostJson,
      DateTime Function()? now})
      : _getJson = getJson,
        _guardedPostJson = guardedPostJson,
        _now = now ?? DateTime.now;
  final WeiboNotificationOwner? Function() owner;
  final Future<Map<String, dynamic>> Function(Uri) _getJson;
  final Future<Map<String, dynamic>> Function(
      Uri, Map<String, dynamic>, void Function()) _guardedPostJson;
  final DateTime Function() _now;
  WeiboNotificationOwner? _owner;
  OfficialProfile? _profile;
  int _version = 0;
  bool _disposed = false;
  bool loading = false, saving = false, failed = false, stale = false;
  bool saveFailed = false, writeUnconfirmed = false;
  String? saveMessage;
  DateTime? _checkedAt;
  OfficialProfile? get profile => owner() == _owner ? _profile : null;
  DateTime? get checkedAt => owner() == _owner ? _checkedAt : null;
  bool get canEdit =>
      profile != null &&
      !loading &&
      !saving &&
      !failed &&
      !stale &&
      !writeUnconfirmed;

  void accountChanged() {
    final next = owner();
    if (next == _owner) return;
    _owner = next;
    _version++;
    _profile = null;
    _checkedAt = null;
    loading = saving = failed = stale = saveFailed = writeUnconfirmed = false;
    saveMessage = null;
    if (!_disposed) notifyListeners();
  }

  void _ensure(WeiboNotificationOwner active, int version) {
    if (_disposed || owner() != active || _version != version)
      throw StateError('Account changed');
  }

  Future<Map<String, dynamic>> _read(
      Uri uri, WeiboNotificationOwner active, int version) async {
    _ensure(active, version);
    final json = await _getJson(uri);
    _ensure(active, version);
    return json;
  }

  Future<void> _verify(WeiboNotificationOwner active, int version) async {
    final json = await _read(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}),
        active,
        version);
    requireSuccess(json);
    if ('${json['data']}' != active.$1)
      throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent);
  }

  Future<OfficialProfile> _fetch(
      WeiboNotificationOwner active, int version) async {
    await _verify(active, version);
    final json = await _read(
        Uri.https('weibo.com', '/ajax/setting/getBasicInfo'), active, version);
    requireSuccess(json);
    return OfficialProfile.fromJson(json);
  }

  Future<void> refresh() async {
    if (_disposed) return;
    accountChanged();
    final active = _owner;
    if (active == null || loading || saving) return;
    final version = ++_version;
    loading = true;
    failed = false;
    notifyListeners();
    try {
      final result = await _fetch(active, version);
      _ensure(active, version);
      _profile = result;
      _checkedAt = _now();
      stale = false;
      saveFailed = writeUnconfirmed = false;
      saveMessage = null;
    } catch (_) {
      if (_disposed || owner() != active || _version != version) return;
      failed = true;
      stale = _profile != null;
    } finally {
      if (!_disposed && owner() == active && _version == version) {
        loading = false;
        notifyListeners();
      }
    }
  }

  /// Only one source field or one region pair can be saved at a time. Updating
  /// a birthday never silently changes its visibility, and unrelated fields
  /// are never copied into a save payload.
  Future<bool> save(Map<String, dynamic> changes) async {
    if (_disposed) return false;
    accountChanged();
    final active = _owner;
    if (active == null || !canEdit) return false;
    final before = _profile!;
    final version = ++_version;
    var dispatched = false;
    saving = true;
    saveFailed = false;
    saveMessage = null;
    notifyListeners();
    try {
      final expected = Map<String, dynamic>.from(changes);
      _validate(before, expected);
      await _verify(active, version);
      var route = '/ajax/setting/updateProfileBasic';
      var body = Map<String, dynamic>.from(expected);
      if (expected.containsKey('screen_name')) {
        final check = await _read(
            Uri.https('weibo.com', '/ajax/setting/checkNickNameVaild'),
            active,
            version);
        requireSuccess(check);
        final outer = check['data'];
        if (outer is! Map || outer['code'] is! String)
          throw const FormatException('Unknown nickname restriction');
        if (outer['code'] == '10000') {
          final detail = outer['data'];
          if (detail is! Map)
            throw const FormatException('Missing nickname restriction');
          final rawTime = detail['valid_time'];
          final validUntil = rawTime is String && rawTime.isNotEmpty
              ? DateTime.tryParse(rawTime)
              : null;
          if (rawTime != null && rawTime != '' && validUntil == null)
            throw const FormatException('Unknown nickname deadline');
          if (validUntil != null &&
              validUntil.isAfter(_now()) &&
              detail['is_modify'] != 'yes' &&
              detail['is_modify'] != 'no') {
            throw const FormatException(
                'Unknown nickname modification restriction');
          }
          if (validUntil != null &&
              validUntil.isAfter(_now()) &&
              detail['is_modify'] == 'no') {
            route = '/ajax/setting/updateNickNameVaild';
            body = {'nickname': expected['screen_name']};
          }
        }
      } else if (expected.containsKey('single')) {
        route = '/ajax/setting/updateProfileExtend';
      } else if (expected.containsKey('description')) {
        body['desc_empty'] = expected['description'] == '';
      }
      final result =
          await _guardedPostJson(Uri.https('weibo.com', route), body, () {
        _ensure(active, version);
        dispatched = true;
      });
      _ensure(active, version);
      // An explicit server rejection is different from a transport failure,
      // whose request may already have been committed.
      if (result['ok'] == 0 || result['ok'] == false || result['ok'] == -100) {
        throw _Rejected(_message(result));
      }
      requireSuccess(result);
      if (route == '/ajax/setting/updateNickNameVaild') {
        final outer = result['data'];
        if (outer is! Map || outer['code'] is! String) {
          throw const FormatException('Unknown nickname save response');
        }
        if (outer['code'] != '10000') throw _Rejected(_message(outer));
        if (outer['data'] is! Map)
          throw const FormatException('Missing nickname save result');
        final detail = outer['data'] as Map;
        if (detail['error'] != null && detail['error'] != '' ||
            detail['error_code'] != null && detail['error_code'] != 0) {
          throw _Rejected(_message(detail));
        }
      }
      final confirmed = await _fetch(active, version);
      _ensure(active, version);
      _profile = confirmed;
      _checkedAt = _now();
      if (!expected.entries
          .every((e) => '${confirmed.value(e.key)}' == '${e.value}')) {
        writeUnconfirmed = stale = true;
        saveFailed = true;
        return false;
      }
      stale = failed = writeUnconfirmed = false;
      return true;
    } catch (error) {
      if (_disposed || owner() != active || _version != version) return false;
      saveFailed = true;
      if (error is _Rejected) saveMessage = error.message;
      writeUnconfirmed = dispatched && error is! _Rejected;
      if (writeUnconfirmed) stale = true;
      return false;
    } finally {
      if (!_disposed && owner() == active && _version == version) {
        saving = false;
        notifyListeners();
      }
    }
  }

  static String? _message(Map json) {
    for (final key in ['msg', 'message', 'error']) {
      final raw = json[key];
      if (raw is String && raw.trim().isNotEmpty) {
        final plain = raw.replaceAll(_htmlTag, '').trim();
        return plain.length <= 300 ? plain : null;
      }
    }
    return null;
  }

  void _validate(OfficialProfile source, Map<String, dynamic> changes) {
    const allowed = {
      'screen_name',
      'description',
      'gender',
      'birthday',
      'birthday_visible',
      'single',
      'province',
      'city',
      'hometown_province',
      'hometown_city'
    };
    if (changes.isEmpty ||
        changes.keys
            .any((key) => !allowed.contains(key) || !source.hasField(key))) {
      throw const FormatException('Unavailable profile field');
    }
    final region =
        changes.containsKey('province') || changes.containsKey('city');
    final hometown = changes.containsKey('hometown_province') ||
        changes.containsKey('hometown_city');
    if (region || hometown) {
      final provinceKey = hometown ? 'hometown_province' : 'province';
      final cityKey = hometown ? 'hometown_city' : 'city';
      if (changes.length > 2 ||
          changes.keys.any((key) => key != provinceKey && key != cityKey) ||
          !changes.containsKey(provinceKey) ||
          region && hometown) {
        throw const FormatException('Incomplete region');
      }
      final province = changes[provinceKey];
      final city = changes[cityKey];
      if (province is! String ||
          !source.provinces.containsKey(province) ||
          (source.citiesFor(province).isNotEmpty &&
              (city is! String ||
                  !source.citiesFor(province).containsKey(city))) ||
          (source.citiesFor(province).isEmpty && changes.containsKey(cityKey)))
        throw const FormatException('Unknown region');
      return;
    }
    if (changes.length != 1)
      throw const FormatException('Save one field at a time');
    final key = changes.keys.single;
    final value = changes[key];
    switch (key) {
      case 'screen_name':
        if (value is! String || value.trim().isEmpty)
          throw const FormatException('Empty nickname');
      case 'description':
        if (value is! String)
          throw const FormatException('Invalid description');
      case 'gender':
        if (value != 'm' && value != 'f')
          throw const FormatException('Unknown gender');
      case 'birthday':
        if (value is! String || !_datePattern.hasMatch(value))
          throw const FormatException('Invalid birthday');
        final date = DateTime.tryParse(value);
        if (date == null ||
            date.year < 1900 ||
            date.isAfter(_now()) ||
            date.toIso8601String().substring(0, 10) != value)
          throw const FormatException('Invalid birthday');
      case 'birthday_visible':
        if (value != 2 && value != 3)
          throw const FormatException('Unknown birthday visibility');
      case 'single':
        if (value is! String || !_relationshipCode.hasMatch(value))
          throw const FormatException('Unknown relationship');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _version++;
    super.dispose();
  }
}
