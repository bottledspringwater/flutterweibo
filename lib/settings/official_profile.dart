import 'dart:convert';

/// Private profile data remains in memory. The server catalog supplies regions
/// and verification restrictions; unknown source fields survive readback.
class OfficialProfile {
  OfficialProfile.fromJson(Map<String, dynamic> json)
      : _raw = Map<String, dynamic>.from(jsonDecode(jsonEncode(json)) as Map) {
    if (json['data'] is! Map ||
        (json['data'] as Map).isEmpty ||
        !['screen_name', 'description', 'gender', 'birthday', 'province']
            .any((key) => (json['data'] as Map).containsKey(key))) {
      throw const FormatException('Missing official profile');
    }
  }
  final Map<String, dynamic> _raw;
  Map<String, dynamic> toJson() =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(_raw)) as Map);
  bool hasField(String key) => (_raw['data'] as Map).containsKey(key);
  Object? value(String key) => (_raw['data'] as Map)[key];
  String? text(String key) {
    final v = value(key);
    return v is String
        ? v
        : v is num
            ? '$v'
            : null;
  }

  Map<String, String> get provinces => _labels(_raw['province']);
  Map<String, String> citiesFor(String province) {
    final label = provinces[province];
    final cities = _raw['city'];
    return cities is Map && label != null ? _labels(cities[label]) : const {};
  }

  String? regionLabel({bool hometown = false}) {
    final province = text(hometown ? 'hometown_province' : 'province');
    final city = text(hometown ? 'hometown_city' : 'city');
    final label = provinces[province];
    if (province == null || label == null) return null;
    final cityLabel = city == null ? null : citiesFor(province)[city];
    return cityLabel == null ? label : '$label · $cityLabel';
  }

  Map<String, dynamic> get verification {
    final verify = _raw['verify'];
    return verify is Map
        ? Map<String, dynamic>.from(jsonDecode(jsonEncode(verify)) as Map)
        : const {};
  }

  static Map<String, String> _labels(Object? raw) => raw is Map
      ? Map.unmodifiable({
          for (final entry in raw.entries)
            if (entry.value is String) '${entry.key}': entry.value as String
        })
      : const {};
}
