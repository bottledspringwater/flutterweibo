import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import '../settings/app_preferences_store.dart';

typedef OfficialSettingsOwner = (String uid, int mobile, int desktop);

/// A local snapshot of the displayable fields, without the raw responses.
class OfficialSettingsSummary {
  OfficialSettingsSummary._(Map<String, String> values)
      : values = Map.unmodifiable(values);

  final Map<String, String> values;

  static const _history = {
    0: 'all',
    1: 'halfYear',
    2: 'oneYear',
    3: 'threeYears',
    4: 'custom',
  };
  static const _position = {1: 'bottomRight', 2: 'bottomCenter', 3: 'center'};
  static const _audience = {
    '所有人': 'everyone',
    '我的粉丝': 'followers',
    '好友圈': 'friends',
    '仅我自己': 'onlyMe',
    '我关注的人': 'following',
    '所有粉丝': 'followers',
  };
  static const _audienceByField = {
    'profileLikes': {'everyone', 'followers', 'friends', 'onlyMe'},
    'profileComments': {'everyone', 'followers', 'friends', 'onlyMe'},
    'allowedCommenters': {'everyone', 'following', 'followers'},
  };
  static const _textFields = {'nickname', 'bio', 'location'};
  static const _flagFields = {
    'localRestriction',
    'commentFirewall',
    'commentImages',
    'imageWatermark',
    'videoWatermark',
  };

  factory OfficialSettingsSummary.fromResponses({
    required Map<String, dynamic> privacy,
    required Map<String, dynamic> watermark,
    required Map<String, dynamic> profile,
  }) {
    if (privacy.containsKey('ok')) requireSuccess(privacy);
    requireSuccess(watermark);
    requireSuccess(profile);
    final privacyData = asMap(privacy['data']);
    final config = privacy['config'];
    final user = asMap(profile['data']);
    if (privacyData.isEmpty || config is! List || user.isEmpty) {
      throw const FormatException('Unrecognized official settings response');
    }

    final values = <String, String>{};
    void put(String field, String? value) {
      if (value != null) values[field] = value;
    }

    final seen = <String>{};
    for (final item in config) {
      final group = asMap(item);
      final children = group['children'];
      if (children is! List) continue;
      for (final item in children) {
        final control = asMap(item);
        final key = _text(control['keyName']);
        if (key == null) continue;
        final title = _text(control['title']) ?? '';
        final description = _text(control['desc']) ?? '';
        final field = _privacyField(key, title, description);
        if (field == null || !seen.add(field)) continue;
        final hiddenKey = _text(control['hiddenKey']);
        if (weiboFlag(group['hidden']) == true ||
            weiboFlag(control['hidden']) == true ||
            (hiddenKey != null &&
                weiboFlag(_at(privacyData, hiddenKey)) != true)) {
          continue;
        }
        final raw = _at(privacyData, key);
        if (field == 'history') {
          put(field, _history[_number(raw)]);
        } else if (_flagFields.contains(field) && control['type'] == 'switch') {
          final enabled = weiboFlag(raw);
          final reverse = weiboFlag(control['reverseValue']);
          if (enabled == null ||
              (control.containsKey('reverseValue') && reverse == null))
            continue;
          put(field, _flag(reverse == true ? !enabled : enabled));
        } else if (_audienceByField.containsKey(field) &&
            control['type'] == 'select') {
          final selected = _number(raw);
          if (field == 'allowedCommenters') {
            final kind = _number(_at(privacyData, 'privacy.privacy_type'));
            if (selected == null || !const {-1, 0, 4}.contains(kind)) continue;
            if (selected == 3 && (kind == -1 || kind == 0)) {
              put(field, 'followers');
              continue;
            }
          }
          final options = control['options'];
          if (selected == null || options is! List) continue;
          for (final item in options) {
            final option = asMap(item);
            if (_number(option['value']) != selected) continue;
            final value = _audience[_text(option['label'])];
            if (_audienceByField[field]!.contains(value)) put(field, value);
            break;
          }
        }
      }
    }

    final marks = [
      for (final key in ['nickname', 'logo', 'domain'])
        weiboFlag(watermark[key]),
    ];
    final image = marks.contains(true)
        ? true
        : marks.every((flag) => flag == false)
            ? false
            : null;
    put('imageWatermark', _flag(image));
    if (image == true) {
      put('watermarkPosition', _position[_number(watermark['position'])]);
    }
    put('videoWatermark', _flag(weiboFlag(watermark['videoWatermark'])));

    put('nickname', _text(user['screen_name']));
    put('bio', _text(user['description']));
    put('gender',
        switch (user['gender']) { 'm' => 'male', 'f' => 'female', _ => null });
    final province = _text(asMap(profile['province'])['${user['province']}']);
    if (province != null) {
      final city =
          _text(asMap(asMap(profile['city'])[province])['${user['city']}']);
      put('location',
          city == null || city == province ? province : '$province · $city');
    }
    return OfficialSettingsSummary._(values);
  }

