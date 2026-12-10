import '../performance/background_work.dart';
import '../l10n/copy.dart';

import 'dart:async';
import 'dart:collection' show Queue;
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import '../detail/original_post_draft.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import 'web_session.dart';
import 'weibo_site.dart';

const _favoriteTagFormPaths = {
  '/ajax/favorites/tags/update',
  '/ajax/favorites/tags/update_batch',
  '/ajax/favorites/tags/destroy_batch',
};

bool isWeiboApiUri(Uri uri, {WeiboSite site = WeiboSite.mobile}) =>
    uri.scheme == 'https' &&
    uri.host == site.host &&
    uri.port == 443 &&
    uri.userInfo.isEmpty &&
    (site == WeiboSite.mobile
        ? (uri.path.startsWith('/api/') ||
            const {
              '/feed/friends',
              '/feed/group',
              '/feed/circle',
              '/feed/private',
              '/statuses/show',
              '/comments/hotflow',
              '/comments/hotFlowChild',
              '/statuses/extend',
              '/message/cmt',
              '/message/msglist',
              '/message/notelist',
              '/message/myCmt',
              '/message/attitude',
              '/message/mentionsAt',
              '/message/mentionsCmt',
            }.contains(uri.path))
        : const {
            '/ajax/feed/friendstimeline',
            '/ajax/feed/groupstimeline',
            '/ajax/feed/allGroups',
            '/ajax/feed/unreadfriendstimeline',
            '/ajax/statuses/config',
            '/ajax/statuses/search',
            '/ajax/profile/searchblog',
            '/ajax/statuses/searchProfile',
            '/ajax/side/hotSearch',
            '/ajax/side/search',
            '/ajax/statuses/entertainment',
            '/ajax/statuses/social',
            '/ajax/statuses/technology',
            '/ajax/statuses/life',
            '/ajax/statuses/sport',
            '/ajax/statuses/acg',
            '/ajax/statuses/checkCanEdit',
            '/ajax/statuses/show',
            '/ajax/favorites/all_fav',
            '/ajax/favorites/tags',
            '/ajax/statuses/likelist',
            '/ajax/message/cmt',
            '/ajax/message/myCmt',
            '/ajax/message/attitudes',
            '/ajax/profile/info',
            '/ajax/profile/detail',
            '/ajax/profile/getGroupMembers',
            '/ajax/profile/getGroups',
            '/ajax/setting/getFilteredUsers',
            '/ajax/setting/getFilteredWords',
            '/ajax/setting/getFilteredStatus',
            '/ajax/setting/getFilteredAssistant',
            '/ajax/setting/getSettings',
            '/ajax/setting/getPrivacy',
            '/ajax/setting/getWatermark',
            '/ajax/setting/getBasicInfo',
            '/ajax/setting/checkNickNameVaild',
            '/ajax/profile/topicContent',
            '/ajax/profile/featuredetail',
            '/ajax/profile/myhot',
            '/ajax/profile/getAudioList',
            '/ajax/profile/getImageWall',
            '/ajax/profile/getAlbumDetail',
            '/ajax/profile/getSuperTopicInfo',
            '/ajax/profile/getWaterFallContent',
            '/ajax/profile/getVideoTab',
            '/ajax/profile/getLikeList',
            '/ajax/profile/getCollectionList',
            '/ajax/profile/getprofilevideolist',
            '/ajax/profile/gettinyvideo',
            '/ajax/statuses/mymblog',
            '/ajax/profile/followContent',
            '/ajax/friendships/friends',
            '/ajax/statuses/buildComments',
            '/ajax/statuses/mentions',
            '/ajax/comments/mentions',
            '/ajax/stopic/cates',
            '/ajax/stopic/list',
            '/ajax_proxy/chaohua/page',
            '/ajax_proxy/chaohua/page/extend',
            '/ajax_proxy/chaohua/pcmain/objs',
            '/ajax/config/get_config',
            '/l/!/2/wblive/room/show_pc_live.json',
            '/l/pc/anchor/live',
          }.contains(uri.path));

