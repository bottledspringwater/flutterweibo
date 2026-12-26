import 'package:material_ui/material_ui.dart';

enum UnicodeTextRunKind { ordinary, colorEmoji, isolatedSymbol, combiningMarks }

typedef UnicodeTextRun = ({String text, UnicodeTextRunKind kind});

/// Coalesces compound emoji before separating cross-script ornaments
/// that would otherwise be shaped in the same font as the base.
List<String> splitUnicodeClusters(String text) {
  if (text.isEmpty) return const [];
  final clusters = text.characters.iterator;
  final merged = <String>[];
  if (!clusters.moveNext()) return merged;
  var current = clusters.current;
  while (clusters.moveNext()) {
    final next = clusters.current;
    if (_shouldJoinEmojiCluster(current, next)) {
      current += next;
    } else {
      _splitTrailingCrossScriptMarks(current, merged);
      current = next;
    }
  }
  _splitTrailingCrossScriptMarks(current, merged);
  return merged;
}

bool _isTibetanCodePoint(int cp) =>
    (cp >= 0x0F00 && cp <= 0x0FFF) || cp == 0x25CC;

bool _isTibetanCombiningMark(int cp) =>
    (cp >= 0x0F18 && cp <= 0x0F19) ||
    cp == 0x0F35 ||
    cp == 0x0F37 ||
    cp == 0x0F39 ||
    (cp >= 0x0F3E && cp <= 0x0F3F) ||
    (cp >= 0x0F71 && cp <= 0x0F84) ||
    (cp >= 0x0F86 && cp <= 0x0F87) ||
    (cp >= 0x0F8D && cp <= 0x0F97) ||
    (cp >= 0x0F99 && cp <= 0x0FBC) ||
    cp == 0x0FC6;

bool isSyllabicAboveCombiningMarks(String marks) =>
    marks.isNotEmpty &&
    marks.runes.every((cp) =>
        cp == 0x0F72 ||
        (cp >= 0x0F7A && cp <= 0x0F80) ||
        (cp >= 0x0F82 && cp <= 0x0F84) ||
        (cp >= 0x0F86 && cp <= 0x0F87));

bool _isNonEmojiCombiningMark(int cp) =>
    _isTibetanCombiningMark(cp) ||
    (cp >= 0x0300 && cp <= 0x036F) ||
    (cp >= 0x0483 && cp <= 0x0489) ||
    (cp >= 0x0591 && cp <= 0x05C7) ||
    (cp >= 0x0610 && cp <= 0x061A) ||
    (cp >= 0x064B && cp <= 0x065F) ||
    cp == 0x0670 ||
    (cp >= 0x06D6 && cp <= 0x06ED) ||
    cp == 0x0E31 ||
    (cp >= 0x0E34 && cp <= 0x0E3A) ||
    (cp >= 0x0E47 && cp <= 0x0E4E) ||
    (cp >= 0x1AB0 && cp <= 0x1AFF) ||
    (cp >= 0x1DC0 && cp <= 0x1DFF) ||
    (cp >= 0x20D0 && cp <= 0x20E2) ||
    (cp >= 0x20E4 && cp <= 0x20FF) ||
    (cp >= 0xFE20 && cp <= 0xFE2F);

bool _isSelector(int cp) => cp == 0xFE0F || cp == 0xFE0E;
bool _isRegionalIndicator(int cp) => cp >= 0x1F1E6 && cp <= 0x1F1FF;
bool _isTag(int cp) => cp >= 0xE0020 && cp <= 0xE007F;

// Called only for multi-rune clusters. Keep presentation and sequence
// controls with the pictograph even when another script's marks follow.
int _emojiPrefixRuneCount(List<int> runes) {
  final first = runes.first;
  if (first == 0x23 || first == 0x2A || (first >= 0x30 && first <= 0x39)) {
    if (runes[1] == 0x20E3) return 2;
    return runes.length >= 3 && _isSelector(runes[1]) && runes[2] == 0x20E3
        ? 3
        : 0;
  }
  if (first == 0xA9 || first == 0xAE || first == 0x2122) {
    return _isSelector(runes[1]) ? 2 : 0;
  }
  if (_isRegionalIndicator(first))
    return _isRegionalIndicator(runes[1]) ? 2 : 1;
  if (!_isEmojiOrFuturePictograph(first)) return 0;
  var i = 1;
  if (_isTag(runes[i])) {
    while (i < runes.length && _isTag(runes[i])) {
      i++;
    }
    return i;
  }
  while (i < runes.length) {
    if (_isSelector(runes[i]) || _isEmojiModifier(runes[i])) {
      i++;
    } else if (runes[i] == 0x200D &&
        i + 1 < runes.length &&
        (_isEmojiOrFuturePictograph(runes[i + 1]) ||
            _isZwjTrailingSymbol(runes[i + 1]))) {
      i += 2;
    } else {
      break;
    }
  }
  return i;
}

