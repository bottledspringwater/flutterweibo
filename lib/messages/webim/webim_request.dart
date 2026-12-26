import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../session/request_scheduler.dart';
import '../../session/weibo_site.dart';
import 'webim_ack.dart';
import 'webim_authority.dart';
import 'webim_transport.dart';
import 'webim_models.dart';

const _maxResponseBytes = 8 * 1024 * 1024;
const _throttleStatuses = {418, 429, 432};

/// Wraps one transport operation in a diagnostic span.
Future<T> webImOperation<T>(DiagnosticLog diagnostics, DiagnosticEvent event,
    Future<T> Function() action) async {
  final span = diagnostics.begin(event, source: DiagnosticSource.desktop);
  try {
    final result = await action();
    span.finish(DiagnosticOutcome.succeeded);
    return result;
  } on FeedException catch (error) {
    span.finish(
      error.rateLimited
          ? DiagnosticOutcome.rateLimited
          : error.needsSession
              ? DiagnosticOutcome.needsSession
              : DiagnosticOutcome.failed,
      path: error.endpoint,
      http: error.httpStatus,
      code: error.weiboCode,
      errorType: error.errorType,
    );
    rethrow;
  } catch (e) {
    span.finish(
      e is TimeoutException
          ? DiagnosticOutcome.timedOut
          : DiagnosticOutcome.failed,
      errorType: DiagnosticLog.sanitizeErrorType('${e.runtimeType}'),
    );
    rethrow;
  }
}

/// Sends exactly one WebIM HTTP request (never retried) with same-origin
/// browser headers, and classifies the response.
class WebImRequestExecutor {
  WebImRequestExecutor({
    required this.authority,
    required this.client,
    required this.diagnostics,
  });

  final WebImAuthority authority;
  final HttpClient client;
  final DiagnosticLog diagnostics;