DiagnosticTarget? _diagnosticTarget(String path) => switch (path) {
      '/api/config' || '/ajax/statuses/config' => DiagnosticTarget.identity,
      '/api/config/list' ||
      '/ajax/config/get_config' =>
        DiagnosticTarget.channels,
      '/api/feed/trendtop' => DiagnosticTarget.hot,
      '/api/container/getIndex' => DiagnosticTarget.container,
      '/feed/friends' ||
      '/ajax/feed/unreadfriendstimeline' =>
        DiagnosticTarget.following,
      '/ajax/feed/friendstimeline' => DiagnosticTarget.latest,
      '/message/cmt' ||
      '/ajax/message/cmt' =>
        DiagnosticTarget.receivedComments,
      '/message/myCmt' ||
      '/ajax/message/myCmt' =>
        DiagnosticTarget.sentComments,
      '/message/mentionsAt' ||
      '/ajax/statuses/mentions' =>
        DiagnosticTarget.mentionedPosts,
      '/message/mentionsCmt' ||
      '/ajax/comments/mentions' =>
        DiagnosticTarget.mentionedComments,
      '/message/attitude' ||
      '/ajax/message/attitudes' =>
        DiagnosticTarget.likes,
      _ => null,
    };

class _SessionTransportCoordinator {
  static const maxConcurrent = 2;
  static const identityCacheTtl = Duration(minutes: 5);
  static const rateLimitDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
  ];
  static const foregroundMinSpacing = Duration(milliseconds: 50);
  static const backgroundMinSpacing = Duration(milliseconds: 150);

  int _active = 0;
  final _foregroundWaiters = Queue<Completer<void>>();
  final _backgroundWaiters = Queue<Completer<void>>();
  DateTime? _cooldownUntil;
  DateTime? _lastRequestAt;
  int _consecutiveRateLimits = 0;
  final _inFlight = <(int, String), Future<Map<String, dynamic>>>{};
  final _identityCache =
      <String, ({int generation, DateTime expiresAt, Map<String, dynamic> payload})>{};

  bool get isRateLimited =>
      _cooldownUntil != null && DateTime.now().isBefore(_cooldownUntil!);

  Future<void> acquire({bool background = false}) async {
    if (_active < maxConcurrent) {
      _active++;
      return;
    }
    final waiter = Completer<void>();
    (background ? _backgroundWaiters : _foregroundWaiters).addLast(waiter);
    await waiter.future;
  }

  void release() {
    if (_foregroundWaiters.isNotEmpty) {
      _foregroundWaiters.removeFirst().complete();
      return;
    }
    if (_backgroundWaiters.isNotEmpty) {
      _backgroundWaiters.removeFirst().complete();
      return;
    }
    if (_active > 0) _active--;
  }

  void noteRateLimit([Duration? override]) {
    _consecutiveRateLimits++;
    final delay = override ??
        rateLimitDelays[(_consecutiveRateLimits - 1).clamp(0, rateLimitDelays.length - 1)];
    final target = DateTime.now().add(delay);
    if (_cooldownUntil == null || target.isAfter(_cooldownUntil!)) {
      _cooldownUntil = target;
    }
  }

  void noteSuccess() {
    _consecutiveRateLimits = 0;
  }

  Future<void> waitForCooldown({bool background = false}) async {
    if (background && isRateLimited) {
      throw const FeedException(
        Copy.networkRequestFailedTryAgainOrCheck,
        rateLimited: true,
      );
    }
    final until = _cooldownUntil;
    if (until != null) {
      final remaining = until.difference(DateTime.now());
      if (remaining > Duration.zero) {
        await Future<void>.delayed(remaining);
      }
    }
  }

  Future<void> pace({bool background = false}) async {
    if (!useBackgroundWork) return;
    final spacing = background ? backgroundMinSpacing : foregroundMinSpacing;
    if (_lastRequestAt != null) {
      final elapsed = DateTime.now().difference(_lastRequestAt!);
      if (elapsed < spacing) {
        await Future<void>.delayed(spacing - elapsed);
      }
    }
    _lastRequestAt = DateTime.now();
  }

  void invalidateIdentityCache([String? key]) {
    if (key == null) {
      _identityCache.clear();
    } else {
      _identityCache.remove(key);
    }
  }

  static String? identityCacheKey(WeiboSite site, Uri uri) {
    if (site == WeiboSite.desktop &&
        uri.path == '/ajax/statuses/config' &&
        uri.queryParameters['type'] == 'uid') {
      return 'desktop:uid';
    }
    if (site == WeiboSite.mobile &&
        uri.path == '/api/config' &&
        !uri.hasQuery) {
      return 'mobile:config';
    }
    return null;
  }

  Map<String, dynamic>? readIdentity(String key, int generation) {
    final entry = _identityCache[key];
    if (entry == null) return null;
    if (entry.generation != generation || !DateTime.now().isBefore(entry.expiresAt)) {
      _identityCache.remove(key);
      return null;
    }
    return _cloneJsonMap(entry.payload);
  }

  void writeIdentity(
    String key,
    WeiboSite site,
    int generation,
    Map<String, dynamic> json,
  ) {
    if (json['ok'] != 1 && json['ok'] != true) return;
    final valid = switch (site) {
      WeiboSite.mobile => weiboFlag(asMap(json['data'])['login']) == true &&
          RegExp(r'^[1-9]\d*$')
              .hasMatch('${asMap(json['data'])['uid'] ?? ''}'),
      WeiboSite.desktop =>
        RegExp(r'^[1-9]\d*$').hasMatch('${json['data'] ?? ''}'),
    };
    if (!valid) return;
    _identityCache[key] = (
      generation: generation,
      expiresAt: DateTime.now().add(identityCacheTtl),
      payload: _cloneJsonMap(json),
    );
  }
}

