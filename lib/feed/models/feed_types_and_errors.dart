import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;

import '../../diagnostics/diagnostic_log.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../session/weibo_site.dart';

import 'weibo_primitives_and_text.dart';

final _frequentRequestMessage = RegExp(r'(?:请求|操作)(?:过于|太)?频繁');

enum FeedKind { following, recommended, hot }

enum FeedErrorKind {
  network,
  timeout,
  rateLimited,
  wafChallenge,
  sessionExpired,
  serverError,
  invalidResponse,
  parseError,
  accountChanged,
  unknown,
}

bool stopsFetch(Object error) =>
    error is FeedException &&
    (error.rateLimited ||
        error.needsSession ||
        const {
          FeedErrorKind.accountChanged,
          FeedErrorKind.rateLimited,
          FeedErrorKind.wafChallenge,
          FeedErrorKind.sessionExpired
        }.contains(error.effectiveKind));

const restrictionCodes = {418, 429, 432, 100005, 100006, 20003};
bool restrictedResponse(Map<String, dynamic> json, {bool webIm = false}) {
  final code = DiagnosticLog.numericCode(json['errno']) ??
      DiagnosticLog.numericCode(json['error_code']) ??
      DiagnosticLog.numericCode(json['ok']);
  final data = json['data'];
  final message =
      json['msg'] ?? json['message'] ?? json['errmsg'] ?? json['error'];
  final failed = json['ok'] == 0 || json['ok'] == '0' || json['ok'] == false;
  final serviceError = json['ok'] == null && code != null && code != 0;
  // WebIM also uses 20003 as a business error without a restriction signal.
  return (restrictionCodes.contains(code) && !(webIm && code == 20003)) ||
      (failed &&
          data is Map &&
          data['url'] is String &&
          (data['url'] as String).isNotEmpty) ||
      ((failed || serviceError) &&
          message is String &&
          _frequentRequestMessage.hasMatch(message));
}

class FeedException implements Exception {
  const FeedException(
    this.displayMessage, {
    this.needsSession = false,
    this.rateLimited = false,
    this.localPauseUntilMs,
    this.kind,
    this.httpStatus,
    this.weiboCode,
    this.endpoint,
    this.source,
    this.errorType,
  });

  final Object displayMessage;

  String get message =>
      resolveCopy(displayMessage, lookupAppLocalizations(const Locale('zh')));
  final bool needsSession;
  final bool rateLimited;
  final int? localPauseUntilMs;
  final FeedErrorKind? kind;
  final int? httpStatus;
  final int? weiboCode;
  final String? endpoint;
  final String? source;
  final String? errorType;

  FeedErrorKind get effectiveKind =>
      kind ??
      (rateLimited
          ? FeedErrorKind.rateLimited
          : needsSession
              ? FeedErrorKind.sessionExpired
              : FeedErrorKind.unknown);

  String? get diagnosticTag {
    if (kind == null &&
        httpStatus == null &&
        weiboCode == null &&
        endpoint == null &&
        errorType == null &&
        !rateLimited &&
        !needsSession) {
      return null;
    }
    final kindLabel =
        errorType != null && effectiveKind == FeedErrorKind.parseError
            ? '${effectiveKind.name} ($errorType)'
            : effectiveKind.name;
    final parts = <String>[
      if (httpStatus != null) 'HTTP $httpStatus',
      if (weiboCode != null) 'code=$weiboCode',
      kindLabel,
      if (errorType != null && effectiveKind != FeedErrorKind.parseError)
        errorType!,
      if (endpoint != null) endpoint!,
    ];
    final prefix = source != null && source!.isNotEmpty ? '[$source] ' : '';
    return '$prefix${parts.join(' · ')}';
  }

  FeedException withContext({String? endpoint, String? source}) {
    final nextEndpoint = this.endpoint ?? DiagnosticLog.sanitizePath(endpoint);
    final nextSource = this.source ?? source;
    if (nextEndpoint == this.endpoint && nextSource == this.source) return this;
    return FeedException(
      displayMessage,
      needsSession: needsSession,
      rateLimited: rateLimited,
      localPauseUntilMs: localPauseUntilMs,
      kind: kind,
      httpStatus: httpStatus,
      weiboCode: weiboCode,
      endpoint: nextEndpoint,
      source: nextSource,
      errorType: errorType,
    );
  }

  @override
  String toString() => message;
}

class FeedCursor {
  const FeedCursor(this.parameters, {this.site, this.ownerUid, this.scopeKey});

  final Map<String, String> parameters;
  final WeiboSite? site;
  final String? ownerUid;
  final String? scopeKey;

