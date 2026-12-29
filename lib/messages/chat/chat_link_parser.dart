import 'package:html/parser.dart' as html;

import '../../feed/feed_data.dart';
import '../chat_links.dart' show ChatLink;
import 'chat_link_utils.dart';

const _genericChatLinkLabels = {
  '',
  '网页链接',
  '分享内容',
  '分享微博',
  '查看详情',
  '微博',
  '链接',
};

String? _statusUrl(Map<String, dynamic> status) {
  final rawId = status['idstr'] ?? status['id'] ?? status['mid'];
  final id = rawId is int
      ? '$rawId'
      : rawId is String
          ? rawId.trim()
          : '';
  if (isChatNumericId20(id) || isChatBase62Slug(id, minLength: 4)) {
    return 'https://m.weibo.cn/detail/$id';
  }
  return null;
}

String _statusTitle(Map<String, dynamic> status, Object? fallback) {
  final user = asMap(status['user']);
  final author =
      plainText('${user['screen_name'] ?? user['name'] ?? ''}').trim();
  final text = plainText('${status['text'] ?? ''}').trim();
  if (author.isNotEmpty && text.isNotEmpty) return '$author: $text';
  if (text.isNotEmpty) return text;
  if (author.isNotEmpty) return author;
  return fallback is String ? fallback : '';
}