Object? _cloneJson(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        '${entry.key}': _cloneJson(entry.value),
    };
  }
  if (value is List) {
    return <dynamic>[for (final item in value) _cloneJson(item)];
  }
  return value;
}

Map<String, dynamic> _cloneJsonMap(Map<String, dynamic> json) =>
    Map<String, dynamic>.from(_cloneJson(json) as Map);

class WeiboTransport {
  WeiboTransport(this.session, {this.diagnostics});

  static final _coordinators = Expando<_SessionTransportCoordinator>();

  _SessionTransportCoordinator get _coordinator =>
      _coordinators[session] ??= _SessionTransportCoordinator();

  final DiagnosticLog? diagnostics;

  final WebSession session;
  int? lastStatusCode;
  bool get isRateLimited => _coordinator.isRateLimited;
  static const _timeout = Duration(seconds: 20);
  final _client = HttpClient()..connectionTimeout = _timeout;

  void _checkGeneration(int generation) {
    if (session.generation != generation) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
  }

  Future<HttpClientRequest> _openRequest(
      Future<HttpClientRequest> opening, int generation) async {
    final request = await opening.timeout(_timeout, onTimeout: () {
      // A connection can finish opening after its caller has stopped waiting.
      unawaited(opening.then<void>((lateRequest) => lateRequest.abort(),
          onError: (Object _, StackTrace __) {}));
      throw TimeoutException('Opening Weibo request', _timeout);
    });
    if (session.generation != generation) request.abort();
    _checkGeneration(generation);
    request.followRedirects = false;
    return request;
  }

  Future<HttpClientResponse> _closeRequest(HttpClientRequest request) async {
    try {
      return await request.close().timeout(_timeout);
    } catch (_) {
      request.abort();
      rethrow;
    }
  }

  static bool _isRedirect(int status) => status >= 300 && status < 400;

  void _discardResponse(HttpClientResponse response) {
    unawaited(response
        .listen(null)
        .cancel()
        .then<void>((_) {}, onError: (Object _) {}));
  }

  Future<String?> _readBody(HttpClientResponse response, {int? limit}) async {
    final stream = StreamIterator<List<int>>(response);
    final bytes = BytesBuilder(copy: false);
    try {
      return await (() async {
        while (await stream.moveNext()) {
          final chunk = stream.current;
          if (limit != null && bytes.length + chunk.length > limit) return null;
          bytes.add(chunk);
        }
        return utf8.decode(bytes.takeBytes(), allowMalformed: limit != null);
      })()
          .timeout(_timeout);
    } finally {
      // Cancellation starts immediately. Its cleanup must not hold the caller
      // past the response deadline or replace the original network error.
      unawaited(stream.cancel().then<void>((_) {}, onError: (Object _) {}));
    }
  }

  Future<Map<String, dynamic>> getJson(
    Uri uri, {
    bool restoreSession = true,
    bool backgroundDecode = false,
    bool bypassCache = false,
    bool background = false,
  }) async {
    if (!isWeiboApiUri(uri, site: session.site)) {
      throw const FeedException(Copy.thisAddressIsOutsideTheCurrentWeibo);
    }
    lastStatusCode = null;
    final generation = session.generation;
    final coordinator = _coordinator;
    final identityKey =
        _SessionTransportCoordinator.identityCacheKey(session.site, uri);
    if (bypassCache) {
      if (identityKey != null) coordinator.invalidateIdentityCache(identityKey);
      if (background && coordinator.isRateLimited) {
        throw const FeedException(
          Copy.networkRequestFailedTryAgainOrCheck,
          rateLimited: true,
        );
      }
      return _executeGetJson(
        uri,
        generation: generation,
        coordinator: coordinator,
        identityKey: identityKey,
        restoreSession: restoreSession,
        backgroundDecode: backgroundDecode,
        bypassCache: true,
        background: background,
      );
    }
    if (identityKey != null) {
      final cached = coordinator.readIdentity(identityKey, generation);
      if (cached != null) {
        lastStatusCode = 200;
        return cached;
      }
    }
    if (background && coordinator.isRateLimited) {
      throw const FeedException(
        Copy.networkRequestFailedTryAgainOrCheck,
        rateLimited: true,
      );
    }
    final flightKey = (generation, identityKey ?? uri.toString());
    final existing = coordinator._inFlight[flightKey];
    if (existing != null) {
      final shared = await existing;
      _checkGeneration(generation);
      return _cloneJsonMap(shared);
    }
    late final Future<Map<String, dynamic>> request;
    request = _executeGetJson(
      uri,
      generation: generation,
      coordinator: coordinator,
      identityKey: identityKey,
      restoreSession: restoreSession,
      backgroundDecode: backgroundDecode,
      background: background,
    ).whenComplete(() {
      if (identical(coordinator._inFlight[flightKey], request)) {
        coordinator._inFlight.remove(flightKey);
      }
    });
    coordinator._inFlight[flightKey] = request;
    final result = await request;
    _checkGeneration(generation);
    return _cloneJsonMap(result);
  }

