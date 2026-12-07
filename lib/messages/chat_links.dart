import 'package:html/parser.dart' as html;

import '../feed/feed_data.dart';

typedef ChatLink = ({String url, String title});

List<ChatLink> parseChatLinks(String body, Map<String, dynamic> row) {
  final links = <String, ChatLink>{};
  void add(Object? value, Object? label) {
    if (value is! String || value.length > 4096 || links.length >= 20) return;
    final url = webUrl(value);
    if (url == null) return;
    final title = label is String ? plainText(label) : '';
    final previous = links[url];
    if (previous == null ||
        (title.isNotEmpty &&
            (previous.title.isEmpty || previous.title == '网页链接'))) {
      links[url] = (url: url, title: title);
    }
  }

  final fragment = html.parseFragment(body);
  for (final anchor in fragment.querySelectorAll('a[href]')) {
    add(anchor.attributes['href'], anchor.text);
    // Visible URL text inside a link is a label, not a separate destination.
    anchor.remove();
  }

  final objects = row['url_objects'];
  if (objects is List) {
    for (final value in objects.take(20)) {
      final item = asMap(value);
      final short = webUrl(item['url_short']) ?? webUrl(item['short_url']);
      final long = webUrl(item['url_long']) ?? webUrl(item['long_url']);
      final direct = webUrl(item['url']);
      final canonical = [long, direct]
          .whereType<String>()
          .where((url) => sharedWeiboPostId(url) != null)
          .firstOrNull;
      if (canonical != null && short != null) links.remove(short);
      final url = canonical ?? short ?? long ?? direct;
      add(url, item['url_title'] ?? item['title']);
    }
  }
  for (final url in _urlsIn(fragment.text ?? '')) {
    add(url, null);
  }
  return List.unmodifiable(links.values);
}

final _urlPattern = RegExp(
  r'''https?://[^\s<>"'，。！？、；：）】《》「」]+''',
  caseSensitive: false,
);
final _trailingPunctuation = RegExp(r'[.,!?;:)\]]+$');

Iterable<String> _urlsIn(String text) => _urlPattern.allMatches(text).map(
      (match) => match[0]!.replaceFirst(_trailingPunctuation, ''),
    );

/// Return the first recognizable Weibo status URL in share copy.
({String id, String slug})? firstSharedWeiboPost(String text) {
  for (final url in _urlsIn(text)) {
    if (_sharedWeiboPost(url) case final post?) return post;
  }
  return null;
}

/// Numeric profile links that can open the native Weibo profile page.
String? sharedWeiboProfileId(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.port != (uri.scheme == 'https' ? 443 : 80) ||
      !const {'m.weibo.cn', 'weibo.com', 'www.weibo.com'}.contains(uri.host)) {
    return null;
  }
  try {
    final parts = uri.pathSegments;
    if (parts.length != 2 ||
        (parts.first != 'u' &&
            !(uri.host == 'm.weibo.cn' && parts.first == 'profile'))) {
      return null;
    }
    return RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(parts.last)
        ? parts.last
        : null;
  } on FormatException {
    return null;
  }
}

/// Convert the public link's base-62 slug to the decimal ID used by statuses/show.
String? sharedWeiboPostId(String value) => _sharedWeiboPost(value)?.id;

({String id, String slug})? _sharedWeiboPost(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.port != (uri.scheme == 'https' ? 443 : 80)) return null;
  final List<String> segments;
  try {
    segments = uri.pathSegments;
  } on FormatException {
    return null;
  }
  if (segments.length != 2) return null;
  final [prefix, slug] = segments;
  if (uri.host == 'm.weibo.cn') {
    if (!const {'detail', 'status'}.contains(prefix)) return null;
    if (RegExp(r'^[1-9]\d{0,19}$').hasMatch(slug))
      return (id: slug, slug: slug);
  } else if (!const {'weibo.com', 'www.weibo.com'}.contains(uri.host) ||
      (prefix != 'detail' && !RegExp(r'^\d{1,20}$').hasMatch(prefix))) {
    return null;
  } else if (RegExp(r'^[1-9]\d{0,19}$').hasMatch(slug)) {
    return (id: slug, slug: slug);
  }
  if (!RegExp(r'^[a-zA-Z0-9]{1,11}$').hasMatch(slug)) return null;
  const alphabet =
      '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
  var result = '';
  for (var end = slug.length; end > 0; end -= 4) {
    final start = end > 4 ? end - 4 : 0;
    var number = 0;
    for (final char in slug.substring(start, end).split('')) {
      number = number * 62 + alphabet.indexOf(char);
    }
    if (start > 0 && number >= 10000000) return null;
    result = (start == 0 ? '$number' : '$number'.padLeft(7, '0')) + result;
  }
  return RegExp(r'^[1-9]\d{0,19}$').hasMatch(result)
      ? (id: result, slug: slug)
      : null;
}

/// Deep-link URIs for jumping to the matching conversation in the official
/// Weibo client when a DM link cannot be parsed natively in-app.
List<Uri> officialWeiboChatUris({required String id, required bool group}) {
  final trimmed = id.trim();
  if (trimmed.isEmpty) return const [];
  if (group) {
    return [
      Uri(
          scheme: 'sinaweibo',
          host: 'groupchat',
          queryParameters: {'gid': trimmed}),
      Uri(
          scheme: 'sinaweibo',
          host: 'messagelist',
          queryParameters: {'gid': trimmed}),
    ];
  }
  return [
    Uri(
        scheme: 'sinaweibo',
        host: 'messagelist',
        queryParameters: {'uid': trimmed}),
    Uri(scheme: 'sinaweibo', host: 'chat', queryParameters: {'uid': trimmed}),
  ];
}