  static String? _privacyField(String key, String title, String description) {
    switch (key) {
      case 'privacy.status_visible':
        return 'history';
      case 'privacy.comment':
        return 'allowedCommenters';
      case 'mention.cloud_blacklist':
        return 'commentFirewall';
    }
    if (title.contains('同城') &&
        (title.contains('限制') ||
            title.contains('关闭') ||
            title.contains('不展示'))) {
      return 'localRestriction';
    }
    final visibility = title.contains('可见') ||
        title.contains('可看') ||
        title.contains('看到') ||
        title.contains('展示');
    if (visibility && (title.contains('主页') || description.contains('主页'))) {
      if (title.contains('点赞') || title.contains('赞过')) return 'profileLikes';
      if (title.contains('评论')) return 'profileComments';
    }
    if (title.contains('允许') &&
        title.contains('评论') &&
        (title.contains('带图') || title.contains('图片'))) {
      return 'commentImages';
    }
    return null;
  }

  static Object? _at(Map<String, dynamic> data, String path) {
    Object? value = data;
    for (final key in path.split('.')) {
      if (value is! Map) return null;
      value = value[key];
    }
    return value;
  }

  static String? _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;
  static int? _number(Object? value) => value is int
      ? value
      : value is String
          ? int.tryParse(value)
          : null;
  static String? _flag(bool? value) => switch (value) {
        true => 'on',
        false => 'off',
        null => null,
      };

  factory OfficialSettingsSummary._fromCache(Map<String, dynamic> settings) {
    final values = <String, String>{};
    for (final MapEntry(key: field, value: raw) in settings.entries) {
      final value = _text(raw);
      if (value == null) continue;
      final known = switch (field) {
        'history' => _history.containsValue(value),
        'watermarkPosition' => _position.containsValue(value),
        'gender' => value == 'male' || value == 'female',
        _ when _flagFields.contains(field) => value == 'on' || value == 'off',
        _ => _textFields.contains(field) ||
            (_audienceByField[field]?.contains(value) ?? false),
      };
      if (known) values[field] = value;
    }
    return OfficialSettingsSummary._(values);
  }
}

class WeiboOfficialSettings extends ChangeNotifier {
  WeiboOfficialSettings({
    required this.owner,
    required this.hasDesktopCredential,
    required this.getJson,
    Future<String?> Function(String uid)? readCache,
    Future<void> Function(String uid, String value)? writeCache,
    Future<void> Function(String uid)? deleteCache,
  })  : _readCache = readCache ?? _read,
        _writeCache = writeCache ?? _write,
        _deleteCache = deleteCache ?? _delete;

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static String _key(String uid) => 'settings.official.v1.$uid';
  static Future<String?> _read(String uid) =>
      AppPreferencesStore.instance.read(_key(uid), legacy: _storage);
  static Future<void> _write(String uid, String value) =>
      AppPreferencesStore.instance.write(_key(uid), value, legacy: _storage);
  static Future<void> _delete(String uid) =>
      AppPreferencesStore.instance.delete(_key(uid), legacy: _storage);

  final OfficialSettingsOwner? Function() owner;
  final bool Function() hasDesktopCredential;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<String?> Function(String) _readCache;
  final Future<void> Function(String, String) _writeCache;
  final Future<void> Function(String) _deleteCache;
  OfficialSettingsOwner? _owner;
  int _revision = 0;
  OfficialSettingsSummary? _summary;
  DateTime? _updated;
  bool _loading = false, _failed = false, _stale = false, _disposed = false;
  Future<void> _cacheWrites = Future.value();

