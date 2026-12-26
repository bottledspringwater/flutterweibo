import '../performance/background_work.dart';
import '../l10n/copy.dart';

import 'dart:async';
import 'request_scheduler.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:crypto/crypto.dart' show md5;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../detail/original_post_draft.dart';
import '../detail/photo_upload_processor.dart';
import '../settings/photo_exif_settings.dart';

import '../diagnostics/diagnostic_log.dart';
import '../feed/feed_data.dart';
import 'native_http_client.dart';
import 'web_session.dart';
import 'weibo_site.dart';

const _hardRateStatuses = {418, 429, 432};
const _rateLimitStatuses = {403, ..._hardRateStatuses};
const _writeAuthErrorCodes = {-100, 10006, 21301, 21315, 21327, 21332, 21336};

int? _writeAuthCode(Map<String, dynamic>? json) {
  if (json == null) return null;
  if (DiagnosticLog.numericCode(json['ok']) == -100) return -100;
  for (final key in const ['errno', 'error_code', 'code']) {
    final code = DiagnosticLog.numericCode(json[key]);
    if (_writeAuthErrorCodes.contains(code)) return code;
  }
  return null;
}

int? _writeAuthCodeFromBody(String body) {
  try {
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? _writeAuthCode(decoded) : null;
  } on FormatException {
    return null;
  }
}

const _photoUploadMime = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
};

Map<String, dynamic>? _desktopPhotoUploadJson(String body) {
  final trimmed = body.trim();
  try {
    final decoded = jsonDecode(trimmed);
    return decoded is Map<String, dynamic> ? decoded : null;
  } on FormatException {
    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final decoded = jsonDecode(trimmed.substring(start, end + 1));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }
}

final _desktopPhotoPid = RegExp(r'^[A-Za-z0-9_-]+$');

@visibleForTesting
String? parseDesktopPicUploadPid(String body) =>
    _desktopPhotoUploadPid(_desktopPhotoUploadJson(body));

String? _desktopPhotoUploadPid(Map<String, dynamic>? json) {
  if (json?['ret'] == false ||
      json?['ok'] == 0 ||
      json?['ok'] == '0' ||
      json?['ok'] == false) {
    return null;
  }
  Object? field(Object? map, String key) => map is Map ? map[key] : null;
  final data = json?['data'];
  final pics = field(data, 'pics');
  for (final candidate in [
    field(field(pics, 'pic_1'), 'pid'),
    if (pics is Map)
      for (final pic in pics.values) field(pic, 'pid'),
    field(json?['pic'], 'pid'),
    field(data, 'pid'),
    json?['pid'],
    json?['pic_id'],
  ]) {
    if (candidate is String && _desktopPhotoPid.hasMatch(candidate)) {
      return candidate;
    }
  }
  return null;
}

final _desktopPhotoLoginResponse = RegExp(
  r'\bA00006\b|(?:https?:)?//(?:passport\.weibo\.com|login\.sina\.com\.cn)(?:[/:?]|\b)|(?:https?:)?//weibo\.com/login\b',
  caseSensitive: false,
);

(int, String) _desktopPhotoDigests(Uint8List bytes) =>
    (photoUploadCrc32(bytes), md5.convert(bytes).toString());

