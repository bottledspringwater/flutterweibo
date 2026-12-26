/// Desktop s.weibo.com search page fetches (HTML, cookie-authenticated).
library;

import 'dart:async';
import 'dart:io';

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/background_work.dart';
import '../request_scheduler.dart';
import '../weibo_site.dart';
import 'transport_connection.dart';
import 'transport_policy.dart';

const _searchLoginHosts = {
  'passport.weibo.com',
  'login.sina.com.cn',
  'visitor.passport.weibo.cn'
};

final _searchOrigin = Uri.https('s.weibo.com', '/');

extension TransportSearchHtml on TransportConnection {
  /// Fetches a search page whose URI the caller has already allowlisted.
  Future<String> fetchSearchHtml(Uri uri) async {
    final generation = session.generation;
    late final coordinator = this.coordinator;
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
      checkRestored(generation, endpoint: safePath, source: 'search');
      HttpClientRequest? configuringSearch;
      late int status;
      late String? body;
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          await coordinator.acquire(
            checkCurrent: () => checkGeneration(generation),
            endpoint: safePath,
            source: 'search',
          );
          acquired = true;
          checkRestored(generation, endpoint: safePath, source: 'search');
          final snapshot = session.snapshot;
          final request = configuringSearch =
              await openRequest(client.getUrl(target), generation);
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
          applyBrowserHeaders(
              request.headers, searchUserAgent, target, _searchOrigin,
              navigation: true);
          configuringSearch = null;
          final response = await closeRequest(request);
          status = http = response.statusCode;
          if (hardRateStatuses.contains(status)) {
            coordinator.noteRateLimit(serverDelay(response));
          }
          if (session.generation != generation || status != 200) {
            discardResponse(response);
            checkGeneration(generation);
            final rawLocation = isRedirectStatus(status)
                ? response.headers.value(HttpHeaders.locationHeader)
                : null;
            final location = rawLocation != null && rawLocation.isNotEmpty
                ? Uri.tryParse(rawLocation)
                : null;
            final redirect =
                location == null ? null : target.resolveUri(location);
            final authRejected = status == 401 ||
                status == 403 ||
                (redirect != null &&
                    (_searchLoginHosts.contains(redirect.host) ||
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
            if (hardRateStatuses.contains(status)) {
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
          body = await readBody(response, limit: 4 * 1024 * 1024);
          checkGeneration(generation);
          break;
        } catch (e) {
          configuringSearch?.abort();
          configuringSearch = null;
          if (!closed &&
              acquired &&
              attempt == 0 &&
              (e is HttpException ||
                  e is SocketException ||
                  e is HandshakeException)) {
            checkGeneration(generation);
            coordinator.release();
            acquired = false;
            recycleHttpClient();
            if (useBackgroundWork) {
              await Future<void>.delayed(const Duration(milliseconds: 200));
            }
            checkGeneration(generation);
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
}