void _splitTrailingCrossScriptMarks(String cluster, List<String> out) {
  if (cluster.length == 1) {
    out.add(cluster);
    return;
  }
  final runes = cluster.runes.toList(growable: false);
  if (runes.length <= 1) {
    out.add(cluster);
    return;
  }
  var prefix = _emojiPrefixRuneCount(runes);
  if ((prefix == 0 || prefix == runes.length) &&
      !_isTibetanCodePoint(runes.first)) {
    prefix = runes.indexWhere(_isTibetanCombiningMark, 1);
  }
  if (prefix <= 0 || prefix == runes.length) {
    out.add(cluster);
    return;
  }
  var splitAt = 0;
  for (var i = 0; i < prefix; i++) {
    splitAt += runes[i] > 0xFFFF ? 2 : 1;
  }
  out.add(cluster.substring(0, splitAt));
  out.add(cluster.substring(splitAt));
}

bool _shouldJoinEmojiCluster(String left, String right) {
  if (left.isEmpty || right.isEmpty) return false;
  if (left.length == 1
      ? !_isEmojiOrFuturePictograph(left.codeUnitAt(0))
      : !left.runes.any(_isEmojiOrFuturePictograph)) return false;
  final nextFirst = right.runes.first;
  if (left.endsWith('\u200D')) {
    return _isEmojiOrFuturePictograph(nextFirst) ||
        _isZwjTrailingSymbol(nextFirst);
  }
  if (_isEmojiModifier(nextFirst) ||
      nextFirst == 0xFE0F ||
      nextFirst == 0x20E3) {
    return true;
  }
  if (nextFirst == 0x200D) {
    final afterZwj = right.runes.skip(1).firstOrNull;
    return afterZwj != null &&
        (_isEmojiOrFuturePictograph(afterZwj) ||
            _isZwjTrailingSymbol(afterZwj));
  }
  return false;
}

/// Whether [text] contains a grapheme that needs a separate font run.
bool needsEmojiFontIsolation(String text) {
  if (!_mayNeedEmojiFontIsolation(text)) return false;
  return cachedUnicodeTextRuns(text).any(
    (run) => run.kind != UnicodeTextRunKind.ordinary,
  );
}

/// Whether [text] contains a grapheme with emoji presentation.
bool hasUnicodeEmoji(String text) {
  if (!_mayNeedEmojiFontIsolation(text)) return false;
  return cachedUnicodeTextRuns(text)
      .any((run) => run.kind == UnicodeTextRunKind.colorEmoji);
}

bool _mayNeedEmojiFontIsolation(String text) {
  // Skip grapheme segmentation for ordinary ASCII and CJK text.
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if ((unit >= 0xD800 && unit <= 0xDFFF) ||
        (unit >= 0x203C && unit <= 0x3299) ||
        unit == 0xFE0F ||
        unit == 0xFE0E ||
        (unit >= 0x0F18 && unit <= 0x0FC6) ||
        (unit >= 0x20D0 && unit <= 0x20FF) ||
        unit == 0x200D) {
      return true;
    }
  }
  return false;
}

/// Groups adjacent graphemes with the same emoji or text presentation.
List<({String text, bool isEmoji})> splitUnicodeEmojiRuns(String text) => [
      for (final run in _splitRuns(text, _isColorEmojiCluster, false))
        (text: run.text, isEmoji: run.kind),
    ];

/// Groups adjacent graphemes that use the same font treatment.
List<UnicodeTextRun> splitUnicodeTextRuns(String text) =>
    List.of(cachedUnicodeTextRuns(text));

// Keep only short labels and post snippets. No styles, contexts or callbacks.
final _runCache = <String, List<UnicodeTextRun>>{};