  Future<Map<String, dynamic>> _executeGetJson(
    Uri uri, {
    required int generation,
    required _SessionTransportCoordinator coordinator,
    required String? identityKey,
    required bool restoreSession,
    required bool backgroundDecode,
    bool bypassCache = false,
    bool background = false,
  }) async {
    int? http;
    var decoding = false;
    int? requestGeneration;
    HttpClientRequest? configuring;
    var acquired = false;
    var notedRateLimit = false;
    void recordRateLimit() {
      if (!notedRateLimit) {
        notedRateLimit = true;
        coordinator.noteRateLimit();
      }
    }

    final target = _diagnosticTarget(uri.path);
    final span = target == null
        ? null
        : diagnostics?.begin(
            DiagnosticEvent.http,
            target: target,
            source: session.site == WeiboSite.mobile
                ? DiagnosticSource.mobile
                : DiagnosticSource.desktop,
          );
    try {
      if (restoreSession && (!session.isReadyForRequests || bypassCache)) {
        await session.restore();
      }
      _checkGeneration(generation);
      if (session.restoreFailed)
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      await coordinator.waitForCooldown(background: background);
      _checkGeneration(generation);
      await coordinator.acquire(background: background);
      acquired = true;
      await coordinator.pace(background: background);
      _checkGeneration(generation);
      final snapshot = session.snapshot;
      requestGeneration = snapshot.generation;
      final request =
          configuring = await _openRequest(_client.getUrl(uri), generation);
      request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
      request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
      request.headers
          .set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      request.headers.set('Referer', session.site.origin);
      request.headers.set('X-Requested-With', 'XMLHttpRequest');
      if (session.site == WeiboSite.mobile) {
        request.headers.set('MWeibo-Pwa', '1');
      }
      if (snapshot.xsrfToken != null)
        request.headers.set('X-XSRF-TOKEN', snapshot.xsrfToken!);
      configuring = null;
      final response = await _closeRequest(request);
      http = response.statusCode;
      lastStatusCode = http;
      if (const {403, 418, 429, 432}.contains(http)) {
        recordRateLimit();
      }
      if (http == 401) {
        coordinator.invalidateIdentityCache();
      }
      if (session.generation != generation || _isRedirect(http)) {
        _discardResponse(response);
        _checkGeneration(generation);
        return decodeWeiboJson(http, '');
      }
      final body = (await _readBody(response))!;
      _checkGeneration(generation);
      await session.acceptResponseCookies(
          response.cookies, snapshot.generation);
      _checkGeneration(generation);
      decoding = true;
      final json = backgroundDecode && body.length >= largeJsonThreshold
          ? await decodeInBackground((http, body), _decodeResponse, large: true)
          : decodeWeiboJson(http, body);
      _checkGeneration(generation);
      final ok = json['ok'];
      if (ok == -100 || ok == '-100') {
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(snapshot.generation);
      } else {
        if (ok == 1 || ok == true) coordinator.noteSuccess();
        if (identityKey != null) {
          coordinator.writeIdentity(
              identityKey, session.site, generation, json);
        }
      }
      final code = DiagnosticLog.numericCode(json['error_code']) ??
          DiagnosticLog.numericCode(ok);
      final outcome = switch (ok) {
        -100 || '-100' => DiagnosticOutcome.needsSession,
        null || true || 1 => DiagnosticOutcome.succeeded,
        _ => DiagnosticOutcome.failed,
      };
      span?.finish(outcome, http: http, code: code);
      return json;
    } on FeedException catch (error) {
      if ((decoding && http == 200) || error.rateLimited) {
        recordRateLimit();
      }
      if (http == 401 && requestGeneration != null) {
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(requestGeneration);
      }
      span?.finish(
        error.needsSession
            ? DiagnosticOutcome.needsSession
            : decoding && http == 200
                ? DiagnosticOutcome.invalidResponse
                : DiagnosticOutcome.failed,
        http: http,
      );
      rethrow;
    } on TimeoutException {
      span?.finish(DiagnosticOutcome.timedOut, http: http);
      throw const FeedException(Copy.requestTimedOutCheckYourConnectionAnd);
    } on SocketException {
      span?.finish(DiagnosticOutcome.failed, http: http);
      throw const FeedException(Copy.unableToConnectToWeiboCheckYour);
    } catch (_) {
      span?.finish(DiagnosticOutcome.failed, http: http);
      throw const FeedException(Copy.networkRequestFailedTryAgainOrCheck);
    } finally {
      configuring?.abort();
      if (acquired) coordinator.release();
    }
  }

