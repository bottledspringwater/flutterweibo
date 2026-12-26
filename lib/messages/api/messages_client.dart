import '../../diagnostics/diagnostic_log.dart';
import '../unread_counts.dart';
import 'message_clear.dart';
import 'message_context.dart';
import 'message_deleted.dart';
import 'message_diagnostics.dart';
import 'message_fetch.dart';
import 'message_models.dart';

class MessagesApi {
  MessagesApi(
      {required this.getJson,
      required this.getDesktopJson,
      this.expectedUid,
      this.sessionGeneration,
      this.diagnostics,
      this.commentSourceTimeout = const Duration(seconds: 15)});
  final DiagnosticLog? diagnostics;
  final Duration commentSourceTimeout;
  // Reuse the working source; neither website has a fixed priority.
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Future<Map<String, dynamic>> Function(Uri) getDesktopJson;
  final String? Function()? expectedUid;
  final Object? Function()? sessionGeneration;

  late final MessagesApiContext _ctx = MessagesApiContext(
    getJson: getJson,
    getDesktopJson: getDesktopJson,
    expectedUid: expectedUid,
    sessionGeneration: sessionGeneration,
    diagnostics: diagnostics,
    commentSourceTimeout: commentSourceTimeout,
  );

  Future<MessagePage> fetch(MessageKind kind, int page,
      {String? cursor,
      CommentCategory commentCategory = CommentCategory.received,
      MentionCategory mentionCategory = MentionCategory.posts}) async {
    final Enum category = switch (kind) {
      MessageKind.comments => commentCategory,
      MessageKind.reposts => mentionCategory,
      MessageKind.likes => CommentCategory.received,
    };
    final span = diagnostics?.begin(DiagnosticEvent.messages,
        target: messageDiagnosticTarget(kind, category));
    try {
      final result = await fetchMessages(_ctx, kind, page, cursor, category);
      finishMessageResult(span, result);
      return result;
    } catch (error) {
      finishMessageFailure(span, error);
      rethrow;
    }
  }

  /// Use the desktop reminder reset. The mobile unread endpoint is the
  /// authority for whether the interaction badges actually cleared.
  Future<void> clearNotificationReminders(
    Future<Map<String, dynamic>> Function(Uri, Map<String, dynamic>) post, {
    UnreadCounts? current,
  }) =>
      clearMessageNotificationReminders(_ctx, post, current: current);

  /// Visits page 1 of any remaining unread inbox category so Weibo's server
  /// clears categories not reset by `/ajax/message/remind` (or when desktop
  /// write sessions are unavailable).
  Future<void> clearUnreadCategories(
    UnreadCounts current, {
    Future<Map<String, dynamic>> Function(Uri)? getDesktop,
    Future<Map<String, dynamic>> Function(Uri)? getMobile,
  }) =>
      clearMessageUnreadCategories(_ctx, current,
          getDesktop: getDesktop, getMobile: getMobile);

  static void recordDeletedPost(String id) => recordDeletedMessagePost(id);

  static Future<bool?> knownDeletedPost(String id) =>
      knownDeletedMessagePost(id);

  Future<bool?> checkPostDeleted(String id) =>
      checkMessagePostDeleted(_ctx, id);
}
