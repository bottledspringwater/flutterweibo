import 'dart:async';

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import '../unread_counts.dart';
import 'message_context.dart';
import 'message_diagnostics.dart';
import 'message_models.dart';

/// Use the desktop reminder reset. The mobile unread endpoint is the
/// authority for whether the interaction badges actually cleared.
Future<void> clearMessageNotificationReminders(
  MessagesApiContext ctx,
  Future<Map<String, dynamic>> Function(Uri, Map<String, dynamic>) post, {
  UnreadCounts? current,
}) async {
  final identity = ctx.identity;
  final uri = Uri.https('weibo.com', '/ajax/message/remind');
  final needMentionPosts = current == null ||
      !current.completeMentions ||
      (current.mentionPosts ?? current.mentions ?? 1) > 0;
  final needMentionComments = current == null ||
      !current.completeMentions ||
      (current.mentionComments ?? current.mentions ?? 1) > 0;
  final needComments = current == null || (current.comments ?? 1) > 0;
  final needLikes = current == null || (current.likes ?? 1) > 0;
  final reminders = <String, DiagnosticTarget>{
    if (needMentionPosts) ...{
      'mention_status': DiagnosticTarget.mentionedPosts,
      'attention_mention_status': DiagnosticTarget.mentionedPosts,
    },
    if (needMentionComments) ...{
      'all_mention_cmt': DiagnosticTarget.mentionedComments,
      'mention_cmt': DiagnosticTarget.mentionedComments,
      'attention_mention_cmt': DiagnosticTarget.mentionedComments,
    },
    if (needComments) ...{
      'cmt': DiagnosticTarget.receivedComments,
      'attention_cmt': DiagnosticTarget.receivedComments,
    },
    if (needLikes) 'attitude': DiagnosticTarget.likes,
  };
  if (reminders.isEmpty) {
    ctx.ensureCurrent(identity);
    return;
  }
  final entries = reminders.entries.toList(growable: false);
  FeedException? stopped;
  Future<void> runReminder(MapEntry<String, DiagnosticTarget> reminder) async {
    final span = ctx.diagnostics
        ?.begin(DiagnosticEvent.messages, target: reminder.value);
    try {
      final json = await post(uri, {'type': reminder.key, 'value': 0});
      requireSuccess(json);
      if (weiboFlag(readJsonMap(json['data'])['result']) != true) {
        throw const FeedException(
            Copy.unableToReadNotificationsPleaseTryAgain);
      }
      span?.finish(DiagnosticOutcome.succeeded,
          source: DiagnosticSource.desktop);
    } on FeedException catch (error) {
      finishMessageFailure(span, error);
      if (stopsFetch(error)) stopped = error;
    } catch (error) {
      // Try every category and let the caller reconcile even if a response
      // was lost or only some of the resets succeeded.
      finishMessageFailure(span, error);
    }
  }

  for (var i = 0; i < entries.length; i += 2) {
    final hasSecond = i + 1 < entries.length;
    await Future.wait([
      runReminder(entries[i]),
      if (hasSecond) runReminder(entries[i + 1]),
    ]);
    if (stopped != null) throw stopped!;
  }
  ctx.ensureCurrent(identity);
}

/// Visits page 1 of any remaining unread inbox category so Weibo's server
/// clears categories not reset by `/ajax/message/remind` (or when desktop
/// write sessions are unavailable).
Future<void> clearMessageUnreadCategories(
  MessagesApiContext ctx,
  UnreadCounts current, {
  Future<Map<String, dynamic>> Function(Uri)? getDesktop,
  Future<Map<String, dynamic>> Function(Uri)? getMobile,
}) async {
  final identity = ctx.identity;
  final needMentionPosts = !current.completeMentions ||
      (current.mentionPosts ?? current.mentions ?? 1) > 0;
  final needMentionComments = !current.completeMentions ||
      (current.mentionComments ?? current.mentions ?? 1) > 0;
  final needComments = (current.comments ?? 1) > 0;
  final needLikes = (current.likes ?? 1) > 0;

  final mobileTasks = <Future<void> Function()>[];
  final desktopTasks = <Future<void> Function()>[];
  void enqueue(
    Future<Map<String, dynamic>> Function(Uri)? read,
    Uri uri,
    DiagnosticTarget target,
    DiagnosticSource source,
  ) {
    if (read == null) return;
    final list =
        source == DiagnosticSource.desktop ? desktopTasks : mobileTasks;
    list.add(() async {
      final span = ctx.diagnostics
          ?.begin(DiagnosticEvent.messages, target: target, source: source);
      try {
        final json = await read(uri);
        requireSuccess(json);
        span?.finish(DiagnosticOutcome.succeeded, source: source);
      } on FeedException catch (error) {
        finishMessageFailure(span, error);
        if (stopsFetch(error)) rethrow;
      } catch (error) {
        finishMessageFailure(span, error);
      }
    });
  }

  if (needMentionPosts) {
    enqueue(
      getMobile,
      Uri.https('m.weibo.cn', '/message/mentionsAt', {'page': '1'}),
      DiagnosticTarget.mentionedPosts,
      DiagnosticSource.mobile,
    );
    enqueue(
      getDesktop,
      Uri.https('weibo.com', '/ajax/statuses/mentions'),
      DiagnosticTarget.mentionedPosts,
      DiagnosticSource.desktop,
    );
  }
  if (needMentionComments) {
    enqueue(
      getMobile,
      Uri.https('m.weibo.cn', '/message/mentionsCmt', {'page': '1'}),
      DiagnosticTarget.mentionedComments,
      DiagnosticSource.mobile,
    );
    enqueue(
      getDesktop,
      Uri.https('weibo.com', '/ajax/comments/mentions'),
      DiagnosticTarget.mentionedComments,
      DiagnosticSource.desktop,
    );
  }
  if (needComments) {
    enqueue(
      getMobile,
      Uri.https('m.weibo.cn', '/message/cmt', {'page': '1'}),
      DiagnosticTarget.receivedComments,
      DiagnosticSource.mobile,
    );
    enqueue(
      getDesktop,
      Uri.https('weibo.com', '/ajax/message/cmt'),
      DiagnosticTarget.receivedComments,
      DiagnosticSource.desktop,
    );
  }
  if (needLikes) {
    enqueue(
      getMobile,
      Uri.https('m.weibo.cn', '/message/attitude', {'page': '1'}),
      DiagnosticTarget.likes,
      DiagnosticSource.mobile,
    );
    enqueue(
      getDesktop,
      Uri.https('weibo.com', '/ajax/message/attitudes'),
      DiagnosticTarget.likes,
      DiagnosticSource.desktop,
    );
  }

  Future<void> runHost(List<Future<void> Function()> hostTasks) async {
    for (var i = 0; i < hostTasks.length; i += 2) {
      ctx.ensureCurrent(identity);
      final hasSecond = i + 1 < hostTasks.length;
      await Future.wait([
        hostTasks[i](),
        if (hasSecond) hostTasks[i + 1](),
      ]);
    }
  }

  await runHost(mobileTasks);
  await runHost(desktopTasks);
  ctx.ensureCurrent(identity);
}