  Future<String> getSearchHtml(Uri uri) async {
    if (session.site != WeiboSite.desktop ||
        uri.scheme != 'https' ||
        uri.host != 's.weibo.com' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        !const {'/weibo', '/realtime', '/video', '/pic', '/topic'}
            .contains(uri.path)) {
      throw const FeedException(Copy.thisAddressIsOutsideTheCurrentWeibo);
    }
    final generation = session.generation;
    final coordinator = _coordinator;
    var acquired = false;
    final target = uri.removeFragment();
    try {
      if (!session.isReadyForRequests) await session.restore();
      _checkGeneration(generation);
      if (session.restoreFailed) {
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      }
      await coordinator.waitForCooldown();
      _checkGeneration(generation);
      await coordinator.acquire();
      acquired = true;
      await coordinator.pace();
      _checkGeneration(generation);
      final snapshot = session.snapshot;
      final request = await _openRequest(_client.getUrl(target), generation);
      request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        snapshot.userAgent.isNotEmpty
            ? snapshot.userAgent
            : WeiboSite.desktopUserAgent,
      );
      request.headers.set(HttpHeaders.acceptHeader,
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8');
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      request.headers.set(HttpHeaders.refererHeader, 'https://s.weibo.com/');
      final response = await _closeRequest(request);
      final status = response.statusCode;
      if (const {403, 418, 429, 432}.contains(status)) {
        coordinator.noteRateLimit();
      }
      if (session.generation != generation || status != 200) {
        _discardResponse(response);
        _checkGeneration(generation);
        final location = _isRedirect(status)
            ? Uri.tryParse(
                response.headers.value(HttpHeaders.locationHeader) ?? '')
            : null;
        if (status == 401 ||
            status == 403 ||
            (location != null &&
                target.resolveUri(location).host == 'passport.weibo.com')) {
          throw FeedException(Copy.logInToContinue,
              needsSession: true, rateLimited: status == 403);
        }
        if (const {418, 429, 432}.contains(status)) {
          throw const FeedException(Copy.searchFailedCheckYourConnectionAndTry,
              rateLimited: true);
        }
        throw const FeedException(Copy.searchFailedCheckYourConnectionAndTry);
      }
      final body = await _readBody(response, limit: 4 * 1024 * 1024);
      _checkGeneration(generation);
      if (body == null || body.isEmpty) {
        throw const FeedException(Copy.unableToReadSearchResultsTryAgain);
      }
      coordinator.noteSuccess();
      return body;
    } on FeedException {
      rethrow;
    } on TimeoutException {
      throw const FeedException(Copy.requestTimedOutCheckYourConnectionAnd);
    } catch (_) {
      throw const FeedException(Copy.searchFailedCheckYourConnectionAndTry);
    } finally {
      if (acquired) coordinator.release();
    }
  }