/// Immutable runs shared by isolation checks and span builders.
List<UnicodeTextRun> cachedUnicodeTextRuns(String text) {
  if (text.isEmpty) return const [];
  final cacheable = text.length <= 512;
  if (cacheable) {
    final hit = _runCache[text];
    if (hit != null) return hit;
  }
  final runs = List<UnicodeTextRun>.unmodifiable(
    _splitRuns(text, classifyUnicodeCluster, UnicodeTextRunKind.ordinary),
  );
  if (cacheable) {
    if (_runCache.length >= 128) _runCache.remove(_runCache.keys.first);
    _runCache[text] = runs;
  }
  return runs;
}

List<({String text, T kind})> _splitRuns<T>(
  String text,
  T Function(String) classify,
  T initialKind,
) {
  if (text.isEmpty) return [];

  final runs = <({String text, T kind})>[];
  var runStart = 0;
  var offset = 0;
  var runKind = initialKind;
  for (final cluster in splitUnicodeClusters(text)) {
    final kind = classify(cluster);
    if (kind != runKind) {
      if (offset > runStart) {
        runs.add((text: text.substring(runStart, offset), kind: runKind));
      }
      runStart = offset;
      runKind = kind;
    }
    offset += cluster.length;
  }
  runs.add((text: text.substring(runStart), kind: runKind));
  return runs;
}

bool _isColorEmojiCluster(String cluster) =>
    classifyUnicodeCluster(cluster) == UnicodeTextRunKind.colorEmoji;

UnicodeTextRunKind classifyUnicodeCluster(String cluster) {
  if (cluster.isEmpty) return UnicodeTextRunKind.ordinary;

  final first =
      cluster.length == 1 ? cluster.codeUnitAt(0) : cluster.runes.first;
  if (cluster.length == 1 &&
      (first < 0x300 || (first >= 0x4E00 && first <= 0x9FFF))) {
    return UnicodeTextRunKind.ordinary;
  }
  if (_isNonEmojiCombiningMark(first) && !cluster.contains('\u20E3')) {
    return UnicodeTextRunKind.combiningMarks;
  }
  if (cluster.endsWith('\uFE0E')) {
    return _isEmojiOrFuturePictograph(first)
        ? UnicodeTextRunKind.isolatedSymbol
        : UnicodeTextRunKind.ordinary;
  }
  if (cluster.contains('\u20E3') ||
      cluster.contains('\uFE0F') ||
      (cluster.length > 1 && _hasEmojiModifier(cluster)) ||
      _hasEmojiPresentation(first) ||
      _isSmpEmoji(first) ||
      (cluster.contains('\u200D') &&
          cluster.runes.any(_isEmojiOrFuturePictograph))) {
    return UnicodeTextRunKind.colorEmoji;
  }
  if (_isBmpTextDefaultEmoji(first) || _isFutureSmpEmojiBlock(first)) {
    return UnicodeTextRunKind.isolatedSymbol;
  }
  return UnicodeTextRunKind.ordinary;
}

bool _isEmojiModifier(int cp) => cp >= 0x1F3FB && cp <= 0x1F3FF;

bool _hasEmojiModifier(String cluster) => cluster.runes.any(_isEmojiModifier);

bool _isZwjTrailingSymbol(int cp) =>
    cp == 0x2640 ||
    cp == 0x2642 ||
    cp == 0x2695 ||
    cp == 0x2696 ||
    cp == 0x26A7 ||
    cp == 0x2708 ||
    cp == 0x2764 ||
    cp == 0x27A1 ||
    cp == 0x2194 ||
    cp == 0x2195;

bool _hasEmojiPresentation(int cp) => _inRanges(cp, _emojiPresentationRanges);

bool _isSmpEmoji(int cp) => _inRanges(cp, _smpTextDefaultEmojiRanges);

bool _isBmpTextDefaultEmoji(int cp) =>
    _inRanges(cp, _bmpTextDefaultEmojiRanges);

bool _isFutureSmpEmojiBlock(int cp) =>
    (cp >= 0x1F300 && cp <= 0x1FAFF) || (cp >= 0xE0020 && cp <= 0xE007F);

bool _isEmojiCodePoint(int cp) =>
    _hasEmojiPresentation(cp) || _isSmpEmoji(cp) || _isBmpTextDefaultEmoji(cp);

bool _isEmojiOrFuturePictograph(int cp) =>
    _isEmojiCodePoint(cp) || _isFutureSmpEmojiBlock(cp);

