import '../../performance/fast_patterns.dart';

final _qualityNumberPattern = RegExp(r'^(\d+)p?$');
final _subtitleKey = RegExp(r'^zh_media_subtitle_(?!manual$)(.+)$');
final _byteOrderMark = RegExp(r'^\uFEFF');
final _subtitleSeparator = RegExp(r'\n[ \t]*\n+');

enum VideoSubtitleMode { off, primary, translated }

bool _validUrl(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      ['http', 'https'].contains(uri.scheme);
}

class PostVideoQualityOption {
  const PostVideoQualityOption(
      {required this.id,
      required this.label,
      required this.displayLabel,
      required this.urls,
      this.qualityIndex,
      this.width,
      this.height,
      this.bitrate,
      this.hevcUrls = const []});
  final String id, label, displayLabel;
  final List<String> urls, hevcUrls;
  final int? qualityIndex, width, height, bitrate;

  int get _resolution => int.tryParse(id.replaceFirst('p', '')) ?? height ?? 0;

  static String? resolvePreferredId(
    String? preferredId,
    List<PostVideoQualityOption> qualities,
  ) {
    if (preferredId == null || preferredId.isEmpty || qualities.isEmpty) {
      return null;
    }
    final target = preferredId.trim().toLowerCase();
    if (target.isEmpty || target == 'auto') return null;
    for (final quality in qualities) {
      if (quality.id == target) return quality.id;
    }
    final match = _qualityNumberPattern.firstMatch(target);
    if (match == null) return null;
    final targetRes = int.tryParse(match[1]!);
    if (targetRes == null || targetRes <= 0) return null;

    PostVideoQualityOption? best, lowest;
    for (final quality in qualities) {
      final resolution = quality._resolution;
      if (resolution <= 0) continue;
      if (lowest == null || resolution < lowest._resolution) lowest = quality;
      if (resolution <= targetRes &&
          (best == null || resolution > best._resolution)) {
        best = quality;
      }
    }
    return best?.id ?? lowest?.id;
  }

  static List<PostVideoQualityOption> mergeAll(
      Iterable<PostVideoQualityOption> a, Iterable<PostVideoQualityOption> b) {
    final grouped = <String, PostVideoQualityOption>{};
    for (final q in a.followedBy(b)) {
      final old = grouped[q.id];
      final hevc = {...?old?.hevcUrls, ...q.hevcUrls};
      final urls = {...?old?.urls, ...q.urls};
      grouped[q.id] = PostVideoQualityOption(
          id: q.id,
          label: old?.label ?? q.label,
          displayLabel: old != null && old.displayLabel != old.label
              ? old.displayLabel
              : q.displayLabel,
          urls: List.unmodifiable([
            ...urls.where((u) => !hevc.contains(u)),
            ...urls.where(hevc.contains)
          ]),
          hevcUrls: List.unmodifiable(hevc),
          qualityIndex: old?.qualityIndex ?? q.qualityIndex,
          width: old?.width ?? q.width,
          height: old?.height ?? q.height,
          bitrate: old?.bitrate ?? q.bitrate);
    }
    final result = grouped.values.toList()
      ..sort((x, y) {
        final bySize = y._resolution.compareTo(x._resolution);
        return bySize != 0
            ? bySize
            : (y.qualityIndex ?? 0).compareTo(x.qualityIndex ?? 0);
      });
    return List.unmodifiable(result);
  }

  Map<String, dynamic> toSnapshot() => {
        'id': id,
        'label': label,
        'displayLabel': displayLabel,
        'urls': urls,
        'qualityIndex': qualityIndex,
        'width': width,
        'height': height,
        'bitrate': bitrate,
        if (hevcUrls.isNotEmpty) 'hevcUrls': hevcUrls
      };
  static PostVideoQualityOption? fromSnapshot(Map<String, dynamic> map) {
    final id = map['id'], raw = map['urls'];
    if (id is! String || id.trim().isEmpty || raw is! List) return null;
    final urls = raw.whereType<String>().where(_validUrl).toSet().toList();
    if (urls.isEmpty) return null;
    int? number(String key) => int.tryParse(map[key].toString());
    final label =
        map['label'] is String ? map['label'] as String : id.toUpperCase();
    return PostVideoQualityOption(
        id: id.toLowerCase(),
        label: label,
        displayLabel: map['displayLabel'] is String
            ? map['displayLabel'] as String
            : label,
        urls: urls,
        hevcUrls: map['hevcUrls'] is List
            ? urls.where((map['hevcUrls'] as List).contains).toList()
            : const [],
        qualityIndex: number('qualityIndex'),
        width: number('width'),
        height: number('height'),
        bitrate: number('bitrate'));
  }
}