  /// Read only the official article document, without forwarding credentials
  /// to a redirected host or updating the saved API session.
  Future<String?> getArticleHtml(Uri uri) async {
    final id = articleIdFromUrl(uri);
    if (id == null || session.site != WeiboSite.desktop) return null;
    final generation = session.generation;
    if (!session.isReadyForRequests) {
      if (!await session.restore() ||
          session.generation != generation ||
          session.restoreFailed) return null;
    } else if (session.generation != generation || session.restoreFailed) {
      return null;
    }
    final snapshot = session.snapshot;
    final coordinator = _coordinator;
    var acquired = false;
    try {
      await coordinator.waitForCooldown();
      if (session.generation != generation) return null;
      await coordinator.acquire();
      acquired = true;
      await coordinator.pace();
      var target = uri.removeFragment();
      for (var redirects = 0; redirects <= 2; redirects++) {
        if (session.generation != generation) return null;
        final request = await _openRequest(_client.getUrl(target), generation);
        request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
        request.headers.set(HttpHeaders.acceptHeader,
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8');
        request.headers
            .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
        if (target.host == session.site.host &&
            snapshot.cookieHeader.isNotEmpty) {
          request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
        }
        final response = await _closeRequest(request);
        if (const {403, 418, 429, 432}.contains(response.statusCode)) {
          coordinator.noteRateLimit();
        }
        if (session.generation != generation) {
          _discardResponse(response);
          return null;
        }
        if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          _discardResponse(response);
          if (location == null || redirects == 2) return null;
          final next = target.resolve(location);
          if (articleIdFromUrl(next) != id) return null;
          target = next;
          continue;
        }
        if (response.statusCode != 200 ||
            response.headers.contentType?.mimeType != 'text/html') {
          _discardResponse(response);
          return null;
        }
        final body = await _readBody(response, limit: 4 * 1024 * 1024);
        if (session.generation == generation && body != null) {
          coordinator.noteSuccess();
        }
        return session.generation == generation ? body : null;
      }
      return null;
    } finally {
      if (acquired) coordinator.release();
    }
  }

