/// Decoding of Weibo JSON responses into maps or typed [FeedException]s.
library;

import 'dart:convert';

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import 'transport_policy.dart';

/// Isolate entry point for [decodeWeiboJson]; must stay top-level.
Map<String, dynamic> decodeWeiboJsonRecord(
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
    final rateLimited = rateLimitStatuses.contains(status);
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
  if (endpoint == '/ajax/feed/throwbatch' && (status == 200 || status == 204)) {
    final trimmed = body.trim();
    if (trimmed.isEmpty ||
        trimmed == '1' ||
        trimmed == 'ok' ||
        trimmed == 'true' ||
        trimmed == '[]') {
      return const <String, dynamic>{'ok': 1};
    }
  }
  try {
    return decodeWeiboJson(
      endpoint == '/ajax/feed/throwbatch' && status == 204 ? 200 : status,
      body,
      endpoint: endpoint,
      source: source,
    );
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
