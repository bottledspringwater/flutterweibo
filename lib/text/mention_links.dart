import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'text_offsets.dart';
import 'package:flutterweibo/performance/fast_patterns.dart';

final _unsafeHref = RegExp(r'[\x00-\x20\\]');

final _mentionPattern = RegExp(r'@[\p{L}\p{N}_\-·]+', unicode: true);

final _preceding = RegExp(r'[A-Za-z0-9_.%+\-@]');

class MentionTarget {
  const MentionTarget(this.name, {this.uid});
  final String name;
  final String? uid;
}

class MentionLinkScope extends InheritedWidget {
  const MentionLinkScope(
      {super.key, required this.onOpen, required super.child});
  final ValueChanged<MentionTarget> onOpen;
  static ValueChanged<MentionTarget>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MentionLinkScope>()?.onOpen;
  @override
  bool updateShouldNotify(MentionLinkScope old) => old.onOpen != onOpen;
}

/// Whether [href] points to a Weibo user profile / mention target rather than
/// a general web or live link.
bool isMentionAnchorHref(String? href) =>
    href != null && href.isNotEmpty && _uid(href) != null;

String? _uid(String href) {
  try {
    return _decodeUid(href);
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

String? _decodeUid(String href) {
  if (_unsafeHref.hasMatch(href)) return null;
  final uri = Uri.tryParse(href.startsWith('//')
      ? 'https:$href'
      : href.startsWith('/')
          ? 'https://m.weibo.cn$href'
          : href);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  String? uid;
  if (uri.scheme == 'sinaweibo' && uri.host == 'userinfo')
    uid = uri.queryParameters['uid'];
  else if (const ['https', 'http'].contains(uri.scheme) &&
      const ['weibo.com', 'www.weibo.com', 'm.weibo.cn'].contains(uri.host) &&
      (!uri.hasPort || uri.port == (uri.scheme == 'https' ? 443 : 80))) {
    final p = uri.pathSegments;
    if (p.length == 2 && const ['u', 'profile'].contains(p.first)) uid = p.last;
    if (p.length == 1) uid = p.first;
    if (p.length == 2 && p.first == 'n') return '';
  }
  return isPositiveNumericId(uid) ? uid : null;
}

/// Map UTF-16 ranges to "visible label\nUID". Anchor boundaries, rather than
/// nickname guesses, distinguish adjacent prose and identical display names.
Map<String, String> parseMentionLinks(String markup, {String? text}) {
  if (!markup.contains('<a') && !markup.contains('<A')) return const {};
  return mentionLinksFromFragment(html.parseFragment(markup), text: text);
}

Map<String, String> mentionLinksFromFragment(dom.DocumentFragment fragment,
    {String? text}) {
  final buffer = StringBuffer();
  final anchors = <(int, int, String)>[];
  void visit(dom.Node node) {
    if (node is dom.Text) {
      buffer.write(node.data);
      return;
    }
    if (node is! dom.Element) return;
    if (const ['script', 'style'].contains(node.localName)) return;
    if (node.localName == 'img') {
      buffer.write(node.attributes['alt'] ?? '');
      return;
    }
    if (node.localName == 'br') {
      buffer.writeln();
      return;
    }
    final start = buffer.length;
    for (final child in node.nodes) {
      visit(child);
    }
    if (node.localName == 'a') {
      final uid = _uid(node.attributes['href'] ?? '');
      if (uid != null) anchors.add((start, buffer.length, uid));
    }
    if (const ['p', 'div', 'li'].contains(node.localName)) buffer.writeln();
  }

  for (final node in fragment.nodes) {
    visit(node);
  }
  if (anchors.isEmpty) return const {};
  final raw = buffer.toString();
  final normalized = normalizeBreaks(raw);
  final canonical = normalized.trim();
  // A different text_raw must not inherit offsets from a shorter HTML preview.
  if (text != null && text != canonical) return const {};
  final leading = normalized.length - normalized.trimLeft().length;
  final offsets = TextBreakOffsets(raw);
  final result = <String, String>{};
  for (final anchor in anchors) {
    final visible = raw.substring(anchor.$1, anchor.$2);
    final label = visible.trim();
    if (!label.startsWith('@') || label.length < 2 || label.contains('\n'))
      continue;
    final start = offsets.at(anchor.$1) -
        leading +
        (visible.length - visible.trimLeft().length);
    final end = start + label.length;
    if (start < 0 ||
        end > canonical.length ||
        !canonical.startsWith(label, start)) continue;
    result['$start:$end'] = '$label\n${anchor.$3}';
  }
  return Map.unmodifiable(result);
}

typedef MentionSegment = ({String text, MentionTarget? target});
List<MentionSegment> segmentMentions(String text,
    {Map<String, String> links = const {}, int offset = 0}) {
  final segments = <MentionSegment>[];
  var i = text.indexOf('@');
  if (i < 0) {
    if (text.isNotEmpty) segments.add((text: text, target: null));
    return segments;
  }
  Map<int, ({int end, MentionTarget target})>? known;
  for (final entry in links.entries) {
    final bounds = parseTextLinkRange(entry.key);
    if (bounds == null) continue;
    final separator = entry.value.indexOf('\n');
    if (separator < 2 || entry.value.lastIndexOf('\n') != separator) continue;
    final a = bounds.$1 + offset,
        b = bounds.$2 + offset,
        label = entry.value.substring(0, separator),
        uid = entry.value.substring(separator + 1);
    if (a < 0 ||
        b > text.length ||
        a >= b ||
        b - a != label.length ||
        !text.startsWith(label, a) ||
        !label.startsWith('@') ||
        label.length < 2) continue;
    if (uid.isNotEmpty && !isPositiveNumericId(uid)) continue;
    (known ??= {})[a] = (
      end: b,
      target: MentionTarget(label.substring(1), uid: uid.isEmpty ? null : uid)
    );
  }
  var plainStart = 0;
  while (i >= 0) {
    final anchor = known?[i];
    if (anchor == null &&
        i > 0 &&
        _preceding.matchAsPrefix(text, i - 1) != null) {
      i = text.indexOf('@', i + 1);
      continue;
    }
    final match =
        anchor == null ? _mentionPattern.matchAsPrefix(text, i) : null;
    final end = anchor?.end ?? match?.end;
    if (end == null) {
      i = text.indexOf('@', i + 1);
      continue;
    }
    if (i > plainStart)
      segments.add((text: text.substring(plainStart, i), target: null));
    final token = text.substring(i, end);
    segments.add((
      text: token,
      target: anchor?.target ?? MentionTarget(token.substring(1))
    ));
    plainStart = end;
    i = text.indexOf('@', end);
  }
  if (plainStart < text.length)
    segments.add((text: text.substring(plainStart), target: null));
  return segments;
}
