import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../l10n/app_localizations.dart';
import '../session/weibo_site.dart';
import 'feed_data.dart';

final _rateLimitMessage = RegExp(r'请求过于频繁|访问频次超过限制|too many requests|rate[_ -]?limit',
    caseSensitive: false);

const weiboVideoTitleSentinel = '微博视频';
const weiboLiveTitleSentinel = '微博直播';
const _weiboLiveAuthorSuffix = '的微博直播';

String localizeWeiboMediaTitle(
  String rawTitle,
  AppLocalizations strings, {
  String? author,
}) {
  final trimmed = rawTitle.trim();
  if (trimmed == weiboVideoTitleSentinel) {
    return strings.weiboVideoFallbackTitle;
  }
  if (trimmed == weiboLiveTitleSentinel) {
    return strings.weiboLiveFallbackTitle;
  }
  final cleanAuthor = author?.trim();
  if (cleanAuthor != null &&
      cleanAuthor.isNotEmpty &&
      (trimmed == '$cleanAuthor$_weiboLiveAuthorSuffix' ||
          trimmed == '$cleanAuthor $_weiboLiveAuthorSuffix')) {
    return strings.weiboLiveAuthorTitle(cleanAuthor);
  }
  if (trimmed.endsWith(_weiboLiveAuthorSuffix)) {
    final prefix = trimmed
        .substring(0, trimmed.length - _weiboLiveAuthorSuffix.length)
        .trim();
    if (prefix.isNotEmpty) {
      return strings.weiboLiveAuthorTitle(prefix);
    }
  }
  return rawTitle;
}

enum WeiboLiveState { live, replay, restricted, ended, unavailable }

class WeiboLiveRoom {
  const WeiboLiveRoom({
    required this.liveId,
    required this.state,
    this.title = weiboLiveTitleSentinel,
    this.author,
    this.coverUrl,
    this.pageUrl,
    this.message,
    this.streamUrl,
    this.streamCandidates = const [],
    this.width,
    this.height,
    this.watchLimit = 0,
    this.payLiveStatus = 0,
  });

  final String liveId;
  final WeiboLiveState state;
  final String title;
  final String? author;
  final String? coverUrl;
  final String? pageUrl;
  final String? message;
  final String? streamUrl;
  final List<String> streamCandidates;
  final int? width;
  final int? height;
  final int watchLimit;
  final int payLiveStatus;

  bool get canPlayNatively =>
      (streamUrl != null || streamCandidates.isNotEmpty) &&
      (state == WeiboLiveState.live || state == WeiboLiveState.replay);

  String localizedTitle(AppLocalizations strings) => localizeWeiboMediaTitle(
        title.trim().isNotEmpty
            ? title.trim()
            : (author != null && author!.trim().isNotEmpty
                ? '${author!.trim()}$_weiboLiveAuthorSuffix'
                : weiboLiveTitleSentinel),
        strings,
        author: author,
      );

  PostVideo toPostVideo() {
    final normalizedTitle = title.trim().isNotEmpty
        ? title.trim()
        : (author != null ? '$author的微博直播' : '微博直播');
    return PostVideo(
      title: normalizedTitle,
      pageUrl: pageUrl ?? 'https://weibo.com/l/wblive/p/show/$liveId',
      streamUrl: streamUrl ?? streamCandidates.firstOrNull,
      streamCandidates: streamCandidates,
      coverUrl: coverUrl,
      objectId: liveId,
      isLive: state == WeiboLiveState.live,
      liveId: liveId,
    );
  }
}

/// Resolves Weibo Live room metadata and native `.m3u8` / replay streams, and
/// expands `t.cn` short links safely to their destination URI.
class WeiboLiveApi {
  WeiboLiveApi({
    this.getDesktopJson,
    HttpClient Function()? clientFactory,
    bool? allowFlv,
  })  : _clientFactory =
            clientFactory ?? (() => HttpClient()..connectionTimeout = _timeout),
        _allowFlv = allowFlv ?? !Platform.isIOS;

  static const _timeout = Duration(seconds: 8);

  final Future<Map<String, dynamic>> Function(Uri)? getDesktopJson;
  final HttpClient Function() _clientFactory;
  final bool _allowFlv;

