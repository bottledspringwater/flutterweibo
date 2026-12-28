import '../../l10n/ui_text.dart';

final _controlOrBackslash = RegExp(r'[\x00-\x20\\]');
final _weiboTimestamp = RegExp(
    r'^\w{3} (\w{3})\s+(\d{1,2}) (\d{2}):(\d{2}):(\d{2}) ([+-])(\d{2})(\d{2}) (\d{4})$');
final _relativeWeiboTime = RegExp(r'^(\d+)(分钟前|小时前|天前)$');

/// Only web links are navigable. Relative links belong to the mobile site.
String? webUrl(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  final raw = value.trim();
  if (_controlOrBackslash.hasMatch(raw)) return null;
  final normalized = raw.startsWith('//')
      ? 'https:$raw'
      : raw.startsWith('/')
          ? 'https://m.weibo.cn$raw'
          : raw;
  final uri = Uri.tryParse(normalized);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      !['http', 'https'].contains(uri.scheme)) return null;
  return uri.toString();
}

/// Validates a media URL and upgrades cleartext HTTP to HTTPS so Android/iOS
/// players, disk caching, and Sina CDN referer checks all accept it.
String? mediaUrl(Object? value) {
  final url = webUrl(value);
  if (url == null) return null;
  final uri = Uri.parse(url);
  return uri.scheme == 'http' ? uri.replace(scheme: 'https').toString() : url;
}

Map<String, dynamic> asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};

bool? weiboFlag(Object? value) => switch (value) {
      true || 1 || '1' => true,
      false || 0 || '0' => false,
      _ => null,
    };

int? integer(Object? value) => value is int ? value : int.tryParse('$value');

DateTime? parseWeiboTime(String value) {
  final match = _weiboTimestamp.firstMatch(value);
  if (match == null) return DateTime.tryParse(value);
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];
  final month = months.indexOf(match[1]!);
  if (month < 0) return null;
  final local = DateTime.utc(
      int.parse(match[9]!),
      month + 1,
      int.parse(match[2]!),
      int.parse(match[3]!),
      int.parse(match[4]!),
      int.parse(match[5]!));
  final offset = Duration(
      minutes: (int.parse(match[7]!) * 60 + int.parse(match[8]!)) *
          (match[6] == '+' ? 1 : -1));
  return local.subtract(offset);
}

Object formatExactWeiboTime(String raw, {DateTime? parsed}) {
  final date = (parsed ?? parseWeiboTime(raw.trim()))?.toLocal();
  if (date == null) return formatWeiboTime(raw, parsed: parsed);
  String two(int value) => '$value'.padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} ${two(date.hour)}:${two(date.minute)}';
}

Object formatWeiboTime(String raw, {DateTime? parsed}) {
  final date = (parsed ?? parseWeiboTime(raw.trim()))?.toLocal();
  if (date == null) {
    if (raw.trim() == '刚刚') return Copy.justNow;
    final relative = _relativeWeiboTime.firstMatch(raw.trim());
    if (relative == null) return raw;
    return CopyMessage(
        switch (relative[2]) {
          '分钟前' => Copy.message0minago,
          '小时前' => Copy.message0hrago,
          _ => Copy.message0daysago,
        },
        [relative[1]!]);
  }
  final now = DateTime.now();
  String two(int value) => '$value'.padLeft(2, '0');
  final clock = '${two(date.hour)}:${two(date.minute)}';
  if (date.year == now.year && date.month == now.month && date.day == now.day)
    return CopyMessage(Copy.todayAt, [clock]);
  return '${date.year == now.year ? '' : '${date.year}-'}${two(date.month)}-${two(date.day)} $clock';
}

final _bareUrlPattern = RegExp(
  r'''https?://[^\s<>"'，。！？、；：）】《》「」]+''',
  caseSensitive: false,
);
final _bareUrlTrailingPunct = RegExp(r'[.,!?;:)\]]+$');

/// Scans [text] for bare `http(s)://...` URLs that do not overlap [existing]
/// `start:end` ranges, returning `start:end -> validatedUrl`.
Map<String, String> extractBareWebLinks(
  String text, {
  Map<String, String> existing = const {},
}) {
  if (!text.contains('http://') &&
      !text.contains('https://') &&
      !text.contains('HTTP://') &&
      !text.contains('HTTPS://')) {
    return const {};
  }
  final occupied = <(int, int)>[];
  for (final key in existing.keys) {
    final parts = key.split(':');
    if (parts.length != 2) continue;
    final a = int.tryParse(parts.first);
    final b = int.tryParse(parts.last);
    if (a != null && b != null && a < b) occupied.add((a, b));
  }
  final result = <String, String>{};
  for (final match in _bareUrlPattern.allMatches(text)) {
    final raw = match[0]!.replaceFirst(_bareUrlTrailingPunct, '');
    if (raw.isEmpty) continue;
    final start = match.start;
    final end = start + raw.length;
    if (occupied.any((range) => start < range.$2 && end > range.$1)) continue;
    final url = webUrl(raw);
    if (url == null) continue;
    result['$start:$end'] = url;
    occupied.add((start, end));
  }
  return result.isEmpty ? const {} : Map.unmodifiable(result);
}

/// Combines parsed HTML image/web anchors with bare URLs inside [text],
/// filtering out any anchor ranges truncated past `text.length`.
Map<String, String> combineTextLinks(
  String text, {
  Map<(int, int), String> imageAnchors = const {},
  Map<(int, int), String> webAnchors = const {},
}) {
  final links = <String, String>{
    for (final entry in imageAnchors.entries)
      if (entry.key.$1 >= 0 &&
          entry.key.$1 < entry.key.$2 &&
          entry.key.$2 <= text.length)
        '${entry.key.$1}:${entry.key.$2}': entry.value,
    for (final entry in webAnchors.entries)
      if (entry.key.$1 >= 0 &&
          entry.key.$1 < entry.key.$2 &&
          entry.key.$2 <= text.length)
        '${entry.key.$1}:${entry.key.$2}': entry.value,
  };
  for (final entry in extractBareWebLinks(text, existing: links).entries) {
    links.putIfAbsent(entry.key, () => entry.value);
  }
  return links.isEmpty ? const {} : Map.unmodifiable(links);
}
