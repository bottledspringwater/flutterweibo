import 'dart:convert';
import 'dart:ui' show Locale;

import '../feed/feed_data.dart';
import '../l10n/app_localizations.dart';
import '../l10n/copy.dart';

Map<String, dynamic> _copy(Map<String, dynamic> value) =>
    Map<String, dynamic>.from(jsonDecode(jsonEncode(value)) as Map);

int? _integer(Object? value) => value is int
    ? value
    : value is String
        ? int.tryParse(value)
        : null;
bool? _flag(Object? value) => switch (_integer(value)) {
      0 => false,
      1 => true,
      _ => null,
    };
Object? _path(Map<String, dynamic> data, String path) {
  Object? value = data;
  for (final key in path.split('.')) {
    if (value is! Map) return null;
    value = value[key];
  }
  return value;
}

class OfficialPrivacyOption {
  const OfficialPrivacyOption(this.value, this.label);
  final Object? value;
  final String label;
}

class OfficialPrivacyItem {
  const OfficialPrivacyItem(
      {required this.key,
      required this.title,
      required this.description,
      required this.type,
      required this.value,
      required this.options,
      this.reverse = false,
      this.disabled = false});
  final String key, title, description, type;
  final Object? value;
  final List<OfficialPrivacyOption> options;
  final bool reverse, disabled;
  bool? get switchValue {
    final flag = _flag(value);
    return flag == null
        ? null
        : reverse
            ? !flag
            : flag;
  }

  String? get currentLabel {
    for (final option in options) {
      if (option.value == value) return option.label;
    }
    return null;
  }
}

/// The official page supplies each account's field catalog and choices. Never
/// infer a missing value as public, disabled, or an available permission.
class OfficialPrivacyPreferences {
  OfficialPrivacyPreferences.fromJson(Map<String, dynamic> json)
      : _raw = _copy(json) {
    if (json['data'] is! Map ||
        (json['data'] as Map).isEmpty ||
        json['config'] is! List ||
        (json['config'] as List).isEmpty) {
      throw const FormatException('Missing official privacy catalog');
    }
  }
  final Map<String, dynamic> _raw;
  Map<String, dynamic> toJson() => _copy(_raw);
  List<OfficialPrivacyItem> get items =>
      itemsFor(lookupAppLocalizations(const Locale('zh')));