bool _inRanges(int codePoint, List<(int, int)> ranges) {
  var low = 0;
  var high = ranges.length - 1;
  while (low <= high) {
    final middle = (low + high) ~/ 2;
    final (start, end) = ranges[middle];
    if (codePoint < start) {
      high = middle - 1;
    } else if (codePoint > end) {
      low = middle + 1;
    } else {
      return true;
    }
  }
  return false;
}

// Unicode 17.0 Emoji_Presentation=Yes, including regional indicators.
// https://www.unicode.org/Public/17.0.0/ucd/emoji/emoji-data.txt
const _emojiPresentationRanges = <(int, int)>[
  (0x231A, 0x231B),
  (0x23E9, 0x23EC),
  (0x23F0, 0x23F0),
  (0x23F3, 0x23F3),
  (0x25FD, 0x25FE),
  (0x2614, 0x2615),
  (0x2648, 0x2653),
  (0x267F, 0x267F),
  (0x2693, 0x2693),
  (0x26A1, 0x26A1),
  (0x26AA, 0x26AB),
  (0x26BD, 0x26BE),
  (0x26C4, 0x26C5),
  (0x26CE, 0x26CE),
  (0x26D4, 0x26D4),
  (0x26EA, 0x26EA),
  (0x26F2, 0x26F3),
  (0x26F5, 0x26F5),
  (0x26FA, 0x26FA),
  (0x26FD, 0x26FD),
  (0x2705, 0x2705),
  (0x270A, 0x270B),
  (0x2728, 0x2728),
  (0x274C, 0x274C),
  (0x274E, 0x274E),
  (0x2753, 0x2755),
  (0x2757, 0x2757),
  (0x2795, 0x2797),
  (0x27B0, 0x27B0),
  (0x27BF, 0x27BF),
  (0x2B1B, 0x2B1C),
  (0x2B50, 0x2B50),
  (0x2B55, 0x2B55),
  (0x1F004, 0x1F004),
  (0x1F0CF, 0x1F0CF),
  (0x1F18E, 0x1F18E),
  (0x1F191, 0x1F19A),
  (0x1F1E6, 0x1F1FF),
  (0x1F201, 0x1F201),
  (0x1F21A, 0x1F21A),
  (0x1F22F, 0x1F22F),
  (0x1F232, 0x1F236),
  (0x1F238, 0x1F23A),
  (0x1F250, 0x1F251),
  (0x1F300, 0x1F320),
  (0x1F32D, 0x1F335),
  (0x1F337, 0x1F37C),
  (0x1F37E, 0x1F393),
  (0x1F3A0, 0x1F3CA),
  (0x1F3CF, 0x1F3D3),
  (0x1F3E0, 0x1F3F0),
  (0x1F3F4, 0x1F3F4),
  (0x1F3F8, 0x1F43E),
  (0x1F440, 0x1F440),
  (0x1F442, 0x1F4FC),
  (0x1F4FF, 0x1F53D),
  (0x1F54B, 0x1F54E),
  (0x1F550, 0x1F567),
  (0x1F57A, 0x1F57A),
  (0x1F595, 0x1F596),
  (0x1F5A4, 0x1F5A4),
  (0x1F5FB, 0x1F64F),
  (0x1F680, 0x1F6C5),
  (0x1F6CC, 0x1F6CC),
  (0x1F6D0, 0x1F6D2),
  (0x1F6D5, 0x1F6D8),
  (0x1F6DC, 0x1F6DF),
  (0x1F6EB, 0x1F6EC),
  (0x1F6F4, 0x1F6FC),
  (0x1F7E0, 0x1F7EB),
  (0x1F7F0, 0x1F7F0),
  (0x1F90C, 0x1F93A),
  (0x1F93C, 0x1F945),
  (0x1F947, 0x1F9FF),
  (0x1FA70, 0x1FA7C),
  (0x1FA80, 0x1FA8A),
  (0x1FA8E, 0x1FAC6),
  (0x1FAC8, 0x1FAC8),
  (0x1FACD, 0x1FADC),
  (0x1FADF, 0x1FAEA),
  (0x1FAEF, 0x1FAF8),
];