  OfficialSettingsSummary? get summary => owner() == _owner ? _summary : null;
  DateTime? get updated => summary == null ? null : _updated;
  bool get loading => owner() == _owner && _loading;
  bool get failed => owner() == _owner && _failed;
  bool get stale => summary != null && _stale;

  void accountChanged() {
    final next = owner();
    if (_disposed || next == _owner) return;
    _owner = next;
    _revision++;
    _summary = null;
    _updated = null;
    _loading = _failed = _stale = false;
    notifyListeners();
  }

  Future<void> clearCache(String uid) {
    if (!_disposed && _owner?.$1 == uid) {
      _revision++;
      _summary = null;
      _updated = null;
      _loading = _failed = _stale = false;
      notifyListeners();
    }
    return _queueCache(() => _deleteCache(uid));
  }

  Future<void> _queueCache(Future<void> Function() operation) {
    final queued = _cacheWrites.then((_) => operation());
    _cacheWrites = queued.catchError((Object _) {});
    return queued;
  }

  Future<void> refresh() async {
    accountChanged();
    final currentOwner = _owner;
    if (_disposed || currentOwner == null || _loading) return;
    final revision = _revision;
    bool current() =>
        !_disposed && revision == _revision && owner() == currentOwner;
    _loading = true;
    _failed = false;
    notifyListeners();
    final span = DiagnosticLog.app.begin(
      DiagnosticEvent.officialSettings,
      source: DiagnosticSource.desktop,
    );
    try {
      if (summary == null) {
        try {
          await _cacheWrites;
          if (!current()) return;
          final saved = await _readCache(currentOwner.$1);
          if (!current()) return;
          final cache = saved == null ? null : asMap(jsonDecode(saved));
          if (cache != null &&
              cache['uid'] == currentOwner.$1 &&
              cache['summary'] is Map) {
            _summary =
                OfficialSettingsSummary._fromCache(asMap(cache['summary']));
            _updated = DateTime.tryParse('${cache['updated']}');
            _stale = true;
            notifyListeners();
          }
        } catch (_) {
          // A missing or damaged cache must not prevent a live read.
        }
      }
      if (!current()) return;
      if (!hasDesktopCredential()) {
        span.finish(DiagnosticOutcome.needsSession);
        _failed = true;
        return;
      }
      Future<Map<String, dynamic>> read(String path,
          [Map<String, String>? query]) async {
        if (!current() || !hasDesktopCredential()) {
          throw StateError('Desktop identity unavailable');
        }
        final json = await getJson(Uri.https('weibo.com', path, query));
        if (!current() || !hasDesktopCredential()) {
          throw StateError('Desktop identity unavailable');
        }
        return json;
      }

      Future<void> verifyUid() async {
        final identity = await read('/ajax/statuses/config', {'type': 'uid'});
        requireSuccess(identity);
        if ('${identity['data']}' != currentOwner.$1) {
          throw StateError('Desktop account does not match');
        }
      }

      await verifyUid();
      final privacy = await read('/ajax/setting/getPrivacy');
      final watermark = await read('/ajax/setting/getWatermark');
      final profile = await read('/ajax/setting/getBasicInfo');
      await verifyUid();
      if (!current()) return;
      final result = OfficialSettingsSummary.fromResponses(
        privacy: privacy,
        watermark: watermark,
        profile: profile,
      );
      final now = DateTime.now();
      await _queueCache(() async {
        if (!current()) return;
        await _writeCache(
            currentOwner.$1,
            jsonEncode({
              'uid': currentOwner.$1,
              'updated': now.toUtc().toIso8601String(),
              'summary': result.values,
            }));
      }).catchError((Object _) {
        // Preserve the confirmed live summary when the store is unavailable.
      });
      if (!current()) return;
      _summary = result;
      _updated = now;
      _stale = false;
      span.finish(DiagnosticOutcome.succeeded);
    } catch (_) {
      if (!current()) return;
      _failed = true;
      _stale = summary != null;
      span.finish(DiagnosticOutcome.unavailable);
    } finally {
      if (current()) {
        _loading = false;
        notifyListeners();
      } else {
        span.finish(DiagnosticOutcome.cancelled);
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
