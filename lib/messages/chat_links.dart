import 'package:html/parser.dart' as html;

import '../feed/feed_data.dart';

typedef ChatLink = ({String url, String title});

const _genericChatLinkLabels = {
  '',
  '网页链接',
  '分享内容',
  '分享微博',
  '查看详情',
  '微博',
  '链接',
};

Map<String, String> _safeQueryParams(Uri uri) {
  try {
    return uri.queryParameters;
  } on FormatException {
    return const {};
  } on ArgumentError {
    return const {};
  }
}

/// Unwraps Weibo redirect wrappers (`sinaurl`, `openapp`, `share.api.weibo.cn`,
/// `sinaweibo://`) to the underlying HTTP/HTTPS destination when available.
String? unwrapWeiboRedirectUrl(String value) {
  var current = value.trim();
  if (current.isEmpty || current.length > 4096) return null;
  for (var hop = 0; hop < 4; hop++) {
    final uri = Uri.tryParse(webUrl(current) ?? current);
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    if (scheme == 'sinaweibo') {
      final params = _safeQueryParams(uri);
      final target = params['url'] ?? params['u'] ?? params['scheme'];
      if (target != null && target.trim().isNotEmpty) {
        current = target.trim();
        continue;
      }
      if (host == 'detail' || host == 'status' || host == 'mblog') {
        final postId = params['mblogid'] ?? params['id'] ?? params['mid'];
        if (postId != null &&
            (RegExp(r'^[1-9]\d{0,19}$').hasMatch(postId) ||
                RegExp(r'^[a-zA-Z0-9]{1,11}$').hasMatch(postId))) {
          return 'https://m.weibo.cn/detail/$postId';
        }
      } else if (host == 'userinfo' || host == 'user') {
        final uid = params['uid'];
        if (uid != null && RegExp(r'^[1-9]\d{0,19}$').hasMatch(uid)) {
          return 'https://m.weibo.cn/u/$uid';
        }
      } else if (host == 'live' || host == 'wblive') {
        final liveId = params['live_id'] ?? params['id'];
        if (liveId != null &&
            RegExp(r'^[a-zA-Z0-9:_-]{4,80}$').hasMatch(liveId)) {
          return 'https://weibo.com/l/wblive/p/show/$liveId';
        }
      }
      return null;
    }
    if (scheme != 'http' && scheme != 'https') return null;
    final path = uri.path.toLowerCase();
    if ((const {'weibo.cn', 'm.weibo.cn', 'weibo.com', 'www.weibo.com'}
                .contains(host) &&
            (path == '/sinaurl' ||
                path.startsWith('/sinaurl/') ||
                path == '/openapp')) ||
        const {'share.api.weibo.cn', 'open.weibo.com'}.contains(host)) {
      final params = _safeQueryParams(uri);
      final target = params['u'] ??
          params['toasturl'] ??
          params['url'] ??
          params['target'] ??
          params['scheme'];
      if (target != null &&
          target.trim().isNotEmpty &&
          target.trim() != current) {
        current = target.trim();
        continue;
      }
    }
    return webUrl(current);
  }
  return webUrl(current);
}

bool _isCanonicalWeiboUrl(String url) {
  if (sharedWeiboPostId(url) != null || sharedWeiboProfileId(url) != null) {
    return true;
  }
  final uri = Uri.tryParse(url);
  return uri != null && weiboLiveIdFromUri(uri) != null;
}

bool _isShortenerUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  final host = uri.host.toLowerCase();
  return host == 't.cn' ||
      (const {'weibo.cn', 'm.weibo.cn'}.contains(host) &&
          uri.path.toLowerCase().startsWith('/sinaurl'));
}

String? _normalizedWebUrl(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed.length > 4096) return null;
  final web = webUrl(trimmed);
  return unwrapWeiboRedirectUrl(web ?? trimmed) ?? web;
}