  Future<Map<String, dynamic>> request(
    WebImContext context,
    Uri uri, {
    Map<String, String>? fields,
    List<int>? multipart,
    String? boundary,
    bool intermediate = false,
  }) async {
    final session = authority.session;
    final write = fields != null || multipart != null;
    final safePath = DiagnosticLog.sanitizePath(uri.path);
    final httpSpan = diagnostics.begin(
      DiagnosticEvent.http,
      source: DiagnosticSource.webim,
      path: safePath,
    );
    HttpClientRequest? request;
    int? httpStatus;
    var submitted = false;
    final gate = session.requests;
    var acquired = false;
    try {
      await gate.acquire(
          checkCurrent: () =>
              authority.current(context.uid, context.generation),
          source: "webim",
          priority: write ? RequestPriority.write : RequestPriority.visible);
      acquired = true;

      await authority.guard(context, uri);
      gate.check();
      request = await (write ? client.postUrl(uri) : client.getUrl(uri))
          .timeout(webImTimeout);
      // In particular, opening a socket must not allow a switched account's
      // pending POST to send either its old credentials or its private body.
      await authority.guard(context, uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.cookieHeader, context.jar.header);
      request.headers.set(HttpHeaders.userAgentHeader, context.userAgent);
      request.headers
          .set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
      request.headers
          .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
      request.headers
          .set(HttpHeaders.refererHeader, webImChatReferer.toString());
      if (write) {
        request.headers.set('Origin', 'https://api.weibo.com');
      }
      WeiboSite.applyBrowserFetchHeaders(request.headers,
          userAgent: context.userAgent,
          target: uri,
          referer: webImChatReferer,
          isNavigation: false);
      request.headers.set('X-Requested-With', 'XMLHttpRequest');
      await authority.guard(context, uri);
      // HttpClient can transmit buffered bytes before close() is called.
      gate.check();
      submitted = write;
      if (multipart != null) {
        request.headers.set(HttpHeaders.contentTypeHeader,
            'multipart/form-data; boundary=$boundary');
        request.contentLength = multipart.length;
        request.add(multipart);
      } else if (fields != null) {
        request.headers.set(HttpHeaders.contentTypeHeader,
            'application/x-www-form-urlencoded; charset=UTF-8');
        request.write(Uri(queryParameters: fields).query);
      }
      // There is intentionally no automatic retry at any stage.
      final response = await request.close().timeout(webImTimeout);
      httpStatus = response.statusCode;
      final authRejected = httpStatus == 401 ||
          (!write && httpStatus == 403) ||
          (httpStatus >= 300 && httpStatus < 400);
      if (_throttleStatuses.contains(httpStatus)) {
        gate.noteRateLimit(serverDelay(response));
        authority.cachedIdentity = null;
      } else if (authRejected) {
        authority.cachedIdentity = null;
        session.reportAuthenticationRejection(context.generation);
      }
      await authority.guard(context, uri);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(webImTimeout)) {
        if (bytes.length + chunk.length > _maxResponseBytes) {
          throw const FormatException();
        }
        bytes.add(chunk);
      }
      await authority.guard(context, uri);
      if (response.statusCode != 200) {
        _throwForStatus(context, response, bytes,
            write: write, authRejected: authRejected, safePath: safePath);
      }
      final decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (decoded is! Map<String, dynamic> ||
          (decoded.isEmpty && !intermediate)) {
        throw const FormatException();
      }
      if (restrictedResponse(decoded, webIm: true)) {
        gate.noteRateLimit(serverDelay(response));
        authority.cachedIdentity = null;
        throw FeedException(Copy.weiboRateLimitedTryAgainLater,
            rateLimited: true,
            httpStatus: httpStatus,
            weiboCode: DiagnosticLog.numericCode(
                decoded['error_code'] ?? decoded['errno']),
            kind: FeedErrorKind.rateLimited);
      }
      if (write &&
          WebImPaths.messageActionPaths.contains(uri.path) &&
          webImMessageActionRejected(decoded)) {
        httpSpan.finish(DiagnosticOutcome.failed,
            http: httpStatus,
            code: DiagnosticLog.numericCode(decoded['error_code']));
        return decoded;
      }
      if (decoded['error'] != null || decoded['error_code'] != null) {
        final code = DiagnosticLog.numericCode(decoded['error_code']) ??
            DiagnosticLog.numericCode(decoded['errno']);
        if (code != null && webImAuthErrorCodes.contains(code)) {
          authority.cachedIdentity = null;
          session.reportAuthenticationRejection(context.generation);
          throw FeedException(Copy.logInToContinue,
              needsSession: true,
              kind: FeedErrorKind.sessionExpired,
              httpStatus: httpStatus,
              weiboCode: code,
              endpoint: safePath,
              source: 'webim');
        }
        throw FeedException(
          Copy.unableToLoadConversations,
          kind: FeedErrorKind.invalidResponse,
          httpStatus: httpStatus,
          weiboCode: code,
          endpoint: safePath,
          source: 'webim',
        );
      }
      gate.noteSuccess();
      httpSpan.finish(DiagnosticOutcome.succeeded, http: httpStatus);
      return decoded;
    } on FeedException catch (error) {
      request?.abort();
      final enriched = error.withContext(endpoint: safePath, source: 'webim');
      httpSpan.finish(
        enriched.rateLimited
            ? DiagnosticOutcome.rateLimited
            : enriched.needsSession
                ? DiagnosticOutcome.needsSession
                : enriched.effectiveKind == FeedErrorKind.serverError
                    ? DiagnosticOutcome.serverError
                    : DiagnosticOutcome.failed,
        http: enriched.httpStatus ?? httpStatus,
        code: enriched.weiboCode,
        reason: switch (enriched.effectiveKind) {
          FeedErrorKind.rateLimited => DiagnosticReason.rateLimited,
          FeedErrorKind.wafChallenge => DiagnosticReason.wafChallenge,
          FeedErrorKind.sessionExpired => DiagnosticReason.sessionExpired,
          FeedErrorKind.serverError => DiagnosticReason.serverError,
          FeedErrorKind.invalidResponse => DiagnosticReason.invalidResponse,
          _ => DiagnosticReason.unknown,
        },
        stage: DiagnosticStage.response,
        errorType: enriched.errorType,
      );
      if (submitted) throw webImUnconfirmedFrom(enriched);
      if (identical(enriched, error)) rethrow;
      throw enriched;
    } on FormatException catch (e) {
      request?.abort();
      final errType = DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ??
          'FormatException';
      httpSpan.finish(
        DiagnosticOutcome.parseError,
        http: httpStatus,
        reason: DiagnosticReason.parseError,
        stage: DiagnosticStage.decode,
        errorType: errType,
      );
      final failure = FeedException(
        Copy.unableToParseResponseTryAgain,
        kind: FeedErrorKind.parseError,
        httpStatus: httpStatus,
        endpoint: safePath,
        source: 'webim',
        errorType: errType,
      );
      throw submitted ? webImUnconfirmedFrom(failure) : failure;
    } on TimeoutException catch (e) {
      request?.abort();
      final errType = DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ??
          'TimeoutException';
      httpSpan.finish(
        DiagnosticOutcome.timedOut,
        http: httpStatus,
        reason: DiagnosticReason.timeout,
        stage: DiagnosticStage.request,
        errorType: errType,
      );
      final failure = FeedException(
        Copy.requestTimedOutCheckYourConnectionAnd,
        kind: FeedErrorKind.timeout,
        httpStatus: httpStatus,
        endpoint: safePath,
        source: 'webim',
        errorType: errType,
      );
      throw submitted ? webImUnconfirmedFrom(failure) : failure;
    } catch (e) {
      request?.abort();
      final errType =
          DiagnosticLog.sanitizeErrorType('${e.runtimeType}') ?? 'Error';
      httpSpan.finish(
        DiagnosticOutcome.failed,
        http: httpStatus,
        reason: DiagnosticReason.network,
        stage: DiagnosticStage.request,
        errorType: errType,
      );
      final failure = FeedException(
        Copy.unableToConnectToWeiboCheckYour,
        kind: FeedErrorKind.network,
        httpStatus: httpStatus,
        endpoint: safePath,
        source: 'webim',
        errorType: errType,
      );
      throw submitted ? webImUnconfirmedFrom(failure) : failure;
    } finally {
      if (acquired) {
        gate.release();
        if (gate.isRateLimited) await gate.persisted;
      }
    }
  }

  /// Classifies a non-200 response; always throws.
  Never _throwForStatus(
    WebImContext context,
    HttpClientResponse response,
    BytesBuilder bytes, {
    required bool write,
    required bool authRejected,
    required String? safePath,
  }) {
    final session = authority.session;
    final gate = session.requests;
    final status = response.statusCode;
    final writeForbidden = write && status == 403;
    if (writeForbidden) {
      int? code;
      try {
        final decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
        if (decoded is Map<String, dynamic>) {
          code = DiagnosticLog.numericCode(decoded['error_code']) ??
              DiagnosticLog.numericCode(decoded['errno']) ??
              DiagnosticLog.numericCode(decoded['ok']);
        }
      } on FormatException {
        // Treat unreadable 403 responses as challenges.
      }
      authority.cachedIdentity = null;
      if (code != null && webImAuthErrorCodes.contains(code)) {
        session.reportAuthenticationRejection(context.generation);
        throw FeedException(Copy.aWebpageWasReturnedOpenTheLogin,
            needsSession: true,
            rateLimited: false,
            kind: FeedErrorKind.sessionExpired,
            httpStatus: status,
            weiboCode: code,
            endpoint: safePath,
            source: 'webim');
      }
      gate.noteRateLimit(serverDelay(response));
    }
    if (_throttleStatuses.contains(status)) {
      throw FeedException(
        Copy.weiboRateLimitedTryAgainLater,
        rateLimited: true,
        kind: FeedErrorKind.rateLimited,
        httpStatus: status,
        endpoint: safePath,
        source: 'webim',
      );
    }
    if (status >= 500) {
      throw FeedException(
        Copy.weiboServerErrorTryAgainLater,
        kind: FeedErrorKind.serverError,
        httpStatus: status,
        endpoint: safePath,
        source: 'webim',
      );
    }
    if (!writeForbidden && !authRejected) {
      throw FeedException(Copy.unableToLoadConversations,
          kind: FeedErrorKind.invalidResponse,
          httpStatus: status,
          endpoint: safePath,
          source: 'webim');
    }
    throw FeedException(
      Copy.aWebpageWasReturnedOpenTheLogin,
      needsSession: true,
      rateLimited: writeForbidden,
      kind: writeForbidden
          ? FeedErrorKind.wafChallenge
          : FeedErrorKind.sessionExpired,
      httpStatus: status,
      endpoint: safePath,
      source: 'webim',
    );
  }
}
