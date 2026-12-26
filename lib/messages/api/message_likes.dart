import 'dart:async';
import 'dart:convert';

import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import 'message_context.dart';
import 'message_models.dart';
import 'message_source.dart';

Future<MessagePage> fetchLikesPage(
    MessagesApiContext ctx, String? cursor) async {
  final identity = ctx.identity;
  Map<String, dynamic> positions = {'mobile': '1', 'desktop': ''};
  if (cursor != null) {
    try {
      if (!cursor.startsWith('likes:')) throw const FormatException();
      positions = readJsonMap(jsonDecode(cursor.substring(6)));
    } on FormatException {
      throw const FeedException(Copy.unableToLoadTheNextPageOf);
    }
  }

  Object? failure;
  Future<(String, MessagePage?, String?)> read(String source) async {
    final position = positions[source];
    if (position is! String) return (source, null, null);
    final desktop = source == 'desktop';
    try {
      final result = await fetchMessageSource(
          ctx, MessageKind.likes, desktop ? 1 : int.parse(position),
          desktop: desktop,
          category: CommentCategory.received,
          cursor: desktop && position.isNotEmpty ? position : null);
      final next = result.nextCursor?.substring(source.length + 1);
      return (source, result, next);
    } catch (error) {
      failure ??= error;
      // A timed-out first page can fill in missing results. Other errors on
      // an optional first-page source retain the mobile-only fallback.
      final timedOut = error is TimeoutException ||
          (error is FeedException &&
              error.displayMessage ==
                  Copy.requestTimedOutCheckYourConnectionAnd);
      return (source, null, cursor != null || timedOut ? position : null);
    }
  }

  final pages =
      await readPrimaryMessageSources(positions, cursor, read, () => failure);
  ctx.ensureCurrent(identity);
  final completed = pages.map((page) => page.$2).nonNulls.toList();
  if (completed.isEmpty) {
    throw failure ?? const FeedException(Copy.unableToLoadLikesRefreshToTry);
  }

  final merged = <String, MessageEntry>{};
  for (final page in completed) {
    for (final entry in page.items) {
      final previous = merged[entry.id];
      // Prefer the notification with a post or a comment over a bare record.
      if (previous == null ||
          (previous.post == null && entry.post != null) ||
          (previous.reply.isEmpty && entry.reply.isNotEmpty)) {
        merged[entry.id] = entry.retainingDeletedContent(previous);
      } else {
        merged[entry.id] =
            previous.supplementFrom(entry, includePostMetadata: true);
      }
    }
  }
  final desktop = pages.last.$2;
  if (merged.isEmpty && failure != null) {
    if (cursor == null &&
        desktop != null &&
        desktop.items.isEmpty &&
        !desktop.hasMore &&
        failure is UnavailableMobileNotifications) {
      return const MessagePage([],
          source: 'desktop', sourceIds: [], hasMore: false);
    }
    throw failure!;
  }
  final ordered = sortMessageEntriesByTime(merged.values);
  final next = {
    for (final (source, _, position) in pages)
      if (position != null) source: position,
  };
  return MessagePage(
    ordered,
    sourceIds: mergeMessageSourceIds(completed),
    source: completed.length == 1 ? completed.single.source : null,
    hasMore: next.isNotEmpty,
    nextCursor: next.isEmpty ? null : 'likes:${jsonEncode(next)}',
  );
}
