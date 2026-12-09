import '../performance/background_work.dart';
import '../l10n/copy.dart';

import 'dart:async';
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

class WeiboTransport {
  WeiboTransport(this.session, {this.diagnostics});

  final DiagnosticLog? diagnostics;

  final WebSession session;
  int? lastStatusCode;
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
  }) async {
    if (!isWeiboApiUri(uri, site: session.site)) {
      throw const FeedException(Copy.thisAddressIsOutsideTheCurrentWeibo);
    }
    lastStatusCode = null;
    final generation = session.generation;
    int? http;
    var decoding = false;
    int? requestGeneration;
    HttpClientRequest? configuring;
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
      if (restoreSession) await session.restore();
      _checkGeneration(generation);
      if (session.restoreFailed)
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      final snapshot = session.snapshot;
      requestGeneration = snapshot.generation;
      final request =
          configuring = await _openRequest(_client.getUrl(uri), generation);
      request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
      request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set('Referer', session.site.origin);
      request.headers.set('X-Requested-With', 'XMLHttpRequest');
      if (snapshot.xsrfToken != null)
        request.headers.set('X-XSRF-TOKEN', snapshot.xsrfToken!);
      configuring = null;
      final response = await _closeRequest(request);
      http = response.statusCode;
      lastStatusCode = http;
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
        session.reportAuthenticationRejection(snapshot.generation);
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
      if (http == 401 && requestGeneration != null) {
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
    final target = uri.removeFragment();
    try {
      await session.restore();
      _checkGeneration(generation);
      if (session.restoreFailed) {
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      }
      final snapshot = session.snapshot;
      final request = await _openRequest(_client.getUrl(target), generation);
      request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
      request.headers
          .set(HttpHeaders.userAgentHeader, WeiboSite.desktopUserAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'text/html');
      request.headers.set(HttpHeaders.refererHeader, 'https://s.weibo.com/');
      final response = await _closeRequest(request);
      final status = response.statusCode;
      if (session.generation != generation || status != 200) {
        _discardResponse(response);
        _checkGeneration(generation);
        final location = _isRedirect(status)
            ? Uri.tryParse(
                response.headers.value(HttpHeaders.locationHeader) ?? '')
            : null;
        if (status == 401 ||
            (location != null &&
                target.resolveUri(location).host == 'passport.weibo.com')) {
          throw const FeedException(Copy.logInToContinue, needsSession: true);
        }
        throw const FeedException(Copy.searchFailedCheckYourConnectionAndTry);
      }
      final body = await _readBody(response, limit: 4 * 1024 * 1024);
      _checkGeneration(generation);
      if (body == null || body.isEmpty) {
        throw const FeedException(Copy.unableToReadSearchResultsTryAgain);
      }
      return body;
    } on FeedException {
      rethrow;
    } on TimeoutException {
      throw const FeedException(Copy.requestTimedOutCheckYourConnectionAnd);
    } catch (_) {
      throw const FeedException(Copy.searchFailedCheckYourConnectionAndTry);
    }
  }

  /// Read only the official article document, without forwarding credentials
  /// to a redirected host or updating the saved API session.
  Future<String?> getArticleHtml(Uri uri) async {
    final id = articleIdFromUrl(uri);
    if (id == null || session.site != WeiboSite.desktop) return null;
    final generation = session.generation;
    if (!await session.restore() ||
        session.generation != generation ||
        session.restoreFailed) return null;
    final snapshot = session.snapshot;

    var target = uri.removeFragment();
    for (var redirects = 0; redirects <= 2; redirects++) {
      if (session.generation != generation) return null;
      final request = await _openRequest(_client.getUrl(target), generation);
      request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'text/html');
      if (target.host == session.site.host &&
          snapshot.cookieHeader.isNotEmpty) {
        request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
      }
      final response = await _closeRequest(request);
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
      return session.generation == generation ? body : null;
    }
    return null;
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
          '/ajax/statuses/modify',
          '/ajax/statuses/update',
          '/ajax/statuses/modifyVisible',
        }.contains(uri.path);
    final generation = session.generation;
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
      await session.restore();
      final snapshot = session.snapshot;
      if (generation != snapshot.generation)
        throw const FeedException(Copy.yourLoginHasChangedTryAgain2);
      if (session.restoreFailed) {
        throw const FeedException(Copy.unableToReadYourSavedLoginTry);
      }
      final request =
          preparing = await _openRequest(_client.postUrl(uri), generation);
      request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
      request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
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
              : Uri(queryParameters: fields).query,
        );
      }
      preparing = null;
      final response = await _closeRequest(request);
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
        session.reportAuthenticationRejection(generation);
      }
      final json = decodeWeiboWriteJson(response.statusCode, body);
      if (json['ok'] == -100 || json['ok'] == '-100') {
        session.reportAuthenticationRejection(generation);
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
    }
  }

  void close() => _client.close(force: true);
}

Map<String, dynamic> _decodeResponse((int, String) response) =>
    decodeWeiboJson(response.$1, response.$2);

Map<String, dynamic> decodeWeiboJson(int status, String body) {
  if (status != 200) {
    throw FeedException(
      Copy.networkRequestFailedTryAgainOrCheck,
      needsSession:
          (status >= 300 && status < 400) || [401, 403, 418].contains(status),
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
    );
  }
}