  /// Legacy cursors can only be checked against the fields they carry.
  bool matchesScope({
    WeiboSite? expectedSite,
    String? expectedUid,
    String? expectedScope,
  }) =>
      (site == null || expectedSite == null || site == expectedSite) &&
      (ownerUid == null || expectedUid == null || ownerUid == expectedUid) &&
      (scopeKey == null || expectedScope == null || scopeKey == expectedScope);

  bool sameAs(FeedCursor? other) =>
      other != null &&
      site == other.site &&
      ownerUid == other.ownerUid &&
      scopeKey == other.scopeKey &&
      parameters.length == other.parameters.length &&
      parameters.entries
          .every((entry) => other.parameters[entry.key] == entry.value);
}

void requireSuccess(
  Map<String, dynamic> json, {
  String? endpoint,
  String? source,
}) {
  if (json['ok'] == 1 || json['ok'] == true) return;
  final errno = integer(json['errno'] ?? json['error_code']);
  final ok = DiagnosticLog.numericCode(json['ok']);
  final code = errno ?? ok;
  final rateLimited = restrictedResponse(json);
  final needsSession =
      json['ok'] == -100 || json['ok'] == '-100' || json['url'] != null;
  final safeEndpoint = DiagnosticLog.sanitizePath(endpoint);
  final kind = rateLimited
      ? FeedErrorKind.rateLimited
      : needsSession
          ? FeedErrorKind.sessionExpired
          : FeedErrorKind.invalidResponse;
  throw FeedException(
    needsSession
        ? Copy.pleaseLogInAgainOrCompleteVerification
        : rateLimited
            ? Copy.weiboRateLimitedTryAgainLater
            : Copy.noUsableContentReturnedTryAgainLater,
    needsSession: needsSession,
    rateLimited: rateLimited,
    kind: kind,
    weiboCode: code,
    endpoint: safeEndpoint,
    source: source,
  );
}

FeedException classifyUnexpectedError(
  Object error, {
  required Object fallbackMessage,
  String? endpoint,
  String? source,
  DiagnosticLog? diagnostics,
  DiagnosticEvent event = DiagnosticEvent.feed,
  DiagnosticTarget? target,
}) {
  if (error is FeedException) {
    return error.withContext(endpoint: endpoint, source: source);
  }
  final safeEndpoint = DiagnosticLog.sanitizePath(endpoint);
  final safeType =
      DiagnosticLog.sanitizeErrorType('${error.runtimeType}') ?? 'Error';
  final diagSource = switch (source) {
    'mobile' => DiagnosticSource.mobile,
    'desktop' => DiagnosticSource.desktop,
    'search' => DiagnosticSource.search,
    'webim' => DiagnosticSource.webim,
    _ => null,
  };
  if (error is TimeoutException) {
    diagnostics?.record(
      event,
      DiagnosticOutcome.timedOut,
      target: target,
      source: diagSource,
      path: safeEndpoint,
      reason: DiagnosticReason.timeout,
      stage: DiagnosticStage.request,
      errorType: safeType,
    );
    return FeedException(
      Copy.requestTimedOutCheckYourConnectionAnd,
      kind: FeedErrorKind.timeout,
      endpoint: safeEndpoint,
      source: source,
      errorType: safeType,
    );
  }
  if (error is SocketException ||
      error is HandshakeException ||
      error is HttpException) {
    diagnostics?.record(
      event,
      DiagnosticOutcome.failed,
      target: target,
      source: diagSource,
      path: safeEndpoint,
      reason: DiagnosticReason.network,
      stage: DiagnosticStage.request,
      errorType: safeType,
    );
    return FeedException(
      Copy.unableToConnectToWeiboCheckYour,
      kind: FeedErrorKind.network,
      endpoint: safeEndpoint,
      source: source,
      errorType: safeType,
    );
  }
  if (error is FormatException || error is Error) {
    diagnostics?.record(
      event,
      DiagnosticOutcome.parseError,
      target: target,
      source: diagSource,
      path: safeEndpoint,
      reason: DiagnosticReason.parseError,
      stage: DiagnosticStage.parse,
      errorType: safeType,
    );
    return FeedException(
      Copy.unableToParseResponseTryAgain,
      kind: FeedErrorKind.parseError,
      endpoint: safeEndpoint,
      source: source,
      errorType: safeType,
    );
  }
  diagnostics?.record(
    event,
    DiagnosticOutcome.failed,
    target: target,
    source: diagSource,
    path: safeEndpoint,
    reason: DiagnosticReason.unknown,
    errorType: safeType,
  );
  return FeedException(
    fallbackMessage,
    kind: FeedErrorKind.unknown,
    endpoint: safeEndpoint,
    source: source,
    errorType: safeType,
  );
}