  Future<WeiboLiveRoom> fetchRoom(String liveId, {Uri? originalUri}) async {
    final trimmed = liveId.trim();
    final fallbackPageUrl =
        originalUri?.toString() ?? 'https://weibo.com/l/wblive/p/show/$trimmed';
    if (trimmed.isEmpty) {
      return WeiboLiveRoom(
        liveId: trimmed,
        state: WeiboLiveState.unavailable,
        pageUrl: fallbackPageUrl,
      );
    }

    final pcUri = Uri.https(
      'weibo.com',
      '/l/!/2/wblive/room/show_pc_live.json',
      {'live_id': trimmed},
    );
    final pcJson = await _fetchLiveJson(pcUri, referer: fallbackPageUrl);
    final parsedPc = pcJson == null
        ? null
        : _parsePcLive(trimmed, pcJson, fallbackPageUrl: fallbackPageUrl);
    if (parsedPc != null && parsedPc.canPlayNatively) {
      return parsedPc;
    }
    final anchorUri = Uri.https(
      'weibo.com',
      '/l/pc/anchor/live',
      {'live_id': trimmed},
    );
    final anchorJson =
        await _fetchLiveJson(anchorUri, referer: fallbackPageUrl);
    final parsedAnchor = anchorJson == null
        ? null
        : _parseAnchorLive(trimmed, anchorJson,
            fallbackPageUrl: fallbackPageUrl);
    if (parsedAnchor != null) {
      if (parsedPc == null) return parsedAnchor;
      final pcRank = _roomRank(parsedPc);
      final anchorRank = _roomRank(parsedAnchor);
      if (anchorRank > pcRank ||
          (anchorRank == pcRank &&
              parsedPc.message == null &&
              parsedAnchor.message != null)) {
        return parsedAnchor;
      }
    }

    return parsedPc ??
        WeiboLiveRoom(
          liveId: trimmed,
          state: WeiboLiveState.unavailable,
          pageUrl: fallbackPageUrl,
        );
  }

  static int _roomRank(WeiboLiveRoom room) => switch (room.state) {
        _ when room.canPlayNatively => 3,
        WeiboLiveState.restricted => 2,
        WeiboLiveState.ended => 1,
        _ => 0,
      };

  static const _limitCodes = {418, 429, 432};
  static const _limited = FeedException('Rate limited', rateLimited: true);

  static Map<String, dynamic> _checkedRoom(Map<String, dynamic> json) {
    final code = integer(json['error_code'] ?? json['errno'] ?? json['code']);
    if (_limitCodes.contains(code) ||
        code == 10023 ||
        json['rate_limited'] == true ||
        json['rateLimited'] == true ||
        _rateLimitMessage
            .hasMatch(
                '${json['msg'] ?? json['message'] ?? json['error'] ?? json['error_msg']}')) {
      throw _limited;
    }
    return json;
  }

