import 'dart:convert';
import 'dart:math' as math;

import 'package:html/dom.dart' as dom;

import 'package:flutterweibo/performance/fast_patterns.dart';
import 'weibo_primitives_and_text.dart';

final _httpScheme = RegExp(r'^https?://', caseSensitive: false);
final _trailingPathSlashes = RegExp(r'^([^?#]*?)/+([?#].*)?$');
final _articlePath = RegExp(r'^/article/m/show/id/([0-9]+)$');
final _geoArticlePath = RegExp(r'^/ttarticle/x/m/geoshow/id/([0-9]+)$');
final _articleQueryId = RegExp(r'^/?(?:.*&)?id=([0-9]+)(?:&|$)');
final _invalidLiveUrlCharacter = RegExp(r'[\x00-\x20\\]');
final _liveRoomPath = RegExp(
  '^/l/wblive/(?:[pm]/)?(?:show|replay)/($_liveIdPattern)/?\$',
);
final _liveId = RegExp('^$_liveIdPattern\$');
final _videoObjectId = RegExp(r'^\d+:\d+$');

String? _nonEmptyEmbedValue(String? value) =>
    value == null || value.trim().isEmpty ? null : value;

String? _normalizedEmbedUrl(String? url) {
  final value = _nonEmptyEmbedValue(url)?.trim();
  if (value == null) return null;
  return (webUrl(value) ?? value)
      .replaceFirst(_httpScheme, '')
      .replaceFirstMapped(
          _trailingPathSlashes, (match) => '${match[1]}${match[2] ?? ''}');
}

class PostArticle {
  const PostArticle({
    required this.title,
    this.summary,
    this.author,
    this.coverUrl,
    this.id,
    this.url,
    this.webOnly = false,
  });

  final String title;
  final String? summary, author, coverUrl, id, url;

  final bool webOnly;

  bool matches(PostArticle other) {
    final ownId = _nonEmptyEmbedValue(id);
    final otherId = _nonEmptyEmbedValue(other.id);
    final ownUrl = _normalizedEmbedUrl(url);
    final otherUrl = _normalizedEmbedUrl(other.url);
    if (ownId != null && ownId == otherId ||
        ownUrl != null && ownUrl == otherUrl) {
      return true;
    }
    if (ownId != null && otherId != null ||
        ownUrl != null && otherUrl != null) {
      return false;
    }
    return title.trim().toLowerCase() == other.title.trim().toLowerCase();
  }

  PostArticle withFallback(PostArticle other) => PostArticle(
        title: _nonEmptyEmbedValue(title) ?? other.title,
        summary: _nonEmptyEmbedValue(summary) ?? other.summary,
        author: _nonEmptyEmbedValue(author) ?? other.author,
        coverUrl: _nonEmptyEmbedValue(coverUrl) ?? other.coverUrl,
        id: _nonEmptyEmbedValue(id) ?? other.id,
        url: _nonEmptyEmbedValue(url) ?? other.url,
        webOnly: webOnly,
      );

  static PostArticle? fromPage(Map<String, dynamic> page,
      {Map<String, dynamic> status = const {}}) {
    if (page['object_type'] != 'article' && page['type'] != 'article') {
      return null;
    }
    final title = embedText(page['content1']) ?? embedText(page['page_title']);
    if (title == null) return null;
    var url = webUrl(page['page_url']);
    final links = status['url_struct'];
    if (articleIdFromUrl(Uri.tryParse(url ?? '')) == null && links is List) {
      String? fallback;
      String? resolved;
      for (final link in links.map(asMap)) {
        final samePage =
            page['page_id'] != null && link['page_id'] == page['page_id'];
        if (!samePage && (url == null || webUrl(link['short_url']) != url)) {
          continue;
        }
        for (final field in ['long_url', 'h5_target_url']) {
          final candidate = webUrl(link[field]);
          if (candidate == null) continue;
          fallback ??= candidate;
          if (articleIdFromUrl(Uri.tryParse(candidate)) != null) {
            resolved = candidate;
            break;
          }
        }
        if (resolved != null) break;
      }
      url = resolved ?? url ?? fallback;
    }
    final id = articleIdFromUrl(Uri.tryParse(url ?? '')) ??
        _articleId(page['page_id']) ??
        _articleId(page['object_id']);
    return PostArticle(
      title: title,
      summary: embedText(page['content2']) ??
          embedText(page['content2_html']) ??
          embedText(page['page_desc']),
      author: embedText(page['author_name']) ??
          embedText(asMap(page['author'])['screen_name']) ??
          embedText(asMap(page['user'])['screen_name']),
      coverUrl: imageUrl(asMap(page['page_pic'])['url']) ??
          imageUrl(page['page_pic']),
      id: id,
      // Do not block native authenticated article loading on mblog_vip_type & 2;
      // the logged-in server response determines unlocked vs locked + preview.
      webOnly: false,
      url: url ??
          (id == null ? null : 'https://weibo.com/ttarticle/p/show?id=$id'),
    );
  }
}

