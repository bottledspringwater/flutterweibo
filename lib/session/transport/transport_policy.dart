/// Transport-wide status, auth-code and diagnostic classification rules.
library;

import 'dart:convert';

import '../../diagnostics/diagnostic_log.dart';

/// Statuses that always mean Weibo is throttling this client.
const hardRateStatuses = {418, 429, 432};

/// Statuses treated as a rate limit for reads (403 included).
const rateLimitStatuses = {403, ...hardRateStatuses};

/// Write-side error codes that mean the login no longer authorizes writes.
const writeAuthErrorCodes = {-100, 10006, 21301, 21315, 21327, 21332, 21336};

int? writeAuthCode(Map<String, dynamic>? json) {
  if (json == null) return null;
  if (DiagnosticLog.numericCode(json['ok']) == -100) return -100;
  for (final key in const ['errno', 'error_code', 'code']) {
    final code = DiagnosticLog.numericCode(json[key]);
    if (writeAuthErrorCodes.contains(code)) return code;
  }
  return null;
}

int? writeAuthCodeFromBody(String body) {
  final trimmed = body.trimLeft();
  if (!trimmed.startsWith('{')) return null;
  try {
    final decoded = jsonDecode(trimmed);
    return decoded is Map<String, dynamic> ? writeAuthCode(decoded) : null;
  } on FormatException {
    return null;
  }
}

bool isRedirectStatus(int status) => status >= 300 && status < 400;

DiagnosticTarget? diagnosticTargetFor(String path) => switch (path) {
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
