import 'dart:async';

import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import 'message_context.dart';
import 'message_models.dart';
import 'message_complement.dart';
import 'message_likes.dart';
import 'message_source.dart';

Future<MessagePage> fetchMessages(MessagesApiContext ctx, MessageKind kind,
    int page, String? cursor, Enum category) async {
  if (kind == MessageKind.likes) return fetchLikesPage(ctx, cursor);
  if (kind == MessageKind.comments && category != CommentCategory.following) {
    return fetchComplementPage(ctx, kind, category, cursor);
  }
  if (kind == MessageKind.reposts &&
      (category == MentionCategory.posts ||
          category == MentionCategory.comments)) {
    return fetchComplementPage(ctx, kind, category, cursor);
  }
  // These filters have only been verified on the desktop official page.
  if (category == CommentCategory.following ||
      category == MentionCategory.followingPosts ||
      category == MentionCategory.originalPosts ||
      category == MentionCategory.followingComments) {
    final prefix = 'filtered:${category.name}:';
    if (cursor != null && !cursor.startsWith(prefix)) {
      throw const FeedException(Copy.unableToLoadTheNextPageRefresh);
    }
    final result = await fetchMessageSource(ctx, kind, 1,
        desktop: true,
        category: category,
        cursor: cursor?.substring(prefix.length));
    return MessagePage(result.items,
        source: result.source,
        sourceIds: result.sourceIds,
        hasMore: result.hasMore,
        nextCursor: result.nextCursor == null
            ? null
            : '$prefix${result.nextCursor!.substring('desktop:'.length)}');
  }
  final key = (kind, category);
  if (cursor != null &&
      !cursor.startsWith('mobile:') &&
      !cursor.startsWith('desktop:')) {
    throw const FeedException(Copy.unableToLoadTheNextPageRefresh);
  }
  final desktop =
      cursor == null ? ctx.workingSources[key] : cursor.startsWith('desktop:');
  final mobilePage = cursor?.startsWith('mobile:') == true
      ? int.tryParse(cursor!.substring(7))
      : page;
  if (mobilePage == null || mobilePage < 1) {
    throw const FeedException(Copy.unableToLoadTheNextPageRefresh);
  }
  if (desktop == null) return discoverMessageSource(ctx, kind, category);
  MessagePage? first;
  try {
    first = await fetchMessageSource(ctx, kind, desktop ? 1 : mobilePage,
        desktop: desktop,
        category: category,
        cursor: desktop && cursor != null ? cursor.substring(8) : null);
    if (first.items.isNotEmpty || first.hasMore) {
      ctx.workingSources[key] = desktop;
      return first;
    }
  } catch (_) {
    // A failing source never prevents trying the other protocol.
  }
  try {
    final other = await fetchMessageSource(ctx, kind, 1,
        desktop: !desktop, category: category);
    if (other.items.isNotEmpty || other.hasMore)
      ctx.workingSources[key] = !desktop;
    return other;
  } catch (_) {
    // A genuine empty final page remains valid when the other site is down.
    if (first != null) return first;
    rethrow;
  }
}

// With no successful source yet, ask both independently. The first useful
// result wins; an early empty response must not hide the other site's rows.
Future<MessagePage> discoverMessageSource(
    MessagesApiContext ctx, MessageKind kind, Enum category) {
  final done = Completer<MessagePage>();
  final results = <bool, MessagePage>{};
  Object? failure;
  var finished = 0;
  Future<void> attempt(bool desktop) async {
    try {
      final result = await fetchMessageSource(ctx, kind, 1,
          desktop: desktop, category: category);
      results[desktop] = result;
      if (!done.isCompleted && result.items.isNotEmpty) {
        ctx.workingSources[(kind, category)] = desktop;
        done.complete(result);
      }
    } catch (error) {
      failure = error;
    } finally {
      finished++;
      if (finished == 2 && !done.isCompleted) {
        for (final entry in results.entries) {
          if (entry.value.hasMore) {
            ctx.workingSources[(kind, category)] = entry.key;
            done.complete(entry.value);
            return;
          }
        }
        if (results.isNotEmpty) {
          done.complete(results.values.first);
        } else {
          done.completeError(failure!);
        }
      }
    }
  }

  unawaited(attempt(false));
  unawaited(attempt(true));
  return done.future;
}
