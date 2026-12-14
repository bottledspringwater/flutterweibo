import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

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
  if (RegExp(r'[\x00-\x20\\]').hasMatch(href)) return null;
  final uri = Uri.tryParse(href.startsWith('//')
      ? 'https:$href'
      : href.startsWith('/')
          ? 'https://m.weibo.cn$href'
          : href);
  if (uri == null || uri.userInfo.isNotEmpty) return null;
  String? uid;
  if (uri.scheme == 'sinaweibo' && uri.host == 'userinfo')
    uid = uri.queryParameters['uid'];
  else if (['https', 'http'].contains(uri.scheme) &&
      ['weibo.com', 'www.weibo.com', 'm.weibo.cn'].contains(uri.host) &&
      (!uri.hasPort || uri.port == (uri.scheme == 'https' ? 443 : 80))) {
    final p = uri.pathSegments;
    if (p.length == 2 && ['u', 'profile'].contains(p.first)) uid = p.last;
    if (p.length == 1 && RegExp(r'^[1-9]\d*$').hasMatch(p.first)) uid = p.first;
    if (p.length == 2 && p.first == 'n') return '';
  }
  return uid != null && RegExp(r'^[1-9]\d*$').hasMatch(uid) ? uid : null;
}

/// Map UTF-16 ranges to "visible label\nUID". Anchor boundaries, rather than
/// nickname guesses, distinguish adjacent prose and identical display names.
Map<String, String> parseMentionLinks(String markup, {String? text}) {
  final buffer = StringBuffer();
  final anchors = <(int, int, String)>[];
  void visit(dom.Node node) {
    if (node is dom.Text) {
      buffer.write(node.data);
      return;
    }
    if (node is! dom.Element) return;
    if (['script', 'style'].contains(node.localName)) return;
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
    if (['p', 'div', 'li'].contains(node.localName)) buffer.writeln();
  }

  for (final node in html.parseFragment(markup).nodes) {
    visit(node);
  }
  final raw = buffer.toString();
  String normalize(String s) => s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  final canonical = normalize(raw).trim();
  // A different text_raw must not inherit offsets from a shorter HTML preview.
  if (text != null && text != canonical) return const {};
  final leading = normalize(raw).length - normalize(raw).trimLeft().length;
  final result = <String, String>{};
  for (final anchor in anchors) {
    final visible = raw.substring(anchor.$1, anchor.$2);
    final label = visible.trim();
    if (!label.startsWith('@') || label.length < 2 || label.contains('\n'))
      continue;
    final start = normalize(raw.substring(0, anchor.$1)).length -
        leading +
        (visible.length - visible.trimLeft().length);
    final end = start + label.length;
    if (start < 0 ||
        end > canonical.length ||
        canonical.substring(start, end) != label) continue;
    result['$start:$end'] = '$label\n${anchor.$3}';
  }
  return Map.unmodifiable(result);
}

typedef MentionSegment = ({String text, MentionTarget? target});
List<MentionSegment> segmentMentions(String text,
    {Map<String, String> links = const {}, int offset = 0}) {
  final known = <int, ({int end, MentionTarget target})>{};
  for (final entry in links.entries) {
    final bounds = entry.key.split(':');
    final value = entry.value.split('\n');
    if (bounds.length != 2 || value.length != 2) continue;
    final start = int.tryParse(bounds[0]);
    final end = int.tryParse(bounds[1]);
    if (start == null || end == null) continue;
    final a = start + offset,
        b = end + offset,
        label = value[0],
        uid = value[1];
    if (a < 0 ||
        b > text.length ||
        a >= b ||
        text.substring(a, b) != label ||
        !label.startsWith('@') ||
        label.length < 2) continue;
    if (uid.isNotEmpty && !RegExp(r'^[1-9]\d*$').hasMatch(uid)) continue;
    known[a] = (
      end: b,
      target: MentionTarget(label.substring(1), uid: uid.isEmpty ? null : uid)
    );
  }
  final pattern = RegExp(r'@[\p{L}\p{N}_\-·]+', unicode: true);
  final preceding = RegExp(r'[A-Za-z0-9_.%+\-@]');
  final segments = <MentionSegment>[];
  var plainStart = 0, i = 0;
  while (i < text.length) {
    final anchor = known[i];
    if (anchor == null &&
        (text[i] != '@' ||
            (i > 0 && preceding.hasMatch(text.substring(i - 1, i))))) {
      i++;
      continue;
    }
    final match = anchor == null ? pattern.matchAsPrefix(text, i) : null;
    final end = anchor?.end ?? match?.end;
    if (end == null) {
      i++;
      continue;
    }
    if (i > plainStart)
      segments.add((text: text.substring(plainStart, i), target: null));
    final token = text.substring(i, end);
    segments.add((
      text: token,
      target: anchor?.target ?? MentionTarget(token.substring(1))
    ));
    i = end;
    plainStart = i;
  }
  if (plainStart < text.length)
    segments.add((text: text.substring(plainStart), target: null));
  return segments;
}
