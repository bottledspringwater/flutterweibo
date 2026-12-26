import 'dart:async';

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../../performance/fast_patterns.dart';
import '../../session/request_scheduler.dart';
import 'message_context.dart';
import 'message_diagnostics.dart';
import 'message_models.dart';
import 'message_row_parser.dart';

// Rate limits, challenges and account switches must not trigger a second
// site request; session/other failures may fall back to the other site.
bool stopsMessageFallback(Object? error) {
  if (error is! FeedException) return false;
  if (error.rateLimited) return true;
  final kind = error.effectiveKind;
  return kind == FeedErrorKind.rateLimited ||
      kind == FeedErrorKind.wafChallenge ||
      kind == FeedErrorKind.accountChanged;
}

// Reads one site first (desktop preferred); falls back to the other only
// after a non-stopping failure. Result order stays (mobile, desktop).
Future<List<(String, MessagePage?, String?)>> readPrimaryMessageSources(
    Map<String, dynamic> positions,
    String? cursor,
    Future<(String, MessagePage?, String?)> Function(String) read,
    Object? Function() failure) async {
  final hasMobile = positions['mobile'] is String &&
      !(cursor != null && cursor.startsWith('desktop:'));
  final hasDesktop = positions['desktop'] is String &&
      !(cursor != null && cursor.startsWith('mobile:'));
  const skippedMobile = ('mobile', null, null);
  const skippedDesktop = ('desktop', null, null);
  if (hasDesktop) {
    final desktop = await read('desktop');
    if (desktop.$2 != null || !hasMobile || stopsMessageFallback(failure())) {
      return [skippedMobile, desktop];
    }
    return [await read('mobile'), desktop];
  }
  return [hasMobile ? await read('mobile') : skippedMobile, skippedDesktop];
}

Future<MessagePage> fetchMessageSource(
    MessagesApiContext ctx, MessageKind kind, int page,
    {required bool desktop, required Enum category, String? cursor}) async {
  final span = ctx.diagnostics?.begin(DiagnosticEvent.messageSource,
      target: messageDiagnosticTarget(kind, category),
      source: desktop ? DiagnosticSource.desktop : DiagnosticSource.mobile);
  try {
    var demandActive = true;
    final reading = ReadDemand.whileCurrent(
        () => demandActive,
        () => readMessageSource(ctx, kind, page,
            desktop: desktop, category: category, cursor: cursor, span: span));
    final result = kind == MessageKind.comments || kind == MessageKind.reposts
        ? await reading.timeout(ctx.commentSourceTimeout, onTimeout: () {
            demandActive = false;
            throw TimeoutException(
                'Message source timed out', ctx.commentSourceTimeout);
          })
        : await reading;
    finishMessageResult(span, result);
    return result;
  } catch (error) {
    finishMessageFailure(span, error);
    rethrow;
  }
}

Future<MessagePage> readMessageSource(
    MessagesApiContext ctx, MessageKind kind, int page,
    {required bool desktop,
    required Enum category,
    String? cursor,
    DiagnosticSpan? span}) async {
  final identity = ctx.identity;
  final expected = identity.$1;
  if (desktop) {
    final account = await ctx.getDesktopJson(Uri.https('weibo.com',
        '/ajax/statuses/config', {'type': 'uid', 'loginUid': expected ?? ''}));
    ctx.ensureCurrent(identity);
    requireSuccess(account,
        endpoint: '/ajax/statuses/config', source: 'desktop');
    final uid = '${account['data'] ?? ''}';
    if (!isPositiveNumericId(uid)) {
      throw const FeedException(
        Copy.yourWebSessionHasExpiredPleaseLog,
        needsSession: true,
        kind: FeedErrorKind.sessionExpired,
        endpoint: '/ajax/statuses/config',
        source: 'desktop',
      );
    }
    if (expected != null && uid != expected) {
      throw const FeedException(
        Copy.theWebSessionsBelongToDifferentAccounts,
        needsSession: true,
        kind: FeedErrorKind.sessionExpired,
        endpoint: '/ajax/statuses/config',
        source: 'desktop',
      );
    }
  }
  final commentMention = category is MentionCategory && category.isComment;
  final path = desktop
      ? switch (kind) {
          MessageKind.comments => category == CommentCategory.sent
              ? '/ajax/message/myCmt'
              : '/ajax/message/cmt',
          MessageKind.reposts => commentMention
              ? '/ajax/comments/mentions'
              : '/ajax/statuses/mentions',
          MessageKind.likes => '/ajax/message/attitudes',
        }
      : switch (kind) {
          MessageKind.comments => category == CommentCategory.sent
              ? '/message/myCmt'
              : '/message/cmt',
          MessageKind.reposts =>
            commentMention ? '/message/mentionsCmt' : '/message/mentionsAt',
          MessageKind.likes => '/message/attitude',
        };
  final query = desktop
      ? <String, String>{
          if (category == CommentCategory.following ||
              category == MentionCategory.followingPosts ||
              category == MentionCategory.followingComments)
            'filter_by_author': '1',
          if (category == MentionCategory.originalPosts) 'filter_by_type': '1',
          if (cursor != null) 'max_id': cursor,
        }
      : {'page': '$page'};
  final sourceName = desktop ? 'desktop' : 'mobile';
  final uri = Uri.https(
      desktop ? 'weibo.com' : 'm.weibo.cn', path, query.isEmpty ? null : query);
  final json = await (desktop ? ctx.getDesktopJson(uri) : ctx.getJson(uri));
  ctx.ensureCurrent(identity);
  requireSuccess(json, endpoint: path, source: sourceName);
  return parseMessageSourcePage(
    kind: kind,
    page: page,
    desktop: desktop,
    category: category,
    cursor: cursor,
    span: span,
    json: json,
    path: path,
    sourceName: sourceName,
  );
}
