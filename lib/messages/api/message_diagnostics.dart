import 'dart:async';

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import 'message_models.dart';

DiagnosticTarget messageDiagnosticTarget(MessageKind kind, Enum category) {
  if (kind == MessageKind.likes) return DiagnosticTarget.likes;
  return switch (category) {
    CommentCategory.following => DiagnosticTarget.followingComments,
    CommentCategory.sent => DiagnosticTarget.sentComments,
    MentionCategory.posts => DiagnosticTarget.mentionedPosts,
    MentionCategory.followingPosts => DiagnosticTarget.followingPosts,
    MentionCategory.originalPosts => DiagnosticTarget.originalPosts,
    MentionCategory.comments => DiagnosticTarget.mentionedComments,
    MentionCategory.followingComments => DiagnosticTarget.followingMentions,
    _ => DiagnosticTarget.receivedComments,
  };
}

void finishMessageResult(DiagnosticSpan? span, MessagePage result) {
  span?.finish(
      result.items.isEmpty
          ? DiagnosticOutcome.empty
          : DiagnosticOutcome.succeeded,
      source: switch (result.source) {
        'mobile' => DiagnosticSource.mobile,
        'desktop' => DiagnosticSource.desktop,
        _ => null,
      },
      count: result.items.length);
}

void finishMessageFailure(DiagnosticSpan? span, Object error) {
  if (span == null) return;
  if (error is TimeoutException) {
    span.finish(
      DiagnosticOutcome.timedOut,
      reason: DiagnosticReason.timeout,
      errorType: DiagnosticLog.sanitizeErrorType('${error.runtimeType}'),
    );
    return;
  }
  if (error is FeedException) {
    final kind = error.effectiveKind;
    final outcome = error.rateLimited ||
            kind == FeedErrorKind.rateLimited ||
            kind == FeedErrorKind.wafChallenge
        ? DiagnosticOutcome.rateLimited
        : error.needsSession || kind == FeedErrorKind.sessionExpired
            ? DiagnosticOutcome.needsSession
            : kind == FeedErrorKind.serverError
                ? DiagnosticOutcome.serverError
                : kind == FeedErrorKind.parseError
                    ? DiagnosticOutcome.parseError
                    : kind == FeedErrorKind.invalidResponse
                        ? DiagnosticOutcome.invalidResponse
                        : kind == FeedErrorKind.timeout
                            ? DiagnosticOutcome.timedOut
                            : DiagnosticOutcome.failed;
    final reason = switch (kind) {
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
    span.finish(
      outcome,
      source: switch (error.source) {
        'mobile' => DiagnosticSource.mobile,
        'desktop' => DiagnosticSource.desktop,
        _ => null,
      },
      path: error.endpoint,
      reason: reason,
      http: error.httpStatus,
      code: error.weiboCode,
      errorType: error.errorType,
    );
    return;
  }
  span.finish(
    DiagnosticOutcome.failed,
    reason: DiagnosticReason.unknown,
    errorType: DiagnosticLog.sanitizeErrorType('${error.runtimeType}'),
  );
}

const _shapeKeys = [
  'data',
  'comments',
  'attitudes',
  'statuses',
  'list',
  'items',
  'cards',
  'maxPage',
  'max_id',
  'next_cursor',
  'total_number',
];

// Fixed schema keys only; never emit message bodies, account IDs or cookies.
String messageResponseShape(Map<String, dynamic> json) {
  Object describe(Object? value, int depth) {
    if (value == null) return 'null';
    if (value is List) return 'list(${value.length})';
    if (value is Map && depth < 3) {
      return {
        for (final key in _shapeKeys)
          if (value.containsKey(key)) key: describe(value[key], depth + 1)
      };
    }
    if (value is Map) return 'map';
    if (value is String) return value.isEmpty ? 'empty-string' : 'string';
    if (value is num) return 'number';
    if (value is bool) return 'bool';
    return 'other';
  }

  return 'data=${describe(json['data'], 0)}';
}
