/// Parses stored UTF-16 ranges, retaining int.tryParse's accepted formats.
(int, int)? parseTextLinkRange(String key) {
  final colon = key.indexOf(':');
  if (colon <= 0) return null;
  final start = int.tryParse(key.substring(0, colon));
  final end = int.tryParse(key.substring(colon + 1));
  return start == null || end == null ? null : (start, end);
}

final _extraBreaks = RegExp(r'\n{3,}');

String normalizeBreaks(String text) =>
    text.contains('\n\n\n') ? text.replaceAll(_extraBreaks, '\n\n') : text;

/// Maps arbitrary raw offsets, including offsets inside a collapsed run,
/// without normalizing a new prefix for each anchor.
class TextBreakOffsets {
  TextBreakOffsets(String raw) {
    if (!raw.contains('\n\n\n')) return;
    var removed = 0;
    for (final match in _extraBreaks.allMatches(raw)) {
      removed += match.end - match.start - 2;
      (_breaks ??= []).add((match.start + 2, match.end, removed));
    }
  }

  List<(int, int, int)>? _breaks;

  int at(int offset) {
    final breaks = _breaks;
    if (breaks == null) return offset;
    var low = 0, high = breaks.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (breaks[mid].$1 < offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low == 0) return offset;
    final (_, end, removed) = breaks[low - 1];
    return (offset < end ? end : offset) - removed;
  }
}
