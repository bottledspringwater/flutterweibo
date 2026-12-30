/// Desktop composer photo upload through picupload.weibo.com: raw upload
/// first, multipart fallback, with auth/rate-limit classification.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Uint8List;

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/background_work.dart';
import '../../performance/fast_patterns.dart';
import '../request_scheduler.dart';
import '../weibo_site.dart';
import 'photo_upload_support.dart';
import 'transport_connection.dart';
import 'transport_policy.dart';

extension TransportDesktopPhotoUpload on TransportConnection {
  Future<Map<String, dynamic>> uploadDesktopPhoto(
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
    if (!isPositiveNumericId(uid)) {
      throw const FeedException(Copy.logInToContinue, needsSession: true);
    }
    checkOpen();
    final generation = session.generation;
    if (preparedBytes == null && await photo.length() >= maxBytes) {
      throw const FeedException(Copy.composerPhotoTooLarge);
    }
    final bytes = preparedBytes ?? await photo.readAsBytes();
    final extension = uploadPhotoType(
      bytes,
      preparedFormat,
      maxBytes: maxBytes,
    );
    final mime = photoUploadMime[extension]!;
    final (crc, rawMd5) = await decodeInBackground(
      bytes,
      desktopPhotoDigests,
      large: bytes.length >= largeJsonThreshold,
    );
    if (!session.isReadyForRequests) await session.restore();
    checkRestored(generation);
    final coordinator = this.coordinator;
    await coordinator.acquire(
        priority: RequestPriority.write,
        source: session.site.name,
        checkCurrent: () => checkGeneration(generation));
    try {
      checkRestored(generation);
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

      checkRestored(generation);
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
      final boundary = nextMultipartBoundary();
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
    final coordinator = this.coordinator;
    HttpClientRequest? preparing;
    int? status;
    try {
      final snapshot = session.snapshot;
      final request = preparing = await openRequest(
        client.postUrl(uri),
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
      applyBrowserHeaders(request.headers, snapshot.userAgent, uri,
          siteOriginUri(WeiboSite.desktop));
      request.contentLength = prefix.length + bytes.length + suffix.length;
      coordinator.scheduler.check();
      if (prefix.isNotEmpty) request.add(prefix);
      request.add(bytes);
      if (suffix.isNotEmpty) request.add(suffix);
      preparing = null;
      final response = await closeRequest(request,
          timeout: transportPhotoUploadTimeout(
              prefix.length + bytes.length + suffix.length,
              minimum: transportRequestTimeout));
      status = response.statusCode;
      if (closed || generation != session.generation) {
        discardResponse(response);
      }
      checkGeneration(generation);
      final noted = coordinator.scheduler.observeHttpLimit(response);
      final hardRateStatus = noted && (status < 200 || status >= 300);
      final authStatus =
          !hardRateStatus && (status == 401 || isRedirectStatus(status));
      final String body;
      if (authStatus || hardRateStatus) {
        discardResponse(response);
        body = '';
      } else {
        body = await readBody(response, limit: 1024 * 1024) ?? '';
        checkGeneration(generation);
        await session.acceptResponseCookies(
          response.cookies,
          snapshot.generation,
        );
        checkGeneration(generation);
      }
      final json = desktopPhotoUploadJson(body);
      final authCode = status == 403 ? writeAuthCode(json) : null;
      final code = authCode ??
          DiagnosticLog.numericCode(json?['errno']) ??
          DiagnosticLog.numericCode(json?['error_code']) ??
          DiagnosticLog.numericCode(json?['code']) ??
          DiagnosticLog.numericCode(json?['ok']);
      final needsSession = authStatus ||
          code == -100 ||
          (status == 403 && writeAuthErrorCodes.contains(code)) ||
          (body.isNotEmpty &&
              desktopPhotoLoginResponse.hasMatch(
                  body.contains(r'\/') ? body.replaceAll(r'\/', '/') : body));
      final rateLimited = status == 403
          ? !needsSession
          : hardRateStatus ||
              restrictionCodes.contains(code) ||
              (json != null && restrictedResponse(json));
      if (needsSession) {
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(generation);
      }
      if (rateLimited && !noted) {
        coordinator.noteRateLimit(null, true);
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
          status >= 200 && status < 300 ? desktopPhotoUploadPid(json) : null;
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
}