bool _isInlineReferenceLink(String url, String title) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !const {'weibo.com', 'www.weibo.com', 'm.weibo.cn'}.contains(uri.host)) {
    return false;
  }
  if (uri.path.startsWith('/n/') || uri.path.startsWith('/k/')) return true;
  final label = plainText(title).trim().replaceFirstMapped(
        RegExp(r'^%(?:40|23)'),
        (match) => match[0] == '%40' ? '@' : '#',
      );
  if (uri.path.startsWith('/u/')) return label.startsWith('@');
  return uri.path == '/search' &&
      label.startsWith('#') &&
      (_safeQueryParams(uri)['containerid']?.startsWith('100103') ?? false);
}

bool isInlineChatReferenceLink(String url, String title) {
  final target = _normalizedWebUrl(url);
  return target != null && _isInlineReferenceLink(target, title);
}

String? _shortenerCanonicalKey(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !_isShortenerUrl(url)) return null;
  if (uri.host.toLowerCase() == 't.cn') {
    try {
      final seg = uri.pathSegments.where((s) => s.isNotEmpty).firstOrNull;
      return seg == null ? null : 't.cn/$seg';
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
  return 'sinaurl:${uri.path.toLowerCase()}${uri.hasQuery ? '?${uri.query}' : ''}';
}

String chatLinkDedupKey(String value) {
  final url = _normalizedWebUrl(value) ?? value.trim();
  final postId = sharedWeiboPostId(url);
  if (postId != null) return 'post:$postId';
  final profileId = sharedWeiboProfileId(url);
  if (profileId != null) return 'profile:$profileId';
  final uri = Uri.tryParse(url);
  if (uri != null) {
    final liveId = weiboLiveIdFromUri(uri);
    if (liveId != null) return 'live:$liveId';
    final shortKey = _shortenerCanonicalKey(url);
    if (shortKey != null) return 'short:$shortKey';
    if ((uri.scheme == 'http' || uri.scheme == 'https') && !uri.hasPort) {
      return 'web://${uri.host.toLowerCase()}${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}${uri.hasFragment ? '#${uri.fragment}' : ''}';
    }
  }
  return url;
}

List<ChatLink> parseChatLinks(String body, Map<String, dynamic> row) {
  final links = <String, ChatLink>{};
  final suppressedShortKeys = <String>{};
  final inlineKeys = <String>{};

  void suppressShort(Object? value) {
    if (value is! String) return;
    for (final candidate
        in {webUrl(value.trim()), _normalizedWebUrl(value)}.nonNulls) {
      final shortKey = _shortenerCanonicalKey(candidate);
      if (shortKey != null) {
        suppressedShortKeys.add(shortKey);
        links.remove('short:$shortKey');
      }
    }
  }

  void add(Object? value, Object? label) {
    final url = _normalizedWebUrl(value);
    if (url == null) return;
    final shortKey = _shortenerCanonicalKey(url);
    if (shortKey != null && suppressedShortKeys.contains(shortKey)) return;
    final key = chatLinkDedupKey(url);
    if (inlineKeys.contains(key)) return;
    final title = label is String ? plainText(label).trim() : '';
    if (_isInlineReferenceLink(url, title)) {
      inlineKeys.add(key);
      links.remove(key);
      return;
    }
    final previous = links[key];
    if (previous == null) {
      if (links.length >= 20) return;
      links[key] = (url: url, title: title);
      return;
    }
    var nextUrl = previous.url;
    if (previous.url.startsWith('http://') && url.startsWith('https://')) {
      final old = Uri.tryParse(previous.url);
      final next = Uri.tryParse(url);
      if (old != null &&
          next != null &&
          old.host.toLowerCase() == next.host.toLowerCase() &&
          old.path == next.path &&
          old.query == next.query) nextUrl = url;
    }
    final nextTitle = title.isNotEmpty &&
            (previous.title.isEmpty ||
                (!_genericChatLinkLabels.contains(title) &&
                    _genericChatLinkLabels.contains(previous.title)))
        ? title
        : previous.title;
    links[key] = (url: nextUrl, title: nextTitle);
  }

  String? statusUrl(Map<String, dynamic> status) {
    final rawId = status['idstr'] ?? status['id'] ?? status['mid'];
    final id = rawId is int
        ? '$rawId'
        : rawId is String
            ? rawId.trim()
            : '';
    if (RegExp(r'^[1-9]\d{0,19}$').hasMatch(id) ||
        RegExp(r'^[a-zA-Z0-9]{4,11}$').hasMatch(id)) {
      return 'https://m.weibo.cn/detail/$id';
    }
    return null;
  }

  String statusTitle(Map<String, dynamic> status, Object? fallback) {
    final user = asMap(status['user']);
    final author =
        plainText('${user['screen_name'] ?? user['name'] ?? ''}').trim();
    final text = plainText('${status['text'] ?? ''}').trim();
    if (author.isNotEmpty && text.isNotEmpty) return '$author: $text';
    if (text.isNotEmpty) return text;
    if (author.isNotEmpty) return author;
    return fallback is String ? fallback : '';
  }

  void collectMap(Map<String, dynamic> item,
      {Object? fallbackTitle, Object? inheritedShort, int depth = 0}) {
    if (item.isEmpty || depth > 4 || links.length >= 20) return;
    final title = item['url_title'] ??
        item['title'] ??
        item['content1'] ??
        item['name'] ??
        fallbackTitle;

    final status = asMap(item['status']).isNotEmpty
        ? asMap(item['status'])
        : asMap(item['mblog']);
    final derivedStatusUrl = status.isEmpty ? null : statusUrl(status);

    final user = asMap(item['user']);
    final rawUid = user['idstr'] ?? user['id'];
    final uidStr = rawUid is int
        ? '$rawUid'
        : rawUid is String
            ? rawUid.trim()
            : '';
    final derivedUserUrl = RegExp(r'^[1-9]\d{4,19}$').hasMatch(uidStr)
        ? 'https://m.weibo.cn/u/$uidStr'
        : null;

    final shortRaw = item['url_short'] ??
        item['short_url'] ??
        item['shortUrl'] ??
        item['url_ori'] ??
        item['ori_url'];
    final short = _normalizedWebUrl(shortRaw);
    final targets = [
      item['url_long'] ?? item['long_url'] ?? item['longUrl'],
      item['target_url'],
      item['h5_url'],
      item['page_url'],
      item['scheme'],
      item['url'],
      item['link'],
    ].map(_normalizedWebUrl).nonNulls.toList();

    final candidates = <String>[
      ...targets,
      if (derivedStatusUrl != null) derivedStatusUrl,
      if (short != null) short,
    ];
    final label = title is String ? title : '';
    final inline = [
      for (final url in candidates)
        if (_isInlineReferenceLink(url, label)) url,
      if (candidates.isEmpty &&
          derivedUserUrl != null &&
          _isInlineReferenceLink(derivedUserUrl, label))
        derivedUserUrl,
    ];
    if (inline.isNotEmpty) {
      for (final url in inline) {
        final key = chatLinkDedupKey(url);
        inlineKeys.add(key);
        links.remove(key);
      }
      suppressShort(shortRaw);
      suppressShort(inheritedShort);
      for (final target in targets) {
        suppressShort(target);
      }
      return;
    }
    final canonical = candidates.where(_isCanonicalWeiboUrl).firstOrNull ??
        candidates.where((url) => !_isShortenerUrl(url)).firstOrNull;
    final canonicalPostId =
        canonical == null ? null : sharedWeiboPostId(canonical);
    final derivedPostId =
        derivedStatusUrl == null ? null : sharedWeiboPostId(derivedStatusUrl);
    if (canonical != null) {
      suppressShort(shortRaw);
      suppressShort(inheritedShort);
      if (short != null && _isShortenerUrl(short) && short != canonical) {
        suppressShort(short);
      }
      final useStatusLabel = status.isNotEmpty &&
          (derivedStatusUrl == canonical ||
              (canonicalPostId != null && canonicalPostId == derivedPostId));
      add(canonical, useStatusLabel ? statusTitle(status, title) : title);
    } else {
      final fallback = short ?? targets.firstOrNull;
      if (fallback != null) {
        add(fallback, title);
      } else if (derivedUserUrl != null) {
        add(derivedUserUrl, user['screen_name'] ?? title);
      }
    }

    for (final nestedKey in const ['info', 'object', 'status', 'mblog']) {
      if ((nestedKey == 'status' || nestedKey == 'mblog') &&
          canonicalPostId != null &&
          canonicalPostId == derivedPostId) {
        continue;
      }
      final nested = asMap(item[nestedKey]);
      if (nested.isNotEmpty) {
        collectMap(nested,
            fallbackTitle: title,
            inheritedShort: shortRaw ?? inheritedShort,
            depth: depth + 1);
      }
    }
    for (final listKey in const ['url_objects', 'url_struct']) {
      final nestedList = item[listKey];
      if (nestedList is List) {
        for (final entry in nestedList.take(20)) {
          collectMap(asMap(entry), fallbackTitle: title, depth: depth + 1);
        }
      } else if (nestedList is Map) {
        collectMap(asMap(nestedList), fallbackTitle: title, depth: depth + 1);
      }
    }
  }

  final fragment = html.parseFragment(body);
  for (final anchor in fragment.querySelectorAll('a[href]')) {
    final href = anchor.attributes['href'];
    final unwrapped = href == null ? null : unwrapWeiboRedirectUrl(href);
    if (href != null && unwrapped != null && unwrapped != webUrl(href)) {
      suppressShort(href);
    }
    final dataUrl = anchor.attributes['data-url'];
    final chosen = unwrapped ?? href;
    final normalized = _normalizedWebUrl(chosen);
    if (normalized != null && !_isShortenerUrl(normalized)) {
      suppressShort(dataUrl);
    }
    add(chosen, anchor.text);
    // Visible URL text inside a link is a label, not a separate destination.
    anchor.remove();
  }

  for (final listKey in const ['url_objects', 'url_struct']) {
    final raw = row[listKey];
    if (raw is List) {
      for (final value in raw.take(20)) {
        collectMap(asMap(value));
      }
    } else if (raw is Map) {
      collectMap(asMap(raw));
    }
  }
  for (final mapKey in const ['page_info', 'card_info', 'status', 'mblog']) {
    final nested = asMap(row[mapKey]);
    if (nested.isNotEmpty) collectMap(nested);
  }
  final attachment = asMap(row['attachment']);
  if (attachment.isNotEmpty) {
    for (final subKey in const [
      'page_info',
      'card_info',
      'status',
      'mblog',
      'url_objects',
      'url_struct',
    ]) {
      final value = attachment[subKey];
      if (value is List) {
        for (final entry in value.take(20)) {
          collectMap(asMap(entry));
        }
      } else if (value is Map) {
        collectMap(asMap(value));
      }
    }
  }
  for (final url in _urlsIn(fragment.text ?? '')) {
    add(url, null);
  }
  return List.unmodifiable(links.values);
}

final _urlPattern = RegExp(
  r'''(?:https?|sinaweibo)://[^\s<>"'，。！？、；：）】《》「」]+|(?<![a-zA-Z0-9._/@:-])(?:(?:m|www)\.)?(?:weibo\.(?:com|cn)|t\.cn)/[^\s<>"'，。！？、；：）】《》「」]+''',
  caseSensitive: false,
);
final _trailingPunctuation = RegExp(r'[.,!?;:)\]]+$');

Iterable<String> _urlsIn(String text) sync* {
  for (final match in _urlPattern.allMatches(text)) {
    final cleaned = match[0]!.replaceFirst(_trailingPunctuation, '');
    if (cleaned.isEmpty) continue;
    final lower = cleaned.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('sinaweibo://')) {
      yield cleaned;
    } else {
      yield 'https://$cleaned';
    }
  }
}