  Future<Map<String, dynamic>?> _fetchLiveJson(
    Uri uri, {
    required String referer,
  }) async {
    if (getDesktopJson case final readDesktop?) {
      try {
        final json = await readDesktop(uri).timeout(_timeout);
        if (json.isNotEmpty) return _checkedRoom(json);
      } on FeedException catch (error) {
        if (error.rateLimited) rethrow;
      } catch (_) {
        // Fall back to direct unauthenticated fetch for public live rooms.
      }
    }
    final client = _clientFactory();
    try {
      final request = await client.getUrl(uri).timeout(_timeout);
      request.followRedirects = false;
      request.headers
          .set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
      request.headers
          .set(HttpHeaders.userAgentHeader, WeiboSite.desktopUserAgent);
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      request.headers.set('Referer', referer);
      request.headers.set('X-Requested-With', 'XMLHttpRequest');
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        await response.listen((_) {}).cancel();
        if (_limitCodes.contains(response.statusCode)) throw _limited;
        return null;
      }
      final body = await utf8.decodeStream(response).timeout(_timeout);
      final decoded = jsonDecode(body);
      return decoded is Map
          ? _checkedRoom(Map<String, dynamic>.from(decoded))
          : null;
    } on FeedException {
      rethrow;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  WeiboLiveRoom? _parsePcLive(
    String liveId,
    Map<String, dynamic> json, {
    required String fallbackPageUrl,
  }) {
    final data = asMap(json['data']);
    if (data.isEmpty) return _parseRoomError(liveId, json, fallbackPageUrl);
    final serverMsg =
        _cleanText(data['msg'] ?? data['error_msg'] ?? data['notice']) ??
            _cleanText(json['msg']);
    final status = integer(data['status']);
    final user = asMap(data['user']);
    final author = _cleanText(user['screenName'] ?? user['screen_name']);
    final title =
        _cleanText(data['title']) ?? (author != null ? '$author的微博直播' : '微博直播');
    final cover = imageUrl(data['cover']);
    final width = integer(data['width']);
    final height = integer(data['height']);
    final watchLimit = integer(data['watch_limit']) ?? 0;
    final payLiveStatus = integer(data['pay_live_status']) ?? 0;

    final streamInfo = asMap(data['stream_info']);
    final pull = asMap(streamInfo['pull']);
    final liveCandidates = _collectStreamCandidates([
      data['live_origin_hls_url'],
      data['live_hls_url'],
      pull['live_origin_hls_url'],
      pull['live_hls_url'],
      if (_allowFlv) ...[
        data['live_origin_flv_url'],
        data['live_flv_url'],
        pull['live_origin_flv_url'],
        pull['live_flv_url'],
      ],
    ], allowFlv: _allowFlv);
    final replayCandidates = _collectStreamCandidates([
      data['replay_origin_url'],
      data['replay_hd_url'],
      data['replay_url'],
    ], allowFlv: _allowFlv);

    return _buildRoom(
      liveId: liveId,
      status: status,
      title: title,
      author: author,
      coverUrl: cover,
      pageUrl: fallbackPageUrl,
      message: serverMsg,
      liveCandidates: liveCandidates,
      replayCandidates: replayCandidates,
      width: width,
      height: height,
      watchLimit: watchLimit,
      payLiveStatus: payLiveStatus,
    );
  }

  WeiboLiveRoom? _parseAnchorLive(
    String liveId,
    Map<String, dynamic> json, {
    required String fallbackPageUrl,
  }) {
    final data = asMap(json['data']);
    final item = asMap(data['item']);
    if (item.isEmpty) return _parseRoomError(liveId, json, fallbackPageUrl);
    final serverMsg =
        _cleanText(item['msg'] ?? item['error_msg'] ?? item['notice']) ??
            _cleanText(json['msg']);
    final userInfo = asMap(data['user_info']);
    final status = integer(item['status']);
    final author = _cleanText(
        userInfo['screen_name'] ?? userInfo['screenName'] ?? item['author']);
    final title = _cleanText(item['desc'] ?? item['title']) ??
        (author != null ? '$author的微博直播' : '微博直播');
    final cover = imageUrl(item['cover']);
    final watchLimitInfo = asMap(item['watch_limit_info']);
    final watchLimit =
        integer(watchLimitInfo['watch_limit'] ?? item['watch_limit']) ?? 0;
    final payLiveStatus =
        integer(watchLimitInfo['pay_live_status'] ?? item['pay_live_status']) ??
            0;
    final pull = asMap(asMap(item['stream_info'])['pull']);
    final liveCandidates = _collectStreamCandidates([
      pull['live_origin_hls_url'],
      pull['live_hls_url'],
      item['live_origin_hls_url'],
      item['live_hls_url'],
      if (_allowFlv) ...[
        pull['live_origin_flv_url'],
        pull['live_flv_url'],
        item['live_origin_flv_url'],
        item['live_flv_url'],
      ],
    ], allowFlv: _allowFlv);
    final replayCandidates = _collectStreamCandidates([
      item['replay_origin_url'],
      item['replay_hd_url'],
      item['replay_url'],
    ], allowFlv: _allowFlv);

    return _buildRoom(
      liveId: liveId,
      status: status,
      title: title,
      author: author,
      coverUrl: cover,
      pageUrl: fallbackPageUrl,
      message: serverMsg,
      liveCandidates: liveCandidates,
      replayCandidates: replayCandidates,
      width: integer(item['width']),
      height: integer(item['height']),
      watchLimit: watchLimit,
      payLiveStatus: payLiveStatus,
    );
  }

  static bool _looksLikeEndedMessage(String? message) {
    final text = message?.toLowerCase();
    return text != null &&
        const ['结束', '回放', 'ended', 'expired'].any(text.contains);
  }

  static WeiboLiveRoom? _parseRoomError(
    String liveId,
    Map<String, dynamic> json,
    String fallbackPageUrl,
  ) {
    final message = _cleanText(
      json['msg'] ?? json['message'] ?? json['error_msg'] ?? json['error'],
    );
    final ok = integer(json['ok']);
    final errorCode = integer(json['error_code'] ?? json['errno']);
    if (message == null && ok != 0 && (errorCode == null || errorCode == 0)) {
      return null;
    }
    return WeiboLiveRoom(
      liveId: liveId,
      state: _looksLikeEndedMessage(message)
          ? WeiboLiveState.ended
          : WeiboLiveState.unavailable,
      message: message,
      pageUrl: fallbackPageUrl,
    );
  }

  static List<String> _collectStreamCandidates(
    Iterable<Object?> rawUrls, {
    required bool allowFlv,
  }) {
    final candidates = <String>[];
    final seen = <String>{};
    for (final raw in rawUrls) {
      final url = mediaUrl(raw);
      if (url == null) continue;
      if (!allowFlv && isFlvUrl(url)) continue;
      final uri = Uri.tryParse(url);
      if (uri != null &&
          const {
            'weibo.com',
            'www.weibo.com',
            'm.weibo.cn',
            'live.weibo.com',
            'zhibo.weibo.com',
          }.contains(uri.host) &&
          (weiboLiveIdFromUri(uri) != null ||
              uri.path.startsWith('/l/wblive') ||
              uri.path.toLowerCase().endsWith('.html'))) {
        continue;
      }
      if (seen.add(url)) candidates.add(url);
    }
    return List.unmodifiable(candidates);
  }

  WeiboLiveRoom _buildRoom({
    required String liveId,
    required int? status,
    required String title,
    required String? author,
    required String? coverUrl,
    required String pageUrl,
    required String? message,
    required List<String> liveCandidates,
    required List<String> replayCandidates,
    required int? width,
    required int? height,
    required int watchLimit,
    required int payLiveStatus,
  }) {
    final hasLive = liveCandidates.isNotEmpty;
    final hasReplay = replayCandidates.isNotEmpty;
    final isLive = status == 1 && hasLive;
    final isReplay = (status == 3 || status == 2) && hasReplay;
    final merged = <String>[];
    final seen = <String>{};
    void addAll(List<String> list) {
      for (final url in list) {
        if (seen.add(url)) merged.add(url);
      }
    }

    if (isLive) {
      addAll(liveCandidates);
    } else if (isReplay) {
      addAll(replayCandidates);
    } else {
      addAll(liveCandidates);
      addAll(replayCandidates);
    }
    final stream = merged.firstOrNull;
    final WeiboLiveState state;
    if (watchLimit != 0 && payLiveStatus != 1 && stream == null) {
      state = WeiboLiveState.restricted;
    } else if (isLive || (status == null && hasLive)) {
      state = WeiboLiveState.live;
    } else if (isReplay || hasReplay) {
      state = WeiboLiveState.replay;
    } else if (watchLimit != 0) {
      state = WeiboLiveState.restricted;
    } else if (stream == null &&
        watchLimit == 0 &&
        (status != null || _looksLikeEndedMessage(message))) {
      state = WeiboLiveState.ended;
    } else {
      state = WeiboLiveState.unavailable;
    }
    return WeiboLiveRoom(
      liveId: liveId,
      state: state,
      title: title,
      author: author,
      coverUrl: coverUrl,
      pageUrl: pageUrl,
      message: message,
      streamUrl: stream,
      streamCandidates: List.unmodifiable(merged),
      width: width,
      height: height,
      watchLimit: watchLimit,
      payLiveStatus: payLiveStatus,
    );
  }

  static bool _isShortOrSinaurlUri(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host == 't.cn') return true;
    return const {'weibo.cn', 'm.weibo.cn', 'weibo.com', 'www.weibo.com'}
            .contains(host) &&
        uri.path.toLowerCase().startsWith('/sinaurl');
  }