const _smpTextDefaultEmojiRanges = <(int, int)>[
  (0x1F170, 0x1F171),
  (0x1F17E, 0x1F17F),
  (0x1F202, 0x1F202),
  (0x1F237, 0x1F237),
  (0x1F321, 0x1F321),
  (0x1F324, 0x1F32C),
  (0x1F336, 0x1F336),
  (0x1F37D, 0x1F37D),
  (0x1F396, 0x1F397),
  (0x1F399, 0x1F39B),
  (0x1F39E, 0x1F39F),
  (0x1F3CB, 0x1F3CE),
  (0x1F3D4, 0x1F3DF),
  (0x1F3F3, 0x1F3F3),
  (0x1F3F5, 0x1F3F5),
  (0x1F3F7, 0x1F3F7),
  (0x1F43F, 0x1F43F),
  (0x1F441, 0x1F441),
  (0x1F4FD, 0x1F4FD),
  (0x1F549, 0x1F54A),
  (0x1F56F, 0x1F570),
  (0x1F573, 0x1F579),
  (0x1F587, 0x1F587),
  (0x1F58A, 0x1F58D),
  (0x1F590, 0x1F590),
  (0x1F5A5, 0x1F5A5),
  (0x1F5A8, 0x1F5A8),
  (0x1F5B1, 0x1F5B2),
  (0x1F5BC, 0x1F5BC),
  (0x1F5C2, 0x1F5C4),
  (0x1F5D1, 0x1F5D3),
  (0x1F5DC, 0x1F5DE),
  (0x1F5E1, 0x1F5E1),
  (0x1F5E3, 0x1F5E3),
  (0x1F5E8, 0x1F5E8),
  (0x1F5EF, 0x1F5EF),
  (0x1F5F3, 0x1F5F3),
  (0x1F5FA, 0x1F5FA),
  (0x1F6CB, 0x1F6CB),
  (0x1F6CD, 0x1F6CF),
  (0x1F6E0, 0x1F6E5),
  (0x1F6E9, 0x1F6E9),
  (0x1F6F0, 0x1F6F0),
  (0x1F6F3, 0x1F6F3),
];

const _bmpTextDefaultEmojiRanges = <(int, int)>[
  (0x203C, 0x203C),
  (0x2049, 0x2049),
  (0x2139, 0x2139),
  (0x2194, 0x2199),
  (0x21A9, 0x21AA),
  (0x2328, 0x2328),
  (0x23CF, 0x23CF),
  (0x23ED, 0x23EF),
  (0x23F1, 0x23F2),
  (0x23F8, 0x23FA),
  (0x24C2, 0x24C2),
  (0x25AA, 0x25AB),
  (0x25B6, 0x25B6),
  (0x25C0, 0x25C0),
  (0x25FB, 0x25FC),
  (0x2600, 0x2604),
  (0x260E, 0x260E),
  (0x2611, 0x2611),
  (0x2618, 0x2618),
  (0x261D, 0x261D),
  (0x2620, 0x2620),
  (0x2622, 0x2623),
  (0x2626, 0x2626),
  (0x262A, 0x262A),
  (0x262E, 0x262F),
  (0x2638, 0x263A),
  (0x2640, 0x2640),
  (0x2642, 0x2642),
  (0x265F, 0x2660),
  (0x2663, 0x2663),
  (0x2665, 0x2666),
  (0x2668, 0x2668),
  (0x267B, 0x267B),
  (0x267E, 0x267E),
  (0x2692, 0x2692),
  (0x2694, 0x2697),
  (0x2699, 0x2699),
  (0x269B, 0x269C),
  (0x26A0, 0x26A0),
  (0x26A7, 0x26A7),
  (0x26B0, 0x26B1),
  (0x26C8, 0x26C8),
  (0x26CF, 0x26CF),
  (0x26D1, 0x26D1),
  (0x26D3, 0x26D3),
  (0x26E9, 0x26E9),
  (0x26F0, 0x26F1),
  (0x26F4, 0x26F4),
  (0x26F7, 0x26F9),
  (0x2702, 0x2702),
  (0x2708, 0x2709),
  (0x270C, 0x270D),
  (0x270F, 0x270F),
  (0x2712, 0x2712),
  (0x2714, 0x2714),
  (0x2716, 0x2716),
  (0x271D, 0x271D),
  (0x2721, 0x2721),
  (0x2733, 0x2734),
  (0x2744, 0x2744),
  (0x2747, 0x2747),
  (0x2763, 0x2764),
  (0x27A1, 0x27A1),
  (0x2934, 0x2935),
  (0x2B05, 0x2B07),
  (0x3030, 0x3030),
  (0x303D, 0x303D),
  (0x3297, 0x3297),
  (0x3299, 0x3299),
];