/// Return the first recognizable Weibo status URL in share copy.
({String id, String slug})? firstSharedWeiboPost(String text) {
  for (final url in _urlsIn(text)) {
    if (_sharedWeiboPost(url) case final post?) return post;
  }
  return null;
}

/// Numeric profile links that can open the native Weibo profile page.
String? sharedWeiboProfileId(String value) {
  final target = unwrapWeiboRedirectUrl(value) ?? value;
  final uri = Uri.tryParse(target);
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.port != (uri.scheme == 'https' ? 443 : 80) ||
      !const {'m.weibo.cn', 'weibo.com', 'www.weibo.com'}.contains(uri.host)) {
    return null;
  }
  try {
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length == 1 &&
        RegExp(r'^[1-9][0-9]{4,19}$').hasMatch(parts.first)) {
      return parts.first;
    }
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
  } on ArgumentError {
    return null;
  }
}

/// Convert the public link's base-62 slug to the decimal ID used by statuses/show.
String? sharedWeiboPostId(String value) => _sharedWeiboPost(value)?.id;

({String id, String slug})? _sharedWeiboPost(String value) {
  final target = unwrapWeiboRedirectUrl(value) ?? value;
  final uri = Uri.tryParse(target);
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.port != (uri.scheme == 'https' ? 443 : 80)) return null;
  if (uri.host == 'share.api.weibo.cn') {
    final params = _safeQueryParams(uri);
    final qid = params['weibo_id'] ?? params['id'] ?? params['mid'];
    if (qid != null && RegExp(r'^[1-9]\d{0,19}$').hasMatch(qid)) {
      return (id: qid, slug: qid);
    }
    final match =
        RegExp(r'^/share/(?:\d+,)?([1-9]\d{0,19})\.html$').firstMatch(uri.path);
    if (match != null) {
      final id = match.group(1)!;
      return (id: id, slug: id);
    }
    return null;
  }
  final List<String> segments;
  try {
    segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
  if (!const {'m.weibo.cn', 'weibo.com', 'www.weibo.com'}.contains(uri.host)) {
    return null;
  }
  if (segments.length == 1 &&
      const {'detail', 'status'}.contains(segments.first)) {
    final params = _safeQueryParams(uri);
    final qid = params['id'] ?? params['mid'] ?? params['mblogid'];
    if (qid == null || qid.isEmpty) return null;
    if (RegExp(r'^[1-9]\d{0,19}$').hasMatch(qid)) {
      return (id: qid, slug: qid);
    }
    return _decodeBase62PostSlug(qid);
  }
  if (segments.length != 2) return null;
  final [prefix, slug] = segments;
  if (uri.host == 'm.weibo.cn') {
    if (!const {'detail', 'status'}.contains(prefix) &&
        !RegExp(r'^\d{1,20}$').hasMatch(prefix)) return null;
    if (RegExp(r'^[1-9]\d{0,19}$').hasMatch(slug))
      return (id: slug, slug: slug);
  } else if (!const {'detail', 'status'}.contains(prefix) &&
      !RegExp(r'^\d{1,20}$').hasMatch(prefix)) {
    return null;
  } else if (RegExp(r'^[1-9]\d{0,19}$').hasMatch(slug)) {
    return (id: slug, slug: slug);
  }
  return _decodeBase62PostSlug(slug);
}