List<ChatLink> parseChatLinks(String body, Map<String, dynamic> row) {
  final links = <String, ChatLink>{};
  final suppressedShortKeys = <String>{};
  final inlineKeys = <String>{};

  void suppressCandidate(String? candidate) {
    if (candidate == null) return;
    final shortKey = shortenerCanonicalChatKey(candidate);
    if (shortKey != null) {
      suppressedShortKeys.add(shortKey);
      links.remove('short:$shortKey');
    }
  }

  void suppressShort(Object? value) {
    if (value is! String) return;
    suppressCandidate(webUrl(value.trim()));
    suppressCandidate(normalizedChatWebUrl(value));
  }

  void add(Object? value, Object? label) {
    final url = normalizedChatWebUrl(value);
    if (url == null) return;
    final shortKey = shortenerCanonicalChatKey(url);
    if (shortKey != null && suppressedShortKeys.contains(shortKey)) return;
    final key = chatLinkDedupKey(url);
    if (inlineKeys.contains(key)) return;
    final title = label is String ? plainText(label).trim() : '';
    if (isInlineChatRef(url, title)) {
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
      if (key.startsWith('post:') ||
          key.startsWith('profile:') ||
          key.startsWith('live:') ||
          (old != null &&
              next != null &&
              old.host.toLowerCase() == next.host.toLowerCase() &&
              old.path == next.path &&
              old.query == next.query)) nextUrl = url;
    }
    final nextTitle = title.isNotEmpty &&
            (previous.title.isEmpty ||
                (!_genericChatLinkLabels.contains(title) &&
                    _genericChatLinkLabels.contains(previous.title)))
        ? title
        : previous.title;
    links[key] = (url: nextUrl, title: nextTitle);
  }

  void collectMap(Map<String, dynamic> item,
      {Object? fallbackTitle, Object? inheritedShort, int depth = 0}) {
    if (item.isEmpty || depth > 4 || links.length >= 20) return;
    final title = item['url_title'] ??
        item['title'] ??
        item['content1'] ??
        item['name'] ??
        fallbackTitle;

    final rawStatus = asMap(item['status']);
    final status = rawStatus.isNotEmpty ? rawStatus : asMap(item['mblog']);
    final derivedStatusUrl = status.isEmpty ? null : _statusUrl(status);

    final user = asMap(item['user']);
    final rawUid = user['idstr'] ?? user['id'];
    final uidStr = rawUid is int
        ? '$rawUid'
        : rawUid is String
            ? rawUid.trim()
            : '';
    final derivedUserUrl =
        isChatNumericUid5To20(uidStr) ? 'https://m.weibo.cn/u/$uidStr' : null;

    final shortRaw = item['url_short'] ??
        item['short_url'] ??
        item['shortUrl'] ??
        item['url_ori'] ??
        item['ori_url'];
    final short = normalizedChatWebUrl(shortRaw);
    final targets = <String>[
      if (normalizedChatWebUrl(
              item['url_long'] ?? item['long_url'] ?? item['longUrl'])
          case final u?)
        u,
      if (normalizedChatWebUrl(item['target_url']) case final u?) u,
      if (normalizedChatWebUrl(item['h5_url']) case final u?) u,
      if (normalizedChatWebUrl(item['page_url']) case final u?) u,
      if (normalizedChatWebUrl(item['scheme']) case final u?) u,
      if (normalizedChatWebUrl(item['url']) case final u?) u,
      if (normalizedChatWebUrl(item['link']) case final u?) u,
    ];

    final candidates = <String>[
      ...targets,
      if (derivedStatusUrl != null) derivedStatusUrl,
      if (short != null) short,
    ];
    final label = title is String ? title : '';
    var hasInlineRef = false;
    for (final url in candidates) {
      if (!isInlineChatRef(url, label)) continue;
      hasInlineRef = true;
      final key = chatLinkDedupKey(url);
      inlineKeys.add(key);
      links.remove(key);
    }
    if (!hasInlineRef &&
        candidates.isEmpty &&
        derivedUserUrl != null &&
        isInlineChatRef(derivedUserUrl, label)) {
      hasInlineRef = true;
      final key = chatLinkDedupKey(derivedUserUrl);
      inlineKeys.add(key);
      links.remove(key);
    }
    if (hasInlineRef) {
      suppressShort(shortRaw);
      suppressShort(inheritedShort);
      for (final target in targets) {
        suppressShort(target);
      }
      return;
    }

    String? canonical;
    for (final url in candidates) {
      if (isCanonicalWeiboChatUrl(url)) {
        canonical = url;
        break;
      }
    }
    if (canonical == null) {
      for (final url in candidates) {
        if (!isWeiboShortenerChatUrl(url)) {
          canonical = url;
          break;
        }
      }
    }
    final canonicalPostId =
        canonical == null ? null : sharedWeiboPostId(canonical);
    final derivedPostId =
        derivedStatusUrl == null ? null : sharedWeiboPostId(derivedStatusUrl);
    if (canonical != null) {
      suppressShort(shortRaw);
      suppressShort(inheritedShort);
      if (short != null &&
          isWeiboShortenerChatUrl(short) &&
          short != canonical) {
        suppressShort(short);
      }
      final useStatusLabel = status.isNotEmpty &&
          (derivedStatusUrl == canonical ||
              (canonicalPostId != null && canonicalPostId == derivedPostId));
      final preferredUrl = useStatusLabel && canonical.startsWith('http://')
          ? derivedStatusUrl
          : canonical;
      add(preferredUrl, useStatusLabel ? _statusTitle(status, title) : title);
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

  void collectRawContainer(Object? value) {
    if (value is List) {
      for (final entry in value.take(20)) {
        collectMap(asMap(entry));
      }
    } else if (value is Map) {
      collectMap(asMap(value));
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
    final normalized = normalizedChatWebUrl(chosen);
    if (normalized != null && !isWeiboShortenerChatUrl(normalized)) {
      suppressShort(dataUrl);
    }
    add(chosen, anchor.text);
    // Visible URL text inside a link is a label, not a separate destination.
    anchor.remove();
  }

  for (final listKey in const ['url_objects', 'url_struct']) {
    collectRawContainer(row[listKey]);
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
      collectRawContainer(attachment[subKey]);
    }
  }
  for (final url in extractChatUrlsInText(fragment.text ?? '')) {
    add(url, null);
  }
  return List.unmodifiable(links.values);
}
