/// Session-authenticated Weibo writes (form, JSON and multipart photo posts).
/// Writes are never retried automatically: the server may have accepted them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Uint8List;

import '../../detail/original_post_draft.dart';
import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../settings/photo_exif_settings.dart';
import '../request_scheduler.dart';
import '../weibo_site.dart';
import 'photo_upload_support.dart';
import 'transport_connection.dart';
import 'transport_policy.dart';
import 'weibo_json_codec.dart';

extension TransportWrites on TransportConnection {
  /// Submits a write whose [uri] the caller has already allowlisted.
  /// [formEncoded] selects urlencoded over JSON bodies for non-photo posts.
  Future<Map<String, dynamic>> submitWrite(
    Uri uri,
    Map<String, String> fields, {
    required bool formEncoded,
    File? photo,
    Uint8List? preparedBytes,
    String? preparedFormat,
    Map<String, dynamic>? jsonFields,
    void Function()? beforeSend,
  }) async {
    final desktop = session.site == WeiboSite.desktop;
    final generation = session.generation;
    late final coordinator = this.coordinator;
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
    final chatUpload = uri.path == '/api/chat/upload';
    HttpClientRequest? preparing;
    int? photoSize;
    String? composerPhotoFormat;
    Uint8List? staticJpeg;
    String? boundary;
    try {
      if (photo != null && preparedBytes != null) {
        composerPhotoFormat = uploadPhotoType(preparedBytes, preparedFormat,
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
        if (chatUpload && !chatPhotoFormats.contains(composerPhotoFormat)) {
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
      checkRestored(generation);
      await coordinator.acquire(
          priority: RequestPriority.write,
          source: session.site.name,
          checkCurrent: () => checkGeneration(generation));
      acquired = true;
      checkRestored(generation);
      boundary = photo == null ? null : nextMultipartBoundary();
      final snapshot = session.snapshot;
      final request =
          preparing = await openRequest(client.postUrl(uri), generation);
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
      applyBrowserHeaders(
          request.headers, snapshot.userAgent, uri, siteOriginUri(session.site));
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
          if (chatUpload && !chatPhotoFormats.contains(extension))
            throw const FeedException(Copy.chatPhotoUnsupported);
          final mime = photoUploadMime[extension] ??
              (throw const FeedException(Copy.composerUnsupportedPhoto));
          final headerBuf = StringBuffer();
          if (!chatUpload) {
            headerBuf
              ..write('--')
              ..write(boundary)
              ..write('\r\nContent-Disposition: form-data; name="type"\r\n\r\n')
              ..write(fields['type'] ?? 'json')
              ..write('\r\n');
          }
          fields.forEach((key, value) {
            if (!chatUpload && key == 'type') return;
            headerBuf
              ..write('--')
              ..write(boundary)
              ..write('\r\nContent-Disposition: form-data; name="')
              ..write(key)
              ..write('"\r\n\r\n')
              ..write(value)
              ..write('\r\n');
          });
          headerBuf
            ..write('--')
            ..write(boundary)
            ..write('\r\nContent-Disposition: form-data; name="')
            ..write(chatUpload ? 'file' : 'pic')
            ..write('"; filename="photo.')
            ..write(extension)
            ..write('"\r\nContent-Type: ')
            ..write(mime)
            ..write('\r\n\r\n');
          final prefix = utf8.encode(headerBuf.toString());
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
              : (fields.isEmpty && (jsonFields == null || jsonFields.isEmpty))
                  ? ''
                  : Uri(
                      queryParameters: fields.isNotEmpty
                          ? fields
                          : {
                              for (final entry in jsonFields!.entries)
                                entry.key: '${entry.value}',
                            },
                    ).query,
        );
      }
      preparing = null;
      final response = await closeRequest(request,
          timeout: photo != null
              ? transportPhotoUploadTimeout(photoSize ?? 0,
                  minimum: transportRequestTimeout)
              : null);
      http = response.statusCode;
      final noted = coordinator.scheduler.observeHttpLimit(response);
      if (noted && (http < 200 || http >= 300)) {
        discardResponse(response);
        if (generation != session.generation) {
          throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
        }
        throw FeedException(Copy.unableToConfirmTheResultRefreshBefore,
            rateLimited: true,
            kind: FeedErrorKind.rateLimited,
            httpStatus: http);
      }
      if (generation != session.generation || isRedirectStatus(http)) {
        discardResponse(response);
        if (generation != session.generation) {
          throw const FeedException(Copy.yourLoginHasChangedRefreshToCheck2);
        }
        coordinator.invalidateIdentityCache();
        session.reportAuthenticationRejection(generation);
        return decodeWeiboWriteJson(http, '',
            endpoint: safePath, source: diagSource.name);
      }
      final body = (await readBody(response))!;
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
        final authCode = writeAuthCodeFromBody(body);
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
        coordinator.noteRateLimit(null, true);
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
      if (rateLimited && !noted) coordinator.noteRateLimit(null, true);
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
          !rateLimitStatuses.contains(http)) {
        coordinator.noteRateLimit(null, true);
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
}