const _postSlugAlphabet =
    '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';

String? encodeWeiboPostSlug(String id) {
  if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(id)) return null;
  var result = '';
  for (var end = id.length; end > 0; end -= 7) {
    final start = end > 7 ? end - 7 : 0;
    var number = int.parse(id.substring(start, end));
    var chunk = '';
    do {
      chunk = _postSlugAlphabet[number % 62] + chunk;
      number ~/= 62;
    } while (number > 0);
    result = (start > 0 ? chunk.padLeft(4, '0') : chunk) + result;
  }
  return result;
}

String? weiboNativeChatPostUrl({required String postId, String? authorUid}) {
  final uid = authorUid?.trim();
  if (uid == null || !RegExp(r'^[1-9]\d{0,19}$').hasMatch(uid)) return null;
  final slug = encodeWeiboPostSlug(postId.trim());
  return slug == null ? null : 'http://weibo.com/$uid/$slug';
}

({String id, String slug})? _decodeBase62PostSlug(String slug) {
  if (!RegExp(r'^[a-zA-Z0-9]{1,11}$').hasMatch(slug)) return null;
  var result = '';
  for (var end = slug.length; end > 0; end -= 4) {
    final start = end > 4 ? end - 4 : 0;
    var number = 0;
    for (final char in slug.substring(start, end).split('')) {
      number = number * 62 + _postSlugAlphabet.indexOf(char);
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