String? _articleId(Object? value) {
  final source = '${value ?? ''}';
  final raw = source.startsWith('1022:') ? source.substring(5) : source;
  return raw.length >= 10 && raw.length <= 32 && isAsciiDigits(raw)
      ? raw
      : null;
}

String? articleIdFromUrl(Uri? uri) {
  try {
    if (uri == null || uri.userInfo.isNotEmpty) return null;
    final https = uri.scheme == 'https' && uri.port == 443;
    final http = uri.scheme == 'http' && uri.port == 80;
    if (!https && !http) return null;
    if (uri.host == 'card.weibo.com') {
      final match = _articlePath.firstMatch(uri.path);
      return _articleId(match?[1]);
    }
    if (uri.host == 'media.weibo.cn' && uri.path == '/article') {
      return _articleId(uri.queryParameters['id']);
    }
    if (const {'weibo.com', 'www.weibo.com', 'm.weibo.cn'}.contains(uri.host)) {
      final geoMatch = _geoArticlePath.firstMatch(uri.path);
      if (geoMatch != null) return _articleId(geoMatch[1]);
      if (const {'/ttarticle/p/show', '/ttarticle/x/m/show'}
          .contains(uri.path)) {
        final queryId = uri.queryParameters['id'];
        if (queryId != null) return _articleId(queryId);
        if (uri.path == '/ttarticle/x/m/show') {
          return _articleId(_articleQueryId.firstMatch(uri.fragment)?[1]);
        }
      }
    }
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
  return null;
}

Map<String, dynamic>? articleDetailData(String source) {
  final payload = jsonDecode(source);
  if (payload is! Map ||
      (payload['code'] != '100000' && payload['code'] != 100000) ||
      payload['data'] is! Map) {
    return null;
  }
  return asMap(payload['data']);
}

bool articleDetailIsLocked(Map<String, dynamic> data) {
  final payInfo = asMap(data['pay_info']);
  final payUnlocked = weiboFlag(data['pay_status']) == true ||
      weiboFlag(payInfo['member']) == true ||
      weiboFlag(payInfo['free_read']) == true;
  return ((weiboFlag(data['is_pay']) == true ||
              weiboFlag(data['is_vclub']) == true) &&
          !payUnlocked) ||
      (weiboFlag(data['is_single_pay_new']) == true &&
          weiboFlag(data['single_pay_new_ispay']) != true) ||
      (weiboFlag(data['is_svip']) == true &&
          weiboFlag(data['is_svip_pay']) != true);
}

/// Parses `#vplus_payread`'s `action-data` JSON payload if present.
Map<String, dynamic> vplusPayreadData(dom.Document document) {
  final vplus = document.querySelector('#vplus_payread');
  final rawAction = vplus?.attributes['action-data'];
  if (rawAction == null || !rawAction.trim().startsWith('{')) return const {};
  try {
    return asMap(jsonDecode(rawAction));
  } catch (_) {
    return const {};
  }
}

class PostPoll {
  const PostPoll({
    required this.title,
    this.id,
    this.parted = false,
    this.minSelect = 1,
    this.maxSelect = 1,
    this.voteType,
    this.options = const [],
    this.participants,
    this.multiple,
    this.ended,
    this.expiresAt,
    this.remaining,
    this.url,
  });

  final String title;
  final String? id;
  final bool parted;
  final int minSelect, maxSelect;
  final int? voteType;
  final List<PostPollOption> options;
  final int? participants;
  final bool? multiple, ended;
  final DateTime? expiresAt;
  final String? remaining, url;

  bool get canVoteNatively =>
      id != null &&
      options.isNotEmpty &&
      options.every((o) => o.id != null) &&
      (voteType == null || const {0, 1, 4, 5}.contains(voteType));

  bool matches(PostPoll other) {
    if (id != null && other.id != null) return id == other.id;
    final ownUrl = _normalizedEmbedUrl(url);
    return ownUrl != null && ownUrl == _normalizedEmbedUrl(other.url) ||
        title.trim().toLowerCase() == other.title.trim().toLowerCase();
  }

  PostPoll withFallback(PostPoll other) => PostPoll(
        title: _nonEmptyEmbedValue(title) ?? other.title,
        id: id ?? other.id,
        parted: parted || other.parted,
        minSelect: (options.isEmpty || id == null) && maxSelect == 1
            ? other.minSelect
            : minSelect,
        maxSelect: (options.isEmpty || id == null) && maxSelect == 1
            ? other.maxSelect
            : maxSelect,
        voteType: voteType ?? other.voteType,
        options: options.isEmpty || (!canVoteNatively && other.canVoteNatively)
            ? other.options
            : options,
        participants: participants ?? other.participants,
        multiple: multiple ?? other.multiple,
        ended: ended ?? other.ended,
        expiresAt: expiresAt ?? other.expiresAt,
        remaining: _nonEmptyEmbedValue(remaining) ?? other.remaining,
        url: _nonEmptyEmbedValue(url) ?? other.url,
      );

  static PostPoll? fromPage(Map<String, dynamic> page, {String? postId}) {
    const kinds = {'vote', 'hudongvote'};
    if (!kinds.contains(page['type']) && !kinds.contains(page['object_type'])) {
      return null;
    }
    final card = asMap(page['card_info']);
    final nested = asMap(card['vote_object']);
    final direct = asMap(page['vote_object']);
    final vote = nested.isNotEmpty
        ? nested
        : direct.isNotEmpty
            ? direct
            : page;
    return fromVoteObject({
      ...vote,
      'content': page['page_title'] ?? vote['content'],
      'target_url': webUrl(vote['target_url']) ?? page['page_url'],
    }, postId: postId);
  }

  static PostPoll? fromVoteObject(Map<String, dynamic> vote,
      {PostPoll? fallback, String? postId}) {
    final title = embedText(vote['content']) ?? fallback?.title;
    if (title == null) return null;
    final rawOptions = vote['vote_list'];
    final options = rawOptions is List && rawOptions.isNotEmpty
        ? List<PostPollOption>.unmodifiable([
            for (final option in rawOptions.map(asMap))
              if (embedText(option['content']) case final label?)
                PostPollOption(
                  text: label,
                  id: _nonEmptyEmbedValue('${option['id'] ?? ''}'),
                  selected: weiboFlag(option['selected']) == true ||
                      integer(option['selected']) == 1,
                  votes: _nonNegative(option['part_num']),
                  fraction: _pollFraction(option['part_ratio']),
                ),
          ])
        : fallback?.options ?? const <PostPollOption>[];
    final multiple = weiboFlag(vote['is_multi_select']) ?? fallback?.multiple;
    final minSelect =
        (integer(vote['minimum']) ?? fallback?.minSelect ?? 1).clamp(1, 99);
    final maxSelect = (integer(vote['maximum']) ??
            (multiple == true
                ? math.max(minSelect, options.length)
                : minSelect))
        .clamp(minSelect, 99);
    final expires = integer(vote['expire_date']);
    return PostPoll(
      title: title,
      id: _nonEmptyEmbedValue('${vote['id'] ?? ''}') ?? fallback?.id,
      options: options,
      multiple: multiple,
      minSelect: minSelect,
      maxSelect: maxSelect,
      parted: weiboFlag(vote['parted']) == true ||
          (integer(vote['parted']) ?? 0) > 0 ||
          options.any((o) => o.selected),
      voteType: integer(vote['vote_type']) ?? fallback?.voteType,
      participants: _nonNegative(vote['part_info']) ?? fallback?.participants,
      ended: switch (integer(vote['state'])) {
        0 => true,
        1 => false,
        _ => fallback?.ended,
      },
      expiresAt: expires != null && expires > 0 && expires < 253402300800
          ? DateTime.fromMillisecondsSinceEpoch(expires * 1000, isUtc: true)
          : fallback?.expiresAt,
      remaining: embedText(vote['remaining_time']) ?? fallback?.remaining,
      url: webUrl(vote['target_url']) ??
          fallback?.url ??
          (postId != null && isPositiveNumericId(postId)
              ? 'https://m.weibo.cn/detail/$postId'
              : null),
    );
  }
}

class PostPollOption {
  const PostPollOption(
      {required this.text,
      this.votes,
      this.fraction,
      this.id,
      this.selected = false});

  final String? id;
  final bool selected;

  final String text;
  final int? votes;
  final double? fraction;
}

String? embedText(Object? value) {
  if (value is! String) return null;
  final text = plainText(value);
  return text.isEmpty ? null : text;
}

int? _nonNegative(Object? value) {
  final number = integer(value);
  return number != null && number >= 0 ? number : null;
}

double? _pollFraction(Object? value) {
  final fraction = double.tryParse('$value');
  return fraction != null && fraction >= 0 && fraction <= 1 ? fraction : null;
}

const _liveIdPattern = r'[0-9A-Za-z:_-]+';
const _liveRoomHosts = {'live.weibo.com', 'zhibo.weibo.com'};

bool _isWeiboLivePath(String path) =>
    path.startsWith('/l/wblive') || path == '/l/pc/anchor/live';

bool isWeiboLiveUri(Uri? uri) {
  if (uri == null || uri.userInfo.isNotEmpty) return false;
  if (uri.scheme == 'sinaweibo') return uri.host == 'wblive';
  if (!const {'http', 'https'}.contains(uri.scheme) ||
      (uri.hasPort && uri.port != (uri.scheme == 'https' ? 443 : 80))) {
    return false;
  }
  return _liveRoomHosts.contains(uri.host) ||
      (const {'weibo.com', 'www.weibo.com', 'm.weibo.cn'}.contains(uri.host) &&
          _isWeiboLivePath(uri.path));
}

/// Extracts the Weibo Live room ID (`live_id`, e.g. `1022:2321325373960371437702`)
/// from any recognized Weibo Live URL.
String? weiboLiveIdFromUrl(String? raw) {
  final normalized = webUrl(raw);
  if (normalized != null) {
    return weiboLiveIdFromUri(Uri.tryParse(normalized));
  }
  if (raw == null || _invalidLiveUrlCharacter.hasMatch(raw)) return null;
  final uri = Uri.tryParse(raw.trim());
  return weiboLiveIdFromUri(uri);
}

String? weiboLiveIdFromUri(Uri? uri) {
  if (uri == null || !isWeiboLiveUri(uri)) return null;
  String? candidate;
  try {
    if (uri.scheme == 'sinaweibo') {
      candidate = uri.queryParameters['live_id'] ?? uri.queryParameters['id'];
    } else {
      final path = uri.path;
      final roomMatch = _liveRoomPath.firstMatch(path);
      if (roomMatch != null) {
        candidate = roomMatch[1];
      } else if (_isWeiboLivePath(path)) {
        candidate = uri.queryParameters['live_id'] ?? uri.queryParameters['id'];
      } else if (_liveRoomHosts.contains(uri.host)) {
        candidate = uri.queryParameters['live_id'] ??
            uri.queryParameters['id'] ??
            (uri.pathSegments.length == 1 ? uri.pathSegments.first : null);
      }
    }
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
  if (candidate == null) return null;
  final trimmed = candidate.trim();
  return _liveId.hasMatch(trimmed) && trimmed.length >= 6 ? trimmed : null;
}

class PostLive {
  const PostLive({
    required this.liveId,
    required this.title,
    this.author,
    this.coverUrl,
    this.pageUrl,
    this.status,
    this.isLive,
  });

  final String liveId;
  final String title;
  final String? author;
  final String? coverUrl;
  final String? pageUrl;
  final int? status;
  final bool? isLive;

  bool matches(PostLive other) => liveId == other.liveId;

  PostLive withFallback(PostLive other) {
    final ownTitle = _nonEmptyEmbedValue(title);
    final fallbackTitle = _nonEmptyEmbedValue(other.title);
    final preferFallbackTitle = ownTitle?.trim() == '微博直播' &&
        fallbackTitle != null &&
        fallbackTitle.trim() != '微博直播';

    return PostLive(
      liveId: liveId,
      title: preferFallbackTitle
          ? fallbackTitle
          : ownTitle ?? fallbackTitle ?? title,
      author: _nonEmptyEmbedValue(author) ?? other.author,
      coverUrl: _nonEmptyEmbedValue(coverUrl) ?? other.coverUrl,
      pageUrl: _nonEmptyEmbedValue(pageUrl) ?? other.pageUrl,
      status: status ?? other.status,
      isLive: isLive ?? other.isLive,
    );
  }

  static PostLive? fromPage(
    Map<String, dynamic> page, {
    Map<String, dynamic> status = const {},
  }) {
    if (page.isEmpty) return null;
    final type = '${page['type'] ?? ''}'.trim().toLowerCase();
    final objectType = '${page['object_type'] ?? ''}'.trim().toLowerCase();
    final pageUrl = webUrl(page['page_url']);
    var liveId = weiboLiveIdFromUrl(pageUrl);
    final isLivePage = type == 'live' || objectType == 'live' || liveId != null;
    if (!isLivePage) return null;
    if (liveId == null) {
      for (final raw in [page['object_id'], page['page_id']]) {
        final value = '${raw ?? ''}'.trim();
        if (_videoObjectId.hasMatch(value)) {
          liveId = value;
          break;
        }
      }
    }
    var resolvedPageUrl = pageUrl;
    if (liveId == null && status['url_struct'] is List) {
      for (final entity in (status['url_struct'] as List).map(asMap)) {
        final longUrl =
            webUrl(entity['long_url']) ?? webUrl(entity['h5_target_url']);
        final id = weiboLiveIdFromUrl(longUrl);
        if (id != null) {
          liveId = id;
          resolvedPageUrl ??= longUrl;
          break;
        }
      }
    }
    if (liveId == null) return null;
    final media = asMap(page['media_info']);
    final user = asMap(page['user']);
    final statusUser = asMap(status['user']);
    final pic = page['page_pic'];
    final author = embedText(media['author_name']) ??
        embedText(user['screen_name']) ??
        embedText(statusUser['screen_name']);
    final title = embedText(media['live_title']) ??
        embedText(page['content1']) ??
        embedText(page['page_title']) ??
        embedText(page['title']) ??
        (author != null ? '$author的微博直播' : '微博直播');
    final liveStatus = integer(
      media['live_status'] ?? page['live_status'] ?? media['status'],
    );
    final cover = imageUrl(pic is String ? pic : asMap(pic)['url']) ??
        imageUrl(media['cover']) ??
        imageUrl(page['cover']);
    return PostLive(
      liveId: liveId,
      title: title,
      author: author,
      coverUrl: cover,
      pageUrl: resolvedPageUrl ?? 'https://weibo.com/l/wblive/p/show/$liveId',
      status: liveStatus,
      isLive: liveStatus == null ? null : liveStatus == 1,
    );
  }
}