  Future<Map<String, dynamic>> uploadPostPhoto(File photo, String token) {
    if (token.isEmpty || token.contains(RegExp(r'[\r\n]'))) {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    return _post(
        Uri.https('m.weibo.cn', '/api/statuses/uploadPic'),
        {
          'st': token,
        },
        photo: photo);
  }

  Future<Map<String, dynamic>> uploadChatPhoto(
    File photo,
    String token,
    String target, {
    required bool group,
  }) {
    if (token.isEmpty ||
        token.contains(RegExp(r'[\r\n]')) ||
        !RegExp(r'^[1-9]\d*$').hasMatch(target)) {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    return _post(
        Uri.https('m.weibo.cn', '/api/chat/upload'),
        {
          group ? 'tochatid' : 'tuid': target,
          'st': token,
        },
        photo: photo);
  }

  Future<Map<String, dynamic>> postForm(
    Uri uri,
    Map<String, String> fields, {
    void Function()? beforeSend,
  }) =>
      _post(uri, fields, beforeSend: beforeSend);

  Future<Map<String, dynamic>> postJson(
    Uri uri,
    Map<String, dynamic> fields, {
    void Function()? beforeSend,
  }) {
    if (session.site != WeiboSite.desktop ||
        !const {
          '/ajax/message/remind',
          '/ajax/setting/updateBlockWords',
          '/ajax/setting/updateProfileBasic',
          '/ajax/setting/updateProfileExtend',
          '/ajax/setting/updateNickNameVaild',
          '/ajax/feed/throwbatch',
          '/ajax/feed/menuback',
          '/ajax/statuses/negativesUpdate',
        }.contains(uri.path)) {
      throw const FeedException(Copy.thisAddressIsOutsideTheCurrentWeibo);
    }
    return _post(uri, const {}, jsonFields: fields, beforeSend: beforeSend);
  }

  Future<Map<String, dynamic>> _post(
    Uri uri,
    Map<String, String> fields, {
    File? photo,
    Map<String, dynamic>? jsonFields,
    void Function()? beforeSend,
  }) async {
    final desktop = session.site == WeiboSite.desktop;
    final allowed = photo != null
        ? !desktop &&
            isWeiboApiUri(uri) &&
            const {
              '/api/statuses/uploadPic',
              '/api/chat/upload',
            }.contains(uri.path)
        : desktop
            ? uri.scheme == 'https' &&
                uri.host == session.site.host &&
                uri.port == 443 &&
                uri.userInfo.isEmpty &&
                !uri.hasQuery &&
                !uri.hasFragment &&
                const {
                  ..._favoriteTagFormPaths,
                  '/ajax/message/remind',
                  '/ajax/statuses/filterUser',
                  '/ajax/statuses/deleteFilters',
                  '/ajax/setting/deleteFilteredUser',
                  '/ajax/setting/deleteFilteredWords',
                  '/ajax/setting/deleteFilteredStatus',
                  '/ajax/setting/updateBlockWords',
                  '/ajax/statuses/filterWeibo',
                  '/ajax/feed/throwbatch',
                  '/ajax/feed/menuback',
                  '/ajax/statuses/negativesUpdate',
                  '/ajax/setting/updateProfileBasic',
                  '/ajax/setting/updateProfileExtend',
                  '/ajax/setting/updateNickNameVaild',
                  '/ajax/statuses/modify',
                  '/ajax/statuses/modifyVisible',
                  '/ajax/statuses/setTopStatus',
                  '/ajax/statuses/cancelTopStatus',
                  '/ajax/statuses/update',
                  '/ajax_proxy/chaohua/page/follow',
                  '/ajax_proxy/chaohua/page/unfollow',
                  '/ajax_proxy/chaohua/page/checkin',
                  '/ajax/friendships/specialAdd',
                  '/ajax/friendships/specialDestory',
                }.contains(uri.path)
            : (isWeiboApiUri(uri) ||
                    (uri.scheme == 'https' &&
                        uri.host == 'm.weibo.cn' &&
                        uri.port == 443 &&
                        uri.userInfo.isEmpty &&
                        !uri.hasQuery &&
                        !uri.hasFragment &&
                        uri.path == '/profile/delMyblog')) &&
                const {
                  '/profile/delMyblog',
                  '/api/likes/update',
                  '/api/likes/destroy',
                  '/api/friendships/create',
                  '/api/friendships/destory',
                  '/api/comments/create',
                  '/api/comments/reply',
                  '/api/statuses/repost',
                  '/api/statuses/update',
                  '/api/chat/send',
                  '/api/groupchat/send',
                  '/api/statuses/createfav',
                  '/api/statuses/destroyfav',
                  '/api/attitudes/create',
                  '/api/attitudes/destroy',
                }.contains(uri.path);
    if (!allowed) {
      throw const FeedException(Copy.actionsCannotBeSubmittedToThisAddress);
    }
    final formEncoded = !desktop ||
        _favoriteTagFormPaths.contains(uri.path) ||
        uri.path.startsWith('/ajax_proxy/chaohua/page/') ||
        const {
          '/ajax/message/remind',
          '/ajax/statuses/modify',
          '/ajax/statuses/update',
          '/ajax/statuses/modifyVisible',
        }.contains(uri.path);
    final generation = session.generation;
    final coordinator = _coordinator;
    var acquired = false;
    var submitted = false;
    final boundary = photo == null
        ? null
        : 'weibo-${Random.secure().nextInt(1 << 32)}-${Random.secure().nextInt(1 << 32)}';
    final chatUpload = uri.path == '/api/chat/upload';
    HttpClientRequest? preparing;
    int? photoSize;
    String? composerPhotoFormat;
    Uint8List? staticJpeg;
    try {
      if (photo != null) {
        if (chatUpload) {
          final size = photoSize = await photo.length();
          if (size == 0 || size >= OriginalPostDraft.maxPhotoBytes) {
            throw const FeedException(Copy.chatPhotoTooLarge);
          }
        } else {
          final prepared =
              await OriginalPostDraftStore.inspectUploadPhoto(photo);
          photoSize = prepared.size;
          composerPhotoFormat = prepared.format;
          staticJpeg = prepared.still;
        }
      }
      if (!session.isReadyForRequests) await session.restore();
      final snapshot = session.snapshot;
      if (generation != snapshot.generation)
        throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
      if (session.restoreFailed) {
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      }
      await coordinator.waitForCooldown();
      if (generation != session.generation) {
        throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
      }
      await coordinator.acquire();
      acquired = true;
      await coordinator.pace();
      if (generation != session.generation) {
        throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
      }
      final request =
          preparing = await _openRequest(_client.postUrl(uri), generation);
      request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
      request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
      request.headers
          .set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        boundary != null
            ? 'multipart/form-data; boundary=$boundary'
            : !formEncoded
                ? 'application/json'
                : 'application/x-www-form-urlencoded; charset=UTF-8',
      );
      request.headers.set('Referer', session.site.origin);
      request.headers.set('Origin', 'https://${session.site.host}');
      request.headers.set('X-Requested-With', 'XMLHttpRequest');
      if (!desktop) request.headers.set('MWeibo-Pwa', '1');
      if (snapshot.xsrfToken != null)
        request.headers.set('X-XSRF-TOKEN', snapshot.xsrfToken!);
      if (generation != session.generation) {
        request.abort();
        throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
      }
      try {
        beforeSend?.call();
      } catch (_) {
        request.abort();
        rethrow;
      }
      submitted = true;
      if (photo != null && boundary != null) {
        try {
          final extension =
              composerPhotoFormat ?? photo.path.split('.').last.toLowerCase();
          if (chatUpload &&
              !const {'jpg', 'jpeg', 'png', 'gif'}.contains(extension))
            throw const FeedException(Copy.chatPhotoUnsupported);
          final mime = switch (extension) {
            'jpg' || 'jpeg' => 'image/jpeg',
            'png' => 'image/png',
            'gif' => 'image/gif',
            'webp' => 'image/webp',
            'bmp' => 'image/bmp',
            _ => throw const FeedException(Copy.composerUnsupportedPhoto),
          };
          final prefix = utf8.encode(
            [
              for (final entry in {
                if (!chatUpload) 'type': 'json',
                ...fields,
              }.entries)
                '--$boundary\r\n'
                    'Content-Disposition: form-data; name="${entry.key}"\r\n\r\n'
                    '${entry.value}\r\n',
              '--$boundary\r\n'
                  'Content-Disposition: form-data; name="${chatUpload ? 'file' : 'pic'}"; filename="photo.$extension"\r\n'
                  'Content-Type: $mime\r\n\r\n',
            ].join(),
          );
          final suffix = utf8.encode('\r\n--$boundary--\r\n');
          request.contentLength = prefix.length + photoSize! + suffix.length;
          request.add(prefix);
          if (staticJpeg != null) {
            request.add(staticJpeg);
          } else {
            await request
                .addStream(photo.openRead())
                .timeout(const Duration(seconds: 30));
          }
          request.add(suffix);
        } catch (_) {
          request.abort();
          rethrow;
        }
      } else {
        request.write(
          !formEncoded
              ? jsonEncode(
                  uri.path == '/ajax/statuses/filterUser'
                      ? {
                          'uid': fields['uid'],
                          'status': 1,
                          'interact': 1,
                          'follow': 1,
                        }
                      : jsonFields ?? fields,
                )
              : Uri(
                  queryParameters: fields.isNotEmpty
                      ? fields
                      : {
                          for (final entry
                              in (jsonFields ?? const <String, dynamic>{})
                                  .entries)
                            entry.key: '${entry.value}',
                        },
                ).query,
        );
      }
      preparing = null;
      final response = await _closeRequest(request);
      if (const {403, 418, 429, 432}.contains(response.statusCode)) {
        coordinator.noteRateLimit();
      }
      if (generation != session.generation ||
          _isRedirect(response.statusCode)) {
        _discardResponse(response);
        if (generation != session.generation) {
          throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
        }
        return decodeWeiboWriteJson(response.statusCode, '');
      }
      final body = (await _readBody(response))!;
      if (generation != session.generation) {
        throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
      }
      await session.acceptResponseCookies(
          response.cookies, snapshot.generation);
      if (generation != session.generation)
        throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
      if (response.statusCode == 401) {
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(generation);
      }
      final json = decodeWeiboWriteJson(response.statusCode, body);
      if (json['ok'] == -100 || json['ok'] == '-100') {
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(generation);
      } else if (json['ok'] == 1 || json['ok'] == true) {
        coordinator.noteSuccess();
      }
      return json;
    } on FeedException {
      rethrow;
    } catch (_) {
      // Never automatically retry a write: the server may already have accepted it.
      throw FeedException(
        submitted
            ? Copy.unableToConfirmTheResultRefreshBefore
            : Copy.unableToConnectToWeiboTheAction,
      );
    } finally {
      preparing?.abort();
      if (acquired) coordinator.release();
    }
  }

  void close() => _client.close(force: true);
}

Map<String, dynamic> _decodeResponse((int, String) response) =>
    decodeWeiboJson(response.$1, response.$2);

Map<String, dynamic> decodeWeiboJson(int status, String body) {
  if (status != 200) {
    final rateLimited = const {403, 418, 429, 432}.contains(status);
    final needsSession =
        (status >= 300 && status < 400) || status == 401 || status == 403;
    throw FeedException(
      Copy.networkRequestFailedTryAgainOrCheck,
      needsSession: needsSession,
      rateLimited: rateLimited,
    );
  }
  try {
    final json = jsonDecode(body);
    if (json is! Map<String, dynamic>)
      throw const FeedException(
        Copy.unexpectedResponseFormatExpectedAJsonObject,
      );
    return json;
  } on FormatException {
    throw const FeedException(
      Copy.aWebpageWasReturnedOpenTheLogin,
      needsSession: true,
      rateLimited: true,
    );
  }
}

// A malformed/failed HTTP response does not prove a submitted write failed.
Map<String, dynamic> decodeWeiboWriteJson(int status, String body) {
  try {
    return decodeWeiboJson(status, body);
  } on FeedException catch (error) {
    throw FeedException(
      Copy.unableToConfirmTheResultRefreshBefore,
      needsSession: error.needsSession,
      rateLimited: error.rateLimited,
    );
  }
}