  /// Resolves a `t.cn` or `/sinaurl` short URL (max 5 redirect hops) without
  /// executing HTML/JS.
  Future<Uri?> resolveShortLinkRedirect(Uri uri) async {
    if (!_isShortOrSinaurlUri(uri)) return uri;
    final client = _clientFactory();
    try {
      var current = uri.replace(scheme: 'https');
      final seen = <Uri>{};
      for (var hop = 0; hop < 5; hop++) {
        if (!seen.add(current)) return null;
        final request = await client.getUrl(current).timeout(_timeout);
        request.followRedirects = false;
        request.headers
            .set(HttpHeaders.userAgentHeader, WeiboSite.mobileUserAgent);
        request.headers
            .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
        request.headers.set(HttpHeaders.refererHeader, 'https://m.weibo.cn/');
        final response = await request.close().timeout(_timeout);
        const redirects = {301, 302, 303, 307, 308};
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.listen((_) {}).cancel();
        if (!redirects.contains(response.statusCode) || location == null) {
          return _isShortOrSinaurlUri(current) ? null : current;
        }
        final resolvedNext = current.resolve(location);
        if (webUrl(resolvedNext.toString()) == null ||
            _isBlockedHost(resolvedNext.host)) {
          return null;
        }
        final unwrapped = unwrapWeiboInlineRedirectUrl(resolvedNext.toString());
        final next = unwrapped != null
            ? (Uri.tryParse(unwrapped) ?? resolvedNext)
            : resolvedNext;
        current = next.scheme == 'http' ? next.replace(scheme: 'https') : next;
        if (!_isShortOrSinaurlUri(current)) {
          return current;
        }
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static bool _isBlockedHost(String host) {
    final lower = host.toLowerCase();
    return lower == 'localhost' ||
        lower == '127.0.0.1' ||
        lower == '::1' ||
        lower == '0.0.0.0' ||
        lower.endsWith('.local');
  }

  static String? _cleanText(Object? value) {
    if (value is! String) return null;
    final text = plainText(value).trim();
    return text.isEmpty ? null : text;
  }
}
