/// Session-aware JSON reads: identity cache, in-flight merging, one retry on
/// transport faults, rate-limit bookkeeping, and diagnostics spans.
library;

import 'dart:async';
import 'dart:io';

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/background_work.dart';
import '../request_scheduler.dart';
import '../weibo_site.dart';
import 'session_coordinator.dart';
import 'transport_connection.dart';
import 'transport_policy.dart';
import 'weibo_json_codec.dart';

bool _authRedirect(Uri uri, HttpClientResponse response) {
  try {
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (location == null) return true;
    final host = uri.resolve(location).host;
    return host.isEmpty ||
        const ['weibo.cn', 'weibo.com', 'sina.com.cn']
            .any((domain) => host == domain || host.endsWith('.$domain'));
  } catch (_) {
    return true;
  }
}

extension TransportJsonReads on TransportConnection {
  /// Reads [uri], which the caller has already checked against the
  /// current site's read allowlist.
  Future<Map<String, dynamic>> fetchJson(
    Uri uri, {
    bool restoreSession = true,
    bool backgroundDecode = false,
    bool bypassCache = false,
    bool background = false,
  }) async {
    checkOpen();
    lastStatusCode = null;
    final generation = session.generation;
    if (restoreSession &&
        session.requestScope != null &&
        !session.isReadyForRequests) {
      await session.restore();
      checkRestored(generation);
      restoreSession = false;
    }
    final coordinator = this.coordinator;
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
    final existing = coordinator.inFlight[flightKey];
    if (existing != null) {
      RequestStats.app.merged++;
      existing.shared = true;
      existing.demand.join();
      final shared = await existing.result;
      checkGeneration(generation);
      return cloneJsonMap(shared);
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
      if (identical(coordinator.inFlight[flightKey]?.result, request)) {
        coordinator.inFlight.remove(flightKey);
      }
    });
    final entry = InFlightJsonRead(request, demand);
    coordinator.inFlight[flightKey] = entry;
    final result = await request;
    checkGeneration(generation);
    return entry.shared ? cloneJsonMap(result) : result;
  }

  Future<Map<String, dynamic>> _executeGetJson(
    Uri uri, {
    required int generation,
    required SessionTransportCoordinator coordinator,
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
    DateTime? provisionalDeadline;
    void recordRateLimit({required bool serverConfirmed}) {
      if (!notedRateLimit) {
        notedRateLimit = true;
        coordinator.noteRateLimit(null, serverConfirmed);
        if (!serverConfirmed)
          provisionalDeadline = coordinator.rateLimitedUntil;
      } else if (serverConfirmed && provisionalDeadline != null) {
        coordinator.scheduler.confirmServerPause(provisionalDeadline!);
        provisionalDeadline = null;
      }
    }

    final diagSource = session.site == WeiboSite.mobile
        ? DiagnosticSource.mobile
        : DiagnosticSource.desktop;
    final safePath = DiagnosticLog.sanitizePath(uri.path);
    final target = diagnosticTargetFor(uri.path);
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
      checkRestored(generation);
      late int statusCode;
      late String body;
      late List<Cookie> responseCookies;
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          await coordinator.acquire(
            checkCurrent: () {
              checkGeneration(generation);
              demand?.check();
            },
            background: background,
            priority: readPriority(uri, background: background),
            endpoint: safePath,
            source: diagSource.name,
          );
          acquired = true;
          checkRestored(generation);
          final snapshot = session.snapshot;
          final request =
              configuring = await openRequest(client.getUrl(uri), generation);
          request.headers.set(HttpHeaders.cookieHeader, snapshot.cookieHeader);
          request.headers.set(HttpHeaders.userAgentHeader, snapshot.userAgent);
          request.headers.set(
              HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
          request.headers
              .set(HttpHeaders.acceptLanguageHeader, WeiboSite.acceptLanguage);
          final referer = transportDefaultReferer(uri, session.site);
          request.headers.set('Referer', referer.toString());
          applyBrowserHeaders(
              request.headers, snapshot.userAgent, uri, referer);
          request.headers.set('X-Requested-With', 'XMLHttpRequest');
          if (session.site == WeiboSite.mobile) {
            request.headers.set('MWeibo-Pwa', '1');
          }
          if (snapshot.xsrfToken != null)
            request.headers.set('X-XSRF-TOKEN', snapshot.xsrfToken!);
          coordinator.scheduler.check();
          demand?.check();
          configuring = null;
          final response = await closeRequest(request);
          statusCode = http = response.statusCode;
          lastStatusCode = statusCode;
          notedRateLimit = coordinator.scheduler.observeHttpLimit(response);
          if (notedRateLimit && statusCode != 200) {
            discardResponse(response);
            checkGeneration(generation);
            throw FeedException(Copy.weiboRateLimitedTryAgainLater,
                rateLimited: true,
                kind: FeedErrorKind.rateLimited,
                httpStatus: statusCode);
          }
          if (statusCode == 403 && !desktopConfig) {
            recordRateLimit(serverConfirmed: false);
          }
          if (session.generation == generation &&
              (statusCode == 401 ||
                  isRedirectStatus(statusCode) ||
                  (desktopConfig && statusCode == 403))) {
            coordinator.invalidateIdentityCache();
            if (!isRedirectStatus(statusCode) || _authRedirect(uri, response)) {
              session.reportAuthenticationRejection(generation);
            }
          }
          if (session.generation != generation ||
              isRedirectStatus(statusCode)) {
            discardResponse(response);
            checkGeneration(generation);
            return decodeWeiboJson(statusCode, '',
                endpoint: safePath, source: diagSource.name);
          }
          body = (await readBody(response))!;
          checkGeneration(generation);
          responseCookies = response.cookies;
          break;
        } catch (e) {
          configuring?.abort();
          configuring = null;
          if (!closed &&
              acquired &&
              attempt == 0 &&
              (e is HttpException ||
                  e is SocketException ||
                  e is HandshakeException)) {
            checkGeneration(generation);
            if (coordinator.isRateLimited) rethrow;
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
      await session.acceptResponseCookies(responseCookies, generation);
      checkGeneration(generation);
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
      final json = backgroundDecode &&
              statusCode == 200 &&
              body.length >= largeJsonThreshold
          ? await decodeInBackground(
              (statusCode, body, safePath, diagSource.name),
              decodeWeiboJsonRecord,
              large: true,
            )
          : decodeWeiboJson(statusCode, body,
              endpoint: safePath, source: diagSource.name);
      checkGeneration(generation);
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
        recordRateLimit(serverConfirmed: true);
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
      if (acquired &&
          (decoding && error.effectiveKind == FeedErrorKind.wafChallenge ||
              error.rateLimited && !coordinator.isRateLimited)) {
        recordRateLimit(serverConfirmed: true);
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
}