  List<OfficialPrivacyItem> itemsFor(AppLocalizations strings) {
    final data = Map<String, dynamic>.from(_raw['data'] as Map);
    final result = <OfficialPrivacyItem>[];
    for (final group in _raw['config'] as List) {
      if (group is! Map || _hidden(group['hidden'])) continue;
      final children = group['children'];
      if (children is! List) continue;
      for (final field in children) {
        if (field is! Map || _hidden(field['hidden'])) continue;
        final key = field['keyName'];
        final title = field['title'];
        if (key is! String || title is! String || title.trim().isEmpty)
          continue;
        final hiddenKey = field['hiddenKey'];
        if (hiddenKey is String && !_truthy(_path(data, hiddenKey))) continue;
        var value = _path(data, key);
        if (key == 'privacy.status_visible' &&
            (_integer(value) == null || _integer(value)! < 0)) continue;
        if (key == 'privacy.video_visible' ||
            key == 'privacy.article_visible') {
          final flag = key == 'privacy.video_visible'
              ? 'show_video_visible'
              : 'show_article_visible';
          if (!_truthy(_path(data, 'mention.$flag')) ||
              _integer(_path(data, 'privacy.status_visible')) == 0) continue;
        }
        final options = <OfficialPrivacyOption>[];
        final rawOptions = field['options'];
        if (rawOptions is List) {
          for (final option in rawOptions) {
            if (option is Map &&
                option['label'] is String &&
                option.containsKey('value')) {
              options.add(OfficialPrivacyOption(
                  option['value'], option['label'] as String));
            }
          }
        }
        if (key == 'privacy.comment') {
          final privacyType = _integer(_path(data, 'privacy.privacy_type'));
          if (privacyType == -1) {
            options.add(
                OfficialPrivacyOption(3, strings.officialOptionMyFollowers));
          } else if (privacyType != null &&
              privacyType >= 0 &&
              privacyType <= 4) {
            final comment = _integer(value);
            if (privacyType != 4 && comment != null)
              value = comment + privacyType;
            options.addAll([
              OfficialPrivacyOption(3, strings.officialOptionAllFollowers),
              OfficialPrivacyOption(4, strings.officialOptionFollowed7Days),
              OfficialPrivacyOption(5, strings.officialOptionFollowed100Days),
            ]);
          }
          if (_truthy(_path(data, 'privacy.tiefen'))) {
            options
                .add(OfficialPrivacyOption(6, strings.officialOptionCoreFans));
          }
        }
        if (key == 'privacy.status_visible') {
          options.addAll([
            OfficialPrivacyOption(0, strings.officialOptionAllTime),
            OfficialPrivacyOption(3, strings.officialOptionLast3Years),
            OfficialPrivacyOption(2, strings.officialOptionLast1Year),
            OfficialPrivacyOption(1, strings.officialOptionLastHalfYear),
            OfficialPrivacyOption(4, strings.officialOptionCustomTime),
          ]);
          if (_integer(value) == 4) {
            final year = _integer(_path(data, 'privacy.status_visible_y'));
            if (year != null && year >= 2009) {
              options.removeWhere((o) => o.value == 4);
              options.add(OfficialPrivacyOption(
                  4, strings.officialOptionCustomYear('$year')));
            }
          }
        }
        result.add(OfficialPrivacyItem(
            key: key,
            title: title,
            description: field['desc'] is String ? field['desc'] as String : '',
            type: field['type'] is String ? field['type'] as String : '',
            value: value,
            options: List.unmodifiable(options),
            reverse: _truthy(field['reverseValue']),
            disabled: _truthy(field['disabled']) ||
                (key == 'privacy.comment' &&
                    _truthy(_path(data, 'mention.green_mode')))));
      }
    }
    return List.unmodifiable(result);
  }

  static bool _hidden(Object? value) => _truthy(value);
  static bool _truthy(Object? value) => value == true || _integer(value) == 1;
}

class OfficialWatermarkPreferences {
  OfficialWatermarkPreferences.fromJson(Map<String, dynamic> json)
      : _raw = _copy(json) {
    if (!['nickname', 'logo', 'domain', 'position', 'videoWatermark']
        .any(json.containsKey)) {
      throw const FormatException('Missing official watermark preferences');
    }
  }
  final Map<String, dynamic> _raw;
  Map<String, dynamic> toJson() => _copy(_raw);
  bool? get imageEnabled {
    final flags =
        ['nickname', 'logo', 'domain'].map((k) => _flag(_raw[k])).toList();
    if (flags.contains(true)) return true;
    return flags.every((v) => v == false) ? false : null;
  }

  bool? get videoEnabled => _flag(_raw['videoWatermark']);
  int? get position =>
      switch (_integer(_raw['position'])) { 1 => 1, 2 => 2, 3 => 3, _ => null };
}

class OfficialPreferences {
  const OfficialPreferences({required this.privacy, required this.watermark});
  final OfficialPrivacyPreferences privacy;
  final OfficialWatermarkPreferences watermark;
}

class OfficialPreferencesApi {
  const OfficialPreferencesApi(this.getJson);
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  Future<OfficialPreferences> fetch(String uid) async {
    final identity = await getJson(
        Uri.https('weibo.com', '/ajax/statuses/config', {'type': 'uid'}));
    requireSuccess(identity);
    if ('${identity['data']}' != uid) {
      throw const FeedException(Copy.yourDesktopLoginBelongsToADifferent);
    }
    final privacy =
        await getJson(Uri.https('weibo.com', '/ajax/setting/getPrivacy'));
    requireSuccess(privacy);
    final parsedPrivacy = OfficialPrivacyPreferences.fromJson(privacy);
    final watermark =
        await getJson(Uri.https('weibo.com', '/ajax/setting/getWatermark'));
    requireSuccess(watermark);
    return OfficialPreferences(
        privacy: parsedPrivacy,
        watermark: OfficialWatermarkPreferences.fromJson(watermark));
  }
}