String _uploadPhotoType(
  Uint8List bytes,
  String? format, {
  required int maxBytes,
}) {
  if (bytes.isEmpty || bytes.length >= maxBytes) {
    throw const FeedException(Copy.composerPhotoTooLarge);
  }
  final extension = format ?? detectUploadPhotoFormat(bytes);
  if (extension == null || !_photoUploadMime.containsKey(extension)) {
    throw const FeedException(Copy.composerUnsupportedPhoto);
  }
  return extension;
}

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
            '/ajax/statuses/editHistory',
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
            '/ajax/profile/getGroupList',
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
  _SessionTransportCoordinator(this.scheduler);
  final RequestScheduler scheduler;
  static const identityCacheTtl = Duration(minutes: 5);
  final _inFlight = <(int, String),
      ({Future<Map<String, dynamic>> result, ReadDemand demand})>{};
  final _identityCache = <String,
      ({int generation, DateTime expiresAt, Map<String, dynamic> payload})>{};

  bool get isRateLimited => scheduler.isRateLimited;
  DateTime? get rateLimitedUntil => scheduler.rateLimitedUntil;
  void noteRateLimit([Duration? delay]) => scheduler.noteRateLimit(delay);
  void noteSuccess() => scheduler.noteSuccess();
  void release() => scheduler.release();
  Future<void> acquire(
          {required void Function() checkCurrent,
          bool background = false,
          String? endpoint,
          String? source,
          RequestPriority? priority}) =>
      scheduler.acquire(
          checkCurrent: checkCurrent,
          background: background,
          source: source,
          endpoint: endpoint,
          priority: priority);

  void invalidateIdentityCache([String? key]) {
    if (key == null) {
      _identityCache.clear();
    } else {
      _identityCache.remove(key);
    }
  }

  int directoryRevision = 0;
  void invalidateDirectory() {
    directoryRevision++;
    _identityCache.removeWhere((key, _) => key.startsWith('directory:'));
  }

  String? identityCacheKey(WeiboSite site, Uri uri) {
    if (uri.path == '/api/config/list' || uri.path == '/ajax/feed/allGroups') {
      return 'directory:$directoryRevision:$uri';
    }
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
    if (entry.generation != generation ||
        !DateTime.now().isBefore(entry.expiresAt)) {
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
    final valid = key.startsWith('directory:')
        ? (asMap(json['data'])['channel'] is List ||
            (json['groups'] ?? asMap(json['data'])['groups']) is List)
        : switch (site) {
            WeiboSite.mobile =>
              weiboFlag(asMap(json['data'])['login']) == true &&
                  RegExp(r'^[1-9]\d*$')
                      .hasMatch('${asMap(json['data'])['uid'] ?? ''}'),
            WeiboSite.desktop =>
              RegExp(r'^[1-9]\d*$').hasMatch('${json['data'] ?? ''}'),
          };
    if (!valid ||
        (key.startsWith("directory:") &&
            !key.startsWith("directory:$directoryRevision:"))) return;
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

  _SessionTransportCoordinator get _coordinator {
    final previous = _coordinators[session], gate = session.requests;
    if (previous != null && previous.scheduler == gate) return previous;
    return _coordinators[session] = _SessionTransportCoordinator(gate);
  }

  final DiagnosticLog? diagnostics;

  final WebSession session;
  int? lastStatusCode;
  void invalidateDirectory() => _coordinator.invalidateDirectory();
  bool get isRateLimited => _coordinator.isRateLimited;
  static const _timeout = Duration(seconds: 20);
  static const _idleTimeout = Duration(seconds: 6);
  static HttpClient _createHttpClient() {
    final client = NativeWeiboHttpClient.createDefault()
      ..connectionTimeout = _timeout;
    try {
      client.idleTimeout = _idleTimeout;
    } on NoSuchMethodError {
      // Test HttpClient mocks may omit idleTimeout.
    } on UnimplementedError {
      // Fake HttpClient mocks may leave idleTimeout unimplemented.
    }
    return client;
  }

  HttpClient _client = _createHttpClient();
  bool _closed = false;

  void _checkOpen() {
    if (_closed) {
      throw const FeedException(Copy.unableToConnectToWeiboCheckYour,
          kind: FeedErrorKind.network);
    }
  }

  void _recycleHttpClient() {
    final previous = _client;
    _client = _createHttpClient();
    previous.close(force: false);
  }

  void _checkGeneration(int generation) {
    _checkOpen();
    if (session.generation != generation) {
      throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
    }
  }

  void _checkRestored(int generation, {String? endpoint, String? source}) {
    _checkGeneration(generation);
    if (session.restoreFailed) {
      throw FeedException(Copy.unableToReadYourSavedLoginTry,
          needsSession: true,
          kind: FeedErrorKind.sessionExpired,
          endpoint: endpoint,
          source: source);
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
    if (_closed || session.generation != generation) request.abort();
    _checkGeneration(generation);
    if (session.requests.isRateLimited) {
      request.abort();
      session.requests.check();
    }
    request.followRedirects = false;
    return request;
  }

  @visibleForTesting
  static Duration photoUploadTimeout(int bytes, {Duration minimum = _timeout}) {
    final scaled = Duration(seconds: 25 + bytes ~/ (384 * 1024));
    const maximum = Duration(seconds: 90);
    final capped = scaled > maximum ? maximum : scaled;
    return minimum > capped ? minimum : capped;
  }

  Future<HttpClientResponse> _closeRequest(HttpClientRequest request,
      {Duration? timeout}) async {
    try {
      return await request.close().timeout(timeout ?? _timeout);
    } catch (_) {
      request.abort();
      rethrow;
    }
  }

  static bool _isRedirect(int status) => status >= 300 && status < 400;

  static final _numericUid = RegExp(r'^[1-9]\d*$');

  /// The page a browser would be on when it issues this XHR.
  @visibleForTesting
  static Uri defaultRefererFor(Uri uri, WeiboSite site) {
    if (site != WeiboSite.desktop ||
        uri.host != WeiboSite.desktop.host ||
        !uri.path.startsWith('/ajax/')) {
      return Uri.parse(site.origin);
    }
    final path = uri.path;
    if (path.startsWith('/ajax/profile/')) {
      final uid = uri.queryParameters['uid'];
      if (uid != null && _numericUid.hasMatch(uid)) {
        return Uri.https('weibo.com', '/u/$uid');
      }
    } else if (path.startsWith('/ajax/message/')) {
      return Uri.https('weibo.com', '/at/weibo');
    }
    return Uri.parse(WeiboSite.desktop.origin);
  }

  static void _browserHeaders(
          HttpHeaders headers, String userAgent, Uri target, Uri referer,
          {bool navigation = false}) =>
      WeiboSite.applyBrowserFetchHeaders(headers,
          userAgent: userAgent,
          target: target,
          referer: referer,
          isNavigation: navigation);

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
    _checkOpen();
    lastStatusCode = null;
    final generation = session.generation;
    if (restoreSession &&
        session.requestScope != null &&
        !session.isReadyForRequests) {
      await session.restore();
      _checkRestored(generation);
      restoreSession = false;
    }
    final coordinator = _coordinator;
    final identityKey = coordinator.identityCacheKey(session.site, uri);
    final sourceName = session.site == WeiboSite.mobile ? 'mobile' : 'desktop';
    final safePath = DiagnosticLog.sanitizePath(uri.path);
    if (bypassCache) {
      if (identityKey != null) coordinator.invalidateIdentityCache(identityKey);
      if (background && coordinator.isRateLimited) {
        RequestStats.app.denied++;
        throw FeedException(
          Copy.weiboRateLimitedTryAgainLater,
          rateLimited: true,
          localPauseUntilMs:
              coordinator.rateLimitedUntil?.millisecondsSinceEpoch,
          kind: FeedErrorKind.rateLimited,
          endpoint: safePath,
          source: sourceName,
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
        RequestStats.app.hits++;
        lastStatusCode = 200;
        return cached;
      }
    }
    if (background && coordinator.isRateLimited) {
      RequestStats.app.denied++;
      throw FeedException(
        Copy.weiboRateLimitedTryAgainLater,
        rateLimited: true,
        localPauseUntilMs: coordinator.rateLimitedUntil?.millisecondsSinceEpoch,
        kind: FeedErrorKind.rateLimited,
        endpoint: safePath,
        source: sourceName,
      );
    }
    final flightKey = (generation, identityKey ?? uri.toString());
    final existing = coordinator._inFlight[flightKey];
    if (existing != null) {
      RequestStats.app.merged++;
      existing.demand.join();
      final shared = await existing.result;
      _checkGeneration(generation);
      return _cloneJsonMap(shared);
    }
    final demand = ReadDemand()..join();
    late final Future<Map<String, dynamic>> request;
    request = _executeGetJson(
      uri,
      demand: demand,
      generation: generation,
      coordinator: coordinator,
      identityKey: identityKey,
      restoreSession: restoreSession,
      backgroundDecode: backgroundDecode,
      background: background,
    ).whenComplete(() {
      if (identical(coordinator._inFlight[flightKey]?.result, request)) {
        coordinator._inFlight.remove(flightKey);
      }
    });
    coordinator._inFlight[flightKey] = (result: request, demand: demand);
    final result = await request;
    _checkGeneration(generation);
    return _cloneJsonMap(result);
  }

  Future<Map<String, dynamic>> _executeGetJson(
    Uri uri, {
    required int generation,
    required _SessionTransportCoordinator coordinator,
    ReadDemand? demand,
    required String? identityKey,
    required bool restoreSession,
    required bool backgroundDecode,
    bool bypassCache = false,
    bool background = false,
  }) async {
    int? http;
    var decoding = false;
    HttpClientRequest? configuring;
    var acquired = false;
    final desktopConfig = session.site == WeiboSite.desktop &&
        uri.path == '/ajax/statuses/config';
    var notedRateLimit = false;
    Duration? retryAfter;
    void recordRateLimit([Duration? delay]) {
      if (!notedRateLimit) {
        notedRateLimit = true;
        coordinator.noteRateLimit(delay ?? retryAfter);
      }
    }

    final diagSource = session.site == WeiboSite.mobile
        ? DiagnosticSource.mobile
        : DiagnosticSource.desktop;
    final safePath = DiagnosticLog.sanitizePath(uri.path);
    final target = _diagnosticTarget(uri.path);
    final span = diagnostics?.begin(
      DiagnosticEvent.http,
      target: target,
      source: diagSource,
      path: safePath,
    );
    try {
      if (restoreSession && (!session.isReadyForRequests || bypassCache)) {
        await session.restore();
      }
      _checkRestored(generation);
      late int statusCode;
      late String body;
      late List<Cookie> responseCookies;
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          await coordinator.acquire(
            checkCurrent: () {
              _checkGeneration(generation);
              demand?.check();
            },
            background: background,
            priority: readPriority(uri, background: background),
            endpoint: safePath,
            source: diagSource.name,
          );
          acquired = true;
          _checkRestored(generation);
          final snapshot = session.snapshot;
          final request =
              configuring = await _openRequest(_client.getUrl(uri), generation);
          request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
          request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
          request.headers.set(
              HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
          request.headers
              .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
          final referer = defaultRefererFor(uri, session.site);
          request.headers.set('Referer', referer.toString());
          _browserHeaders(request.headers, snapshot.userAgent, uri, referer);
          request.headers.set('X-Requested-With', 'XMLHttpRequest');
          if (session.site == WeiboSite.mobile) {
            request.headers.set('MWeibo-Pwa', '1');
          }
          if (snapshot.xsrfToken != null)
            request.headers.set('X-XSRF-TOKEN', snapshot.xsrfToken!);
          coordinator.scheduler.check();
          demand?.check();
          configuring = null;
          final response = await _closeRequest(request);
          statusCode = http = response.statusCode;
          lastStatusCode = statusCode;
          retryAfter = serverDelay(response);
          if (_rateLimitStatuses.contains(statusCode) &&
              !(desktopConfig && statusCode == 403)) {
            recordRateLimit(retryAfter);
          }
          if (session.generation == generation &&
              (statusCode == 401 ||
                  _isRedirect(statusCode) ||
                  (desktopConfig && statusCode == 403))) {
            coordinator.invalidateIdentityCache();
            session.reportAuthenticationRejection(generation);
          }
          if (session.generation != generation || _isRedirect(statusCode)) {
            _discardResponse(response);
            _checkGeneration(generation);
            return decodeWeiboJson(statusCode, '',
                endpoint: safePath, source: diagSource.name);
          }
          body = (await _readBody(response))!;
          _checkGeneration(generation);
          responseCookies = response.cookies;
          break;
        } catch (e) {
          configuring?.abort();
          configuring = null;
          if (!_closed &&
              acquired &&
              attempt == 0 &&
              (e is HttpException ||
                  e is SocketException ||
                  e is HandshakeException)) {
            _checkGeneration(generation);
            if (background && coordinator.isRateLimited) rethrow;
            coordinator.release();
            acquired = false;
            _recycleHttpClient();
            if (useBackgroundWork) {
              await Future<void>.delayed(const Duration(milliseconds: 200));
            }
            _checkGeneration(generation);
            continue;
          }
          rethrow;
        }
      }
      await session.acceptResponseCookies(responseCookies, generation);
      _checkGeneration(generation);
      if (desktopConfig && statusCode == 403) {
        throw FeedException(Copy.aWebpageWasReturnedOpenTheLogin,
            needsSession: true,
            rateLimited: false,
            kind: FeedErrorKind.sessionExpired,
            httpStatus: 403,
            endpoint: safePath,
            source: diagSource.name);
      }
      decoding = true;
      final json = backgroundDecode && body.length >= largeJsonThreshold
          ? await decodeInBackground(
              (statusCode, body, safePath, diagSource.name),
              _decodeResponse,
              large: true,
            )
          : decodeWeiboJson(statusCode, body,
              endpoint: safePath, source: diagSource.name);
      _checkGeneration(generation);
      final ok = json['ok'];
      if (ok == -100 || ok == '-100') {
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(generation);
      } else {
        if (ok == 1 || ok == true) coordinator.noteSuccess();
        if (identityKey != null) {
          coordinator.writeIdentity(
              identityKey, session.site, generation, json);
        }
      }
      final code = DiagnosticLog.numericCode(json['errno']) ??
          DiagnosticLog.numericCode(json['error_code']) ??
          DiagnosticLog.numericCode(ok);
      final isRateCode = restrictedResponse(json);
      if (isRateCode) {
        recordRateLimit();
      }
      final outcome = switch (ok) {
        -100 || '-100' => DiagnosticOutcome.needsSession,
        _ when isRateCode => DiagnosticOutcome.rateLimited,
        null || true || 1 => DiagnosticOutcome.succeeded,
        _ => DiagnosticOutcome.failed,
      };
      final reason = switch (outcome) {
        DiagnosticOutcome.needsSession => DiagnosticReason.sessionExpired,
        DiagnosticOutcome.rateLimited => DiagnosticReason.rateLimited,
        DiagnosticOutcome.succeeded => null,
        _ => DiagnosticReason.invalidResponse,
      };
      span?.finish(
        outcome,
        http: http,
        code: code,
        reason: reason,
        stage: outcome == DiagnosticOutcome.succeeded
            ? null
            : DiagnosticStage.decode,
      );
      return json;
    } on FeedException catch (error) {
      if (acquired && error.rateLimited && !coordinator.isRateLimited) {
        recordRateLimit();
      }
      final enriched =
          error.withContext(endpoint: safePath, source: diagSource.name);
      final outcome = enriched.effectiveKind == FeedErrorKind.wafChallenge ||
              enriched.effectiveKind == FeedErrorKind.rateLimited ||
              enriched.rateLimited
          ? DiagnosticOutcome.rateLimited
          : enriched.needsSession
              ? DiagnosticOutcome.needsSession
              : decoding && http == 200
                  ? DiagnosticOutcome.invalidResponse
                  : enriched.effectiveKind == FeedErrorKind.serverError
                      ? DiagnosticOutcome.serverError
                      : DiagnosticOutcome.failed;
      final reason = switch (enriched.effectiveKind) {
        FeedErrorKind.network => DiagnosticReason.network,
        FeedErrorKind.timeout => DiagnosticReason.timeout,
        FeedErrorKind.rateLimited => DiagnosticReason.rateLimited,
        FeedErrorKind.wafChallenge => DiagnosticReason.wafChallenge,
        FeedErrorKind.sessionExpired => DiagnosticReason.sessionExpired,
        FeedErrorKind.serverError => DiagnosticReason.serverError,
        FeedErrorKind.invalidResponse => DiagnosticReason.invalidResponse,
        FeedErrorKind.parseError => DiagnosticReason.parseError,
        FeedErrorKind.accountChanged => DiagnosticReason.accountChanged,
        FeedErrorKind.unknown => DiagnosticReason.unknown,
      };
      span?.finish(
        outcome,
        http: enriched.httpStatus ?? http,
        code: enriched.weiboCode,
        reason: reason,
        stage: decoding ? DiagnosticStage.decode : DiagnosticStage.request,
        errorType: enriched.errorType,
      );
      if (identical(enriched, error)) rethrow;
      throw enriched;
    } on TimeoutException catch (e) {
      final errType = DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ??
          'TimeoutException';
      span?.finish(
        DiagnosticOutcome.timedOut,
        http: http,
        reason: DiagnosticReason.timeout,
        stage: DiagnosticStage.request,
        errorType: errType,
      );
      throw FeedException(
        Copy.requestTimedOutCheckYourConnectionAnd,
        kind: FeedErrorKind.timeout,
        httpStatus: http,
        endpoint: safePath,
        source: diagSource.name,
        errorType: errType,
      );
    } on IOException catch (e) {
      if (e is! SocketException &&
          e is! HandshakeException &&
          e is! HttpException) {
        rethrow;
      }
      final errType = DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ??
          'SocketException';
      span?.finish(
        DiagnosticOutcome.failed,
        http: http,
        reason: DiagnosticReason.network,
        stage: DiagnosticStage.request,
        errorType: errType,
      );
      throw FeedException(
        Copy.unableToConnectToWeiboCheckYour,
        kind: FeedErrorKind.network,
        httpStatus: http,
        endpoint: safePath,
        source: diagSource.name,
        errorType: errType,
      );
    } catch (e) {
      final errType =
          DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ?? 'Error';
      span?.finish(
        decoding ? DiagnosticOutcome.parseError : DiagnosticOutcome.failed,
        http: http,
        reason:
            decoding ? DiagnosticReason.parseError : DiagnosticReason.unknown,
        stage: decoding ? DiagnosticStage.decode : DiagnosticStage.request,
        errorType: errType,
      );
      throw FeedException(
        decoding
            ? Copy.unableToParseResponseTryAgain
            : Copy.networkRequestFailedTryAgainOrCheck,
        kind: decoding ? FeedErrorKind.parseError : FeedErrorKind.unknown,
        httpStatus: http,
        endpoint: safePath,
        source: diagSource.name,
        errorType: errType,
      );
    } finally {
      configuring?.abort();
      if (acquired) {
        coordinator.release();
        if (coordinator.isRateLimited) await coordinator.scheduler.persisted;
      }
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
    late final coordinator = _coordinator;
    var acquired = false;
    final target = uri.removeFragment();
    final safePath = DiagnosticLog.sanitizePath(target.path);
    int? http;
    final span = diagnostics?.begin(
      DiagnosticEvent.http,
      source: DiagnosticSource.search,
      path: safePath,
    );
    try {
      if (!session.isReadyForRequests) await session.restore();
      _checkRestored(generation, endpoint: safePath, source: 'search');
      HttpClientRequest? configuringSearch;
      late int status;
      late String? body;
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          await coordinator.acquire(
            checkCurrent: () => _checkGeneration(generation),
            endpoint: safePath,
            source: 'search',
          );
          acquired = true;
          _checkRestored(generation, endpoint: safePath, source: 'search');
          final snapshot = session.snapshot;
          final request = configuringSearch =
              await _openRequest(_client.getUrl(target), generation);
          request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
          final searchUserAgent = snapshot.userAgent.isNotEmpty
              ? snapshot.userAgent
              : WeiboSite.desktopUserAgent;
          request.headers.set(HttpHeaders.userAgentHeader, searchUserAgent);
          request.headers.set(HttpHeaders.acceptHeader,
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8');
          request.headers
              .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
          request.headers
              .set(HttpHeaders.refererHeader, 'https://s.weibo.com/');
          _browserHeaders(request.headers, searchUserAgent, target,
              Uri.https('s.weibo.com', '/'),
              navigation: true);
          configuringSearch = null;
          final response = await _closeRequest(request);
          status = http = response.statusCode;
          if (const {418, 429, 432}.contains(status)) {
            coordinator.noteRateLimit(serverDelay(response));
          }
          if (session.generation != generation || status != 200) {
            _discardResponse(response);
            _checkGeneration(generation);
            final location = _isRedirect(status)
                ? Uri.tryParse(
                    response.headers.value(HttpHeaders.locationHeader) ?? '')
                : null;
            final redirect =
                location == null ? null : target.resolveUri(location);
            final authRejected = status == 401 ||
                status == 403 ||
                (redirect != null &&
                    (const {
                          'passport.weibo.com',
                          'login.sina.com.cn',
                          'visitor.passport.weibo.cn'
                        }.contains(redirect.host) ||
                        (redirect.host == 'weibo.com' &&
                            const {'/login', '/newlogin'}
                                .contains(redirect.path))));
            if (authRejected) {
              coordinator.invalidateIdentityCache();
              session.reportAuthenticationRejection(generation);
              throw FeedException(
                Copy.logInToContinue,
                needsSession: true,
                kind: FeedErrorKind.sessionExpired,
                httpStatus: status,
                endpoint: safePath,
                source: 'search',
              );
            }
            if (const {418, 429, 432}.contains(status)) {
              throw FeedException(
                Copy.weiboRateLimitedTryAgainLater,
                rateLimited: true,
                kind: FeedErrorKind.rateLimited,
                httpStatus: status,
                endpoint: safePath,
                source: 'search',
              );
            }
            throw FeedException(
              status >= 500
                  ? Copy.weiboServerErrorTryAgainLater
                  : Copy.searchFailedCheckYourConnectionAndTry,
              kind: FeedErrorKind.serverError,
              httpStatus: status,
              endpoint: safePath,
              source: 'search',
            );
          }
          body = await _readBody(response, limit: 4 * 1024 * 1024);
          _checkGeneration(generation);
          break;
        } catch (e) {
          configuringSearch?.abort();
          configuringSearch = null;
          if (!_closed &&
              acquired &&
              attempt == 0 &&
              (e is HttpException ||
                  e is SocketException ||
                  e is HandshakeException)) {
            _checkGeneration(generation);
            coordinator.release();
            acquired = false;
            _recycleHttpClient();
            if (useBackgroundWork) {
              await Future<void>.delayed(const Duration(milliseconds: 200));
            }
            _checkGeneration(generation);
            continue;
          }
          rethrow;
        }
      }
      if (body == null || body.isEmpty) {
        throw FeedException(
          Copy.unableToReadSearchResultsTryAgain,
          kind: FeedErrorKind.invalidResponse,
          httpStatus: status,
          endpoint: safePath,
          source: 'search',
        );
      }
      coordinator.noteSuccess();
      span?.finish(DiagnosticOutcome.succeeded, http: status);
      return body;
    } on FeedException catch (error) {
      span?.finish(
        error.rateLimited
            ? DiagnosticOutcome.rateLimited
            : error.needsSession
                ? DiagnosticOutcome.needsSession
                : error.effectiveKind == FeedErrorKind.serverError
                    ? DiagnosticOutcome.serverError
                    : DiagnosticOutcome.failed,
        http: error.httpStatus ?? http,
        reason: switch (error.effectiveKind) {
          FeedErrorKind.rateLimited => DiagnosticReason.rateLimited,
          FeedErrorKind.sessionExpired => DiagnosticReason.sessionExpired,
          FeedErrorKind.serverError => DiagnosticReason.serverError,
          FeedErrorKind.invalidResponse => DiagnosticReason.invalidResponse,
          _ => DiagnosticReason.unknown,
        },
        stage: DiagnosticStage.response,
        errorType: error.errorType,
      );
      rethrow;
    } on TimeoutException catch (e) {
      final errType = DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ??
          'TimeoutException';
      span?.finish(DiagnosticOutcome.timedOut,
          http: http,
          reason: DiagnosticReason.timeout,
          stage: DiagnosticStage.request,
          errorType: errType);
      throw FeedException(
        Copy.requestTimedOutCheckYourConnectionAnd,
        kind: FeedErrorKind.timeout,
        httpStatus: http,
        endpoint: safePath,
        source: 'search',
        errorType: errType,
      );
    } on IOException catch (e) {
      if (e is! SocketException &&
          e is! HandshakeException &&
          e is! HttpException) {
        rethrow;
      }
      final errType = DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ??
          'SocketException';
      span?.finish(DiagnosticOutcome.failed,
          http: http,
          reason: DiagnosticReason.network,
          stage: DiagnosticStage.request,
          errorType: errType);
      throw FeedException(
        Copy.unableToConnectToWeiboCheckYour,
        kind: FeedErrorKind.network,
        httpStatus: http,
        endpoint: safePath,
        source: 'search',
        errorType: errType,
      );
    } catch (e) {
      final errType =
          DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ?? 'Error';
      span?.finish(DiagnosticOutcome.failed,
          http: http,
          reason: DiagnosticReason.unknown,
          stage: DiagnosticStage.request,
          errorType: errType);
      throw FeedException(
        Copy.searchFailedCheckYourConnectionAndTry,
        kind: FeedErrorKind.unknown,
        httpStatus: http,
        endpoint: safePath,
        source: 'search',
        errorType: errType,
      );
    } finally {
      if (acquired) {
        coordinator.release();
        if (coordinator.isRateLimited) await coordinator.scheduler.persisted;
      }
    }
  }

  /// Loads an official article as HTML or raw detail JSON. Only the desktop
  /// origin receives session cookies, and responses never update the session.
  Future<String?> getArticleHtml(Uri uri) async {
    final id = articleIdFromUrl(uri);
    if (id == null || session.site != WeiboSite.desktop) return null;
    final generation = session.generation;
    if (!session.canOpenContent || session.restoreFailed) return null;
    if (!session.isReadyForRequests) {
      await session.restore();
      if (session.generation != generation ||
          session.restoreFailed ||
          !session.canOpenContent) {
        return null;
      }
    }
    final coordinator = _coordinator;
    var acquired = false;
    try {
      await coordinator.acquire(
          checkCurrent: () => _checkGeneration(generation));
      acquired = true;
      if (session.generation != generation ||
          session.restoreFailed ||
          !session.canOpenContent) return null;
      _checkOpen();
      final snapshot = session.isReadyForRequests ? session.snapshot : null;
      final cookieHeader = snapshot?.cookieHeader ?? '';
      final rawUa = snapshot?.userAgent ?? '';
      final userAgent = rawUa.isNotEmpty &&
              !RegExp(r'Mobile|iPhone|Android', caseSensitive: false)
                  .hasMatch(rawUa)
          ? rawUa
          : WeiboSite.desktopUserAgent;
      var target = uri.host == 'weibo.com'
          ? uri.removeFragment().replace(scheme: 'https', port: 443)
          : Uri.https('weibo.com', '/ttarticle/p/show', {'id': id});
      var shouldTryDetailJson = false;
      String? fallbackHtml;
      for (var redirects = 0; redirects <= 2; redirects++) {
        if (session.generation != generation) return null;
        final request = await _openRequest(_client.getUrl(target), generation);
        request.headers.set(HttpHeaders.userAgentHeader, userAgent);
        request.headers.set(HttpHeaders.acceptHeader,
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8');
        request.headers
            .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
        _browserHeaders(request.headers, userAgent, target,
            Uri.parse(WeiboSite.desktop.origin),
            navigation: true);
        final sentCookies =
            target.host == session.site.host && cookieHeader.isNotEmpty;
        if (sentCookies) {
          request.headers.set(HttpHeaders.cookieHeader, cookieHeader);
        }
        final response = await _closeRequest(request);
        if (const {418, 429, 432}.contains(response.statusCode)) {
          coordinator.noteRateLimit(serverDelay(response));
        }
        if (session.generation != generation) {
          _discardResponse(response);
          return null;
        }
        if (sentCookies) _checkArticleAuth(response, target, generation);
        if (_isRedirect(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          _discardResponse(response);
          if (location == null || location.isEmpty) return null;
          final next = target.resolve(location);
          if (articleIdFromUrl(next) == id) {
            if (redirects == 2) return null;
            target = next.removeFragment().replace(scheme: 'https', port: 443);
            continue;
          }
          if (!_isWeiboArticleGateHost(next)) return null;
          shouldTryDetailJson = true;
          break;
        }
        if (response.statusCode != 200 ||
            response.headers.contentType?.mimeType != 'text/html') {
          _discardResponse(response);
          shouldTryDetailJson =
              !const {418, 429, 432}.contains(response.statusCode);
          break;
        }
        final body = await _readBody(response, limit: 4 * 1024 * 1024);
        if (session.generation != generation) return null;
        if (body != null && _hasUsableArticleHtml(body)) {
          coordinator.noteSuccess();
          return body;
        }
        fallbackHtml = body;
        shouldTryDetailJson = true;
        break;
      }
      if (shouldTryDetailJson &&
          session.generation == generation &&
          !coordinator.isRateLimited) {
        final detail = await _getArticleDetailJson(
            id, generation, userAgent, cookieHeader);
        if (session.generation != generation) return null;
        return detail ?? fallbackHtml;
      }
      return null;
    } on FormatException {
      return null;
    } catch (_) {
      if (session.generation != generation) return null;
      rethrow;
    } finally {
      if (acquired) {
        coordinator.release();
        if (coordinator.isRateLimited) await coordinator.scheduler.persisted;
      }
    }
  }

  void _checkArticleAuth(
      HttpClientResponse response, Uri target, int generation) {
    final status = response.statusCode;
    final location = _isRedirect(status)
        ? response.headers.value(HttpHeaders.locationHeader)
        : null;
    if (status == 401 ||
        status == 403 ||
        (location != null &&
            _isWeiboArticleGateHost(target.resolve(location)))) {
      _coordinator.invalidateIdentityCache();
      session.reportAuthenticationRejection(generation);
    }
  }

  static bool _isWeiboArticleGateHost(Uri uri) =>
      ((uri.scheme == 'https' && uri.port == 443) ||
          (uri.scheme == 'http' && uri.port == 80)) &&
      uri.userInfo.isEmpty &&
      const {
        'passport.weibo.com',
        'visitor.passport.weibo.cn',
        'login.sina.com.cn',
        'media.weibo.cn',
        'm.weibo.cn',
      }.contains(uri.host);

  static bool _hasUsableArticleHtml(String body) {
    final document = html.parse(body);
    if (document.querySelector(
            '.paywall, .article-paywall, .artical_pay, .article_pay, .vip_article_pay, [data-paywall="true"]') !=
        null) {
      return false;
    }
    final vplus = document.querySelector('#vplus_payread');
    if (vplus != null &&
        weiboFlag(vplusPayreadData(document)['pay_status']) != true) {
      return false;
    }
    final root = document
            .querySelector('.WB_editor_iframe, .WB_editor_iframe_new') ??
        document.querySelector(
            '#article_content, .article-content, .article_content, .articalContent');
    return root != null && _hasReadableArticleContent(root);
  }

  static bool _hasReadableArticleContent(dom.Element root) {
    for (final element in root.querySelectorAll(
        'script, style, iframe, noscript, button, [hidden], .artical_add_box, .DCI_v2')) {
      element.remove();
    }
    final text = root.text.replaceAll(RegExp(r'[\u200B-\u200D\uFEFF\s]+'), '');
    return text.isNotEmpty || root.querySelector('img') != null;
  }

  Future<String?> _getArticleDetailJson(
      String id, int generation, String userAgent, String cookieHeader) async {
    final desktop =
        Uri.https('weibo.com', '/ttarticle/x/m/aj/detail', {'id': id});
    final card =
        Uri.https('card.weibo.com', '/article/m/aj/detail', {'id': id});
    final attempts = [
      (desktop, cookieHeader),
      if (cookieHeader.isNotEmpty) (desktop, ''),
      (card, ''),
    ];
    for (final (target, cookie) in attempts) {
      if (session.generation != generation || isRateLimited) return null;
      final isCard = target == card;
      try {
        final request = await _openRequest(_client.getUrl(target), generation);
        final referer = isCard
            ? Uri.https('card.weibo.com', '/article/m/show/id/$id')
            : Uri.https('weibo.com', '/ttarticle/x/m/show');
        request.headers
          ..set(HttpHeaders.userAgentHeader, userAgent)
          ..set(HttpHeaders.acceptHeader,
              isCard ? 'application/json' : 'application/json, text/plain, */*')
          ..set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage)
          ..set(HttpHeaders.refererHeader, referer.toString())
          ..set('X-Requested-With', 'XMLHttpRequest');
        _browserHeaders(request.headers, userAgent, target, referer);
        if (cookie.isNotEmpty) {
          request.headers.set(HttpHeaders.cookieHeader, cookie);
        }
        final response = await _closeRequest(request);
        if (cookie.isNotEmpty && session.generation == generation) {
          _checkArticleAuth(response, target, generation);
        }
        if (const {418, 429, 432}.contains(response.statusCode)) {
          _discardResponse(response);
          _coordinator.noteRateLimit(serverDelay(response));
          return null;
        }
        if (session.generation != generation || response.statusCode != 200) {
          _discardResponse(response);
        } else {
          final body = await _readBody(response, limit: 4 * 1024 * 1024);
          if (session.generation != generation) return null;
          final data = body == null ? null : articleDetailData(body);
          final content = data?['content'];
          if (data != null &&
              (articleDetailIsLocked(data) ||
                  (content is String &&
                      _hasReadableArticleContent(
                          dom.Element.tag('div')..innerHtml = content)))) {
            _coordinator.noteSuccess();
            return body;
          }
        }
      } on FormatException {
        // A gate can return HTML even for a JSON request.
      } on IOException {
        // The next public request may still succeed.
      } on TimeoutException {
        // Continue only while the original session is current.
      }
      if (_coordinator.isRateLimited) return null;
    }
    return null;
  }

  Future<Map<String, dynamic>> uploadPostPhoto(
    File photo,
    String token, {
    Uint8List? preparedBytes,
    String? preparedFormat,
  }) {
    if (token.isEmpty || token.contains(RegExp(r'[\r\n]'))) {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    return _post(
      Uri.https('m.weibo.cn', '/api/statuses/uploadPic'),
      {'st': token},
      photo: photo,
      preparedBytes: preparedBytes,
      preparedFormat: preparedFormat,
    );
  }

  Future<Map<String, dynamic>> uploadDesktopPostPhoto(
    File photo, {
    required String uid,
    bool original = true,
    Uint8List? preparedBytes,
    String? preparedFormat,
    int maxBytes = 25 * 1024 * 1024,
  }) async {
    if (session.site != WeiboSite.desktop) {
      throw const FeedException(Copy.actionsCannotBeSubmittedToThisAddress);
    }
    if (!RegExp(r'^[1-9]\d*$').hasMatch(uid)) {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    _checkOpen();
    final generation = session.generation;
    if (preparedBytes == null && await photo.length() >= maxBytes) {
      throw const FeedException(Copy.composerPhotoTooLarge);
    }
    final bytes = preparedBytes ?? await photo.readAsBytes();
    final extension = _uploadPhotoType(
      bytes,
      preparedFormat,
      maxBytes: maxBytes,
    );
    final mime = _photoUploadMime[extension]!;
    final (crc, rawMd5) = await decodeInBackground(
      bytes,
      _desktopPhotoDigests,
      large: bytes.length >= largeJsonThreshold,
    );
    if (!session.isReadyForRequests) await session.restore();
    _checkRestored(generation);
    final coordinator = _coordinator;
    await coordinator.acquire(
        priority: RequestPriority.write,
        source: session.site.name,
        checkCurrent: () => _checkGeneration(generation));
    try {
      _checkRestored(generation);
      final ori = original ? '1' : '0';
      final rawUri = Uri.https('picupload.weibo.com', '/interface/upload.php', {
        'file_source': '1',
        'cs': crc.toString(),
        'ent': 'miniblog',
        'appid': '339644097',
        'uid': uid,
        'raw_md5': rawMd5,
        'ori': ori,
        'mpos': '1',
        'nick': '0',
        'pri': 'null',
        'request_id': DateTime.now().millisecondsSinceEpoch.toString(),
        'file_size': bytes.length.toString(),
      });
      final (_, rawPid) = await _sendDesktopPhoto(
        rawUri,
        generation,
        bytes,
        contentType: 'application/octet-stream',
      );
      if (rawPid != null) {
        return {
          'ok': 1,
          'pic_id': rawPid,
          'channel': 'desktop',
          'endpoint': rawUri.path,
        };
      }

      _checkRestored(generation);
      coordinator.scheduler.check();
      final multipartUri = Uri.https(
        'picupload.weibo.com',
        '/interface/pic_upload.php',
        {
          'app': 'miniblog',
          's': 'json',
          'data': '1',
          'ori': ori,
          'mime': mime,
          'marks': '0',
          'logo': '',
        },
      );
      final boundary = 'weibo-${Random.secure().nextInt(1 << 32)}-'
          '${Random.secure().nextInt(1 << 32)}';
      final (status, pid) = await _sendDesktopPhoto(
        multipartUri,
        generation,
        bytes,
        contentType: 'multipart/form-data; boundary=$boundary',
        prefix: utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="pic1"; filename="photo.$extension"\r\n'
          'Content-Type: $mime\r\n\r\n',
        ),
        suffix: utf8.encode('\r\n--$boundary--\r\n'),
      );
      if (pid == null) {
        throw FeedException(
          Copy.composerPhotoUploadFailed,
          httpStatus: status,
          endpoint: multipartUri.path,
          source: DiagnosticSource.desktop.name,
        );
      }
      return {
        'ok': 1,
        'pic_id': pid,
        'channel': 'desktop',
        'endpoint': multipartUri.path,
      };
    } finally {
      coordinator.release();
      if (coordinator.isRateLimited) await coordinator.scheduler.persisted;
    }
  }

  Future<(int, String?)> _sendDesktopPhoto(
    Uri uri,
    int generation,
    Uint8List bytes, {
    required String contentType,
    List<int> prefix = const [],
    List<int> suffix = const [],
  }) async {
    const source = DiagnosticSource.desktop;
    final path = DiagnosticLog.sanitizePath(uri.path);
    final span = diagnostics?.begin(
      DiagnosticEvent.http,
      source: source,
      path: path,
    );
    final coordinator = _coordinator;
    HttpClientRequest? preparing;
    int? status;
    try {
      final snapshot = session.snapshot;
      final request = preparing = await _openRequest(
        _client.postUrl(uri),
        generation,
      );
      request.headers
        ..set(HttpHeaders.cookieHeader, snapshot.cookieHeader)
        ..set(HttpHeaders.userAgentHeader, snapshot.userAgent)
        ..set(HttpHeaders.refererHeader, WeiboSite.desktop.origin)
        ..set('Origin', 'https://weibo.com')
        ..set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*')
        ..set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage)
        ..set(HttpHeaders.contentTypeHeader, contentType);
      _browserHeaders(request.headers, snapshot.userAgent, uri,
          Uri.parse(WeiboSite.desktop.origin));
      request.contentLength = prefix.length + bytes.length + suffix.length;
      if (prefix.isNotEmpty) request.add(prefix);
      request.add(bytes);
      if (suffix.isNotEmpty) request.add(suffix);
      preparing = null;
      final response = await _closeRequest(request,
          timeout: photoUploadTimeout(
              prefix.length + bytes.length + suffix.length,
              minimum: _timeout));
      status = response.statusCode;
      if (_closed || generation != session.generation) {
        _discardResponse(response);
      }
      _checkGeneration(generation);
      final authStatus = status == 401 || _isRedirect(status);
      final hardRateStatus = _hardRateStatuses.contains(status);
      if (hardRateStatus) coordinator.noteRateLimit(serverDelay(response));
      final String body;
      if (authStatus || hardRateStatus) {
        _discardResponse(response);
        body = '';
      } else {
        body = await _readBody(response, limit: 1024 * 1024) ?? '';
        _checkGeneration(generation);
        await session.acceptResponseCookies(
          response.cookies,
          snapshot.generation,
        );
        _checkGeneration(generation);
      }
      final json = _desktopPhotoUploadJson(body);
      final authCode = status == 403 ? _writeAuthCode(json) : null;
      final code = authCode ??
          DiagnosticLog.numericCode(json?['errno']) ??
          DiagnosticLog.numericCode(json?['error_code']) ??
          DiagnosticLog.numericCode(json?['code']) ??
          DiagnosticLog.numericCode(json?['ok']);
      final needsSession = authStatus ||
          code == -100 ||
          (status == 403 && _writeAuthErrorCodes.contains(code)) ||
          _desktopPhotoLoginResponse.hasMatch(body.replaceAll(r'\/', '/'));
      final rateLimited = status == 403
          ? !needsSession
          : hardRateStatus ||
              restrictionCodes.contains(code) ||
              (json != null && restrictedResponse(json));
      if (needsSession) {
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(generation);
      }
      if (rateLimited && !hardRateStatus) {
        coordinator.noteRateLimit(serverDelay(response));
      }
      if (needsSession || rateLimited) {
        throw FeedException(
          Copy.composerPhotoUploadFailed,
          needsSession: needsSession,
          rateLimited: rateLimited,
          kind: rateLimited
              ? FeedErrorKind.rateLimited
              : FeedErrorKind.sessionExpired,
          httpStatus: status,
          weiboCode: code,
        );
      }
      final pid =
          status >= 200 && status < 300 ? _desktopPhotoUploadPid(json) : null;
      if (pid != null) coordinator.noteSuccess();
      span?.finish(
        pid == null ? DiagnosticOutcome.failed : DiagnosticOutcome.succeeded,
        http: status,
        code: code,
      );
      return (status, pid);
    } on FeedException catch (error) {
      span?.finish(
        error.rateLimited
            ? DiagnosticOutcome.rateLimited
            : error.needsSession
                ? DiagnosticOutcome.needsSession
                : DiagnosticOutcome.failed,
        http: status,
        code: error.weiboCode,
      );
      throw error.withContext(endpoint: path, source: source.name);
    } catch (error) {
      final errorType = DiagnosticLog.sanitizeErrorType('${error.runtimeType}');
      span?.finish(
        error is TimeoutException
            ? DiagnosticOutcome.timedOut
            : DiagnosticOutcome.failed,
        http: status,
        errorType: errorType,
      );
      throw FeedException(
        Copy.composerPhotoUploadFailed,
        kind: error is TimeoutException
            ? FeedErrorKind.timeout
            : error is IOException
                ? FeedErrorKind.network
                : FeedErrorKind.unknown,
        httpStatus: status,
        endpoint: path,
        source: source.name,
        errorType: errorType,
      );
    } finally {
      preparing?.abort();
    }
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
          '/ajax/statuses/createFavorites',
          '/ajax/statuses/destoryFavorites',
          '/ajax/statuses/setVote',
          '/ajax/statuses/cancelVote',
          '/ajax/comments/destroy',
          '/ajax/profile/createGroup',
          '/ajax/profile/updateGroup',
          '/ajax/profile/destroyGroup',
          '/ajax/profile/updateGroupOrder',
          '/ajax/profile/setGroup',
        }.contains(uri.path)) {
      throw const FeedException(Copy.thisAddressIsOutsideTheCurrentWeibo);
    }
    return _post(uri, const {}, jsonFields: fields, beforeSend: beforeSend);
  }

  Future<Map<String, dynamic>> _post(
    Uri uri,
    Map<String, String> fields, {
    File? photo,
    Uint8List? preparedBytes,
    String? preparedFormat,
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
                  '/ajax/statuses/createFavorites',
                  '/ajax/statuses/destoryFavorites',
                  '/ajax/statuses/setVote',
                  '/ajax/statuses/cancelVote',
                  '/ajax/comments/destroy',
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
                  '/ajax/profile/createGroup',
                  '/ajax/profile/updateGroup',
                  '/ajax/profile/destroyGroup',
                  '/ajax/profile/updateGroupOrder',
                  '/ajax/profile/setGroup',
                }.contains(uri.path)
            : (isWeiboApiUri(uri) ||
                    (uri.scheme == 'https' &&
                        uri.host == 'm.weibo.cn' &&
                        uri.port == 443 &&
                        uri.userInfo.isEmpty &&
                        !uri.hasQuery &&
                        !uri.hasFragment &&
                        const {'/profile/delMyblog', '/comments/destroy'}
                            .contains(uri.path))) &&
                const {
                  '/profile/delMyblog',
                  '/comments/destroy',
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
    late final coordinator = _coordinator;
    var acquired = false;
    var submitted = false;
    final diagSource =
        desktop ? DiagnosticSource.desktop : DiagnosticSource.mobile;
    final safePath = DiagnosticLog.sanitizePath(uri.path);
    int? http;
    final span = diagnostics?.begin(
      DiagnosticEvent.http,
      source: diagSource,
      path: safePath,
    );
    final boundary = photo == null
        ? null
        : 'weibo-${Random.secure().nextInt(1 << 32)}-${Random.secure().nextInt(1 << 32)}';
    final chatUpload = uri.path == '/api/chat/upload';
    HttpClientRequest? preparing;
    int? photoSize;
    String? composerPhotoFormat;
    Uint8List? staticJpeg;
    try {
      if (photo != null && preparedBytes != null) {
        composerPhotoFormat = _uploadPhotoType(preparedBytes, preparedFormat,
            maxBytes: OriginalPostDraft.maxPhotoBytes);
        photoSize = preparedBytes.length;
        staticJpeg = preparedBytes;
      } else if (photo != null) {
        try {
          final prepared =
              await OriginalPostDraftStore.inspectUploadPhoto(photo);
          photoSize = prepared.size;
          composerPhotoFormat = prepared.format;
          staticJpeg = prepared.still;
        } on FeedException catch (error) {
          if (chatUpload) {
            throw FeedException(
              error.displayMessage == Copy.composerPhotoTooLarge
                  ? Copy.chatPhotoTooLarge
                  : Copy.chatPhotoUnsupported,
            );
          }
          rethrow;
        }
        if (chatUpload &&
            !const {'jpg', 'jpeg', 'png', 'gif'}
                .contains(composerPhotoFormat)) {
          throw const FeedException(Copy.chatPhotoUnsupported);
        }
        if (PhotoExifSettings.enabled.value) {
          final rawBytes = staticJpeg ?? await photo.readAsBytes();
          try {
            final stripped = stripImageExifStrict(rawBytes);
            staticJpeg = stripped;
            photoSize = stripped.length;
          } on FormatException {
            throw FeedException(
              chatUpload
                  ? Copy.chatPhotoUnsupported
                  : Copy.composerUnsupportedPhoto,
            );
          }
        }
      }
      if (!session.isReadyForRequests) await session.restore();
      _checkRestored(generation);
      await coordinator.acquire(
          priority: RequestPriority.write,
          source: session.site.name,
          checkCurrent: () => _checkGeneration(generation));
      acquired = true;
      _checkRestored(generation);
      final snapshot = session.snapshot;
      final request =
          preparing = await _openRequest(_client.postUrl(uri), generation);
      coordinator.scheduler.check();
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
      _browserHeaders(request.headers, snapshot.userAgent, uri,
          Uri.parse(session.site.origin));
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
          final mime = _photoUploadMime[extension] ??
              (throw const FeedException(Copy.composerUnsupportedPhoto));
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
      final response = await _closeRequest(request,
          timeout: photo != null
              ? photoUploadTimeout(photoSize ?? 0, minimum: _timeout)
              : null);
      http = response.statusCode;
      if (_hardRateStatuses.contains(http)) {
        coordinator.noteRateLimit(serverDelay(response));
      }
      if (generation != session.generation || _isRedirect(http)) {
        _discardResponse(response);
        if (generation != session.generation) {
          throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
        }
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(generation);
        return decodeWeiboWriteJson(http, '',
            endpoint: safePath, source: diagSource.name);
      }
      final body = (await _readBody(response))!;
      if (generation != session.generation) {
        throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
      }
      await session.acceptResponseCookies(
          response.cookies, snapshot.generation);
      if (generation != session.generation)
        throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
      if (http == 401) {
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(generation);
      }
      if (http == 403) {
        final authCode = _writeAuthCodeFromBody(body);
        if (authCode != null) {
          coordinator.invalidateIdentityCache();
          session.reportAuthenticationRejection(generation);
          throw FeedException(Copy.unableToConfirmTheResultRefreshBefore,
              needsSession: true,
              rateLimited: false,
              kind: FeedErrorKind.sessionExpired,
              httpStatus: http,
              weiboCode: authCode,
              endpoint: safePath,
              source: diagSource.name);
        }
        coordinator.noteRateLimit(serverDelay(response));
      }
      final json = decodeWeiboWriteJson(http, body,
          endpoint: safePath, source: diagSource.name);
      if (json['ok'] == -100 || json['ok'] == '-100') {
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(generation);
      } else if (json['ok'] == 1 || json['ok'] == true) {
        coordinator.noteSuccess();
      }
      final code = DiagnosticLog.numericCode(json['errno']) ??
          DiagnosticLog.numericCode(json['error_code']) ??
          DiagnosticLog.numericCode(json['ok']);
      final rateLimited = restrictedResponse(json);
      if (rateLimited) coordinator.noteRateLimit(serverDelay(response));
      span?.finish(
        switch (json['ok']) {
          -100 || '-100' => DiagnosticOutcome.needsSession,
          _ when rateLimited => DiagnosticOutcome.rateLimited,
          1 || true || null => DiagnosticOutcome.succeeded,
          _ => DiagnosticOutcome.failed,
        },
        http: http,
        code: code,
      );
      return json;
    } on FeedException catch (error) {
      // HTTP limits were handled above, after inspecting the body for 403.
      if (acquired &&
          error.rateLimited &&
          !coordinator.isRateLimited &&
          !_rateLimitStatuses.contains(http)) {
        coordinator.noteRateLimit();
      }
      final enriched =
          error.withContext(endpoint: safePath, source: diagSource.name);
      span?.finish(
        enriched.rateLimited
            ? DiagnosticOutcome.rateLimited
            : enriched.needsSession
                ? DiagnosticOutcome.needsSession
                : DiagnosticOutcome.failed,
        http: enriched.httpStatus ?? http,
        code: enriched.weiboCode,
        errorType: enriched.errorType,
      );
      if (identical(enriched, error)) rethrow;
      throw enriched;
    } catch (e) {
      // Never automatically retry a write: the server may already have accepted it.
      final errType =
          DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ?? 'Error';
      span?.finish(
        e is TimeoutException
            ? DiagnosticOutcome.timedOut
            : DiagnosticOutcome.failed,
        http: http,
        errorType: errType,
      );
      throw FeedException(
        submitted
            ? Copy.unableToConfirmTheResultRefreshBefore
            : Copy.unableToConnectToWeiboTheAction,
        kind: e is TimeoutException
            ? FeedErrorKind.timeout
            : e is SocketException ||
                    e is HandshakeException ||
                    e is HttpException
                ? FeedErrorKind.network
                : FeedErrorKind.unknown,
        httpStatus: http,
        endpoint: safePath,
        source: diagSource.name,
        errorType: errType,
      );
    } finally {
      preparing?.abort();
      if (acquired) {
        coordinator.release();
        if (coordinator.isRateLimited) await coordinator.scheduler.persisted;
      }
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _client.close(force: true);
  }
}

Map<String, dynamic> _decodeResponse(
        (int, String, String?, String?) response) =>
    decodeWeiboJson(response.$1, response.$2,
        endpoint: response.$3, source: response.$4);

Map<String, dynamic> decodeWeiboJson(
  int status,
  String body, {
  String? endpoint,
  String? source,
}) {
  final safeEndpoint = DiagnosticLog.sanitizePath(endpoint);
  if (status != 200) {
    final rateLimited = _rateLimitStatuses.contains(status);
    final needsSession =
        (status >= 300 && status < 400) || status == 401 || status == 403;
    final kind = switch (status) {
      403 || 418 || 429 || 432 => FeedErrorKind.rateLimited,
      401 || >= 300 && < 400 => FeedErrorKind.sessionExpired,
      _ => FeedErrorKind.serverError,
    };
    final copy = switch (status) {
      403 || 418 || 429 || 432 => Copy.weiboRateLimitedTryAgainLater,
      401 || >= 300 && < 400 => Copy.yourWebSessionHasExpiredPleaseLog,
      >= 500 => Copy.weiboServerErrorTryAgainLater,
      _ => Copy.networkRequestFailedTryAgainOrCheck,
    };
    throw FeedException(
      copy,
      needsSession: needsSession,
      rateLimited: rateLimited,
      kind: kind,
      httpStatus: status,
      endpoint: safeEndpoint,
      source: source,
    );
  }
  try {
    final json = jsonDecode(body);
    if (json is! Map<String, dynamic>) {
      throw FeedException(
        Copy.unexpectedResponseFormatExpectedAJsonObject,
        kind: FeedErrorKind.invalidResponse,
        httpStatus: status,
        endpoint: safeEndpoint,
        source: source,
      );
    }
    return json;
  } on FormatException catch (e) {
    throw FeedException(
      Copy.aWebpageWasReturnedOpenTheLogin,
      needsSession: true,
      rateLimited: true,
      kind: FeedErrorKind.wafChallenge,
      httpStatus: status,
      endpoint: safeEndpoint,
      source: source,
      errorType: DiagnosticLog.sanitizeErrorType('${e.runtimeType}'),
    );
  }
}

// A malformed/failed HTTP response does not prove a submitted write failed.
Map<String, dynamic> decodeWeiboWriteJson(
  int status,
  String body, {
  String? endpoint,
  String? source,
}) {
  try {
    return decodeWeiboJson(status, body, endpoint: endpoint, source: source);
  } on FeedException catch (error) {
    throw FeedException(
      Copy.unableToConfirmTheResultRefreshBefore,
      needsSession: error.needsSession,
      rateLimited: error.rateLimited,
      kind: error.kind,
      httpStatus: error.httpStatus,
      weiboCode: error.weiboCode,
      endpoint: error.endpoint,
      source: error.source,
      errorType: error.errorType,
    );
  }
}