class PostVideoSubtitleTrack {
  const PostVideoSubtitleTrack(
      {required this.label,
      required this.url,
      this.isTranslated = false,
      this.sourceLanguageCode});
  final String label, url;
  final bool isTranslated;
  final String? sourceLanguageCode;
  static String? translatedLanguageCodeForLabel(String label) =>
      _subtitleKey
          .firstMatch(label.toLowerCase())?[1];
  Map<String, dynamic> toSnapshot() => {
        'label': label,
        'url': url,
        'isTranslated': isTranslated,
        'sourceLanguageCode': sourceLanguageCode
      };
  static PostVideoSubtitleTrack? fromSnapshot(Map<String, dynamic> map) {
    final label = map['label'], url = map['url'];
    if (label is! String || label.isEmpty || url is! String || !_validUrl(url))
      return null;
    final code = map['sourceLanguageCode'] is String
        ? map['sourceLanguageCode'] as String
        : translatedLanguageCodeForLabel(label);
    return PostVideoSubtitleTrack(
        label: label,
        url: url,
        isTranslated: map['isTranslated'] == true || code != null,
        sourceLanguageCode: code);
  }

  static List<PostVideoSubtitleTrack> mergeAll(
      Iterable<PostVideoSubtitleTrack> tracks) {
    final items = tracks.toList();
    final urls = <String>{}, labels = <String>{};
    int priority(PostVideoSubtitleTrack t) =>
        t.label.toLowerCase() == 'zh_media_subtitle_manual'
            ? 0
            : t.isTranslated
                ? 2
                : 1;
    return List.unmodifiable([
      for (var i = 0; i < 3; i++)
        for (final t in items)
          if (priority(t) == i &&
              !urls.contains(t.url) &&
              labels.add(t.label.toLowerCase()) &&
              urls.add(t.url))
            t
    ]);
  }
}

class SrtSubtitleCue {
  const SrtSubtitleCue(
      {required this.start, required this.end, required this.text});
  final Duration start, end;
  final String text;
  static const _time = r'(?:(\d+):)?(\d{1,2}):(\d{2})[,.](\d{1,3})';
  static final _range = RegExp('^$_time\\s*-->\\s*$_time' r'(?:\s|$)');
  static final _markup = RegExp(r'<[^>]+>|\{\\[^}]*\}');
  static List<SrtSubtitleCue> parse(String raw) {
    final cues = <SrtSubtitleCue>[];
    for (final block in raw
        .replaceFirst(_byteOrderMark, '')
        .replaceAll('\r\n', '\n')
        .split(_subtitleSeparator)) {
      final lines = block.trim().split('\n');
      final index = isAsciiDigits(lines.first.trim()) ? 1 : 0;
      if (lines.length <= index + 1) continue;
      final m = _range.firstMatch(lines[index].trim());
      if (m == null) continue;
      Duration? time(int i) {
        final hours = int.tryParse(m[i] ?? '0');
        if (hours == null || hours > 1000000) return null;
        return Duration(
            hours: hours,
            minutes: int.parse(m[i + 1]!),
            seconds: int.parse(m[i + 2]!),
            milliseconds: int.parse(m[i + 3]!.padRight(3, '0')));
      }

      final start = time(1), end = time(5);
      final text =
          lines.skip(index + 1).join('\n').replaceAll(_markup, '').trim();
      if (start != null && end != null && end > start && text.isNotEmpty)
        cues.add(SrtSubtitleCue(start: start, end: end, text: text));
    }
    return cues..sort((a, b) => a.start.compareTo(b.start));
  }

  static String? activeTextAt(List<SrtSubtitleCue> cues, Duration position) {
    var lo = 0, hi = cues.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (cues[mid].start <= position) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo > 0 && position < cues[lo - 1].end ? cues[lo - 1].text : null;
  }
}
