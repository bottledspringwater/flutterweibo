import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../feed/feed_data.dart';
import '../../l10n/copy.dart';
import 'message_context.dart';
import 'message_models.dart';
import 'message_source.dart';

const _commentCursorKeys = {
  'category',
  'mobile',
  'desktop',
  'mobileSignature',
};
const _mentionCursorKeys = {
  'category',
  'mobile',
  'desktop',
  'mobileSignature',
  'account',
  'desktopCoveredMobile',
};

// Keep each site's pagination and failures independent while joining only
// matching notification identities within this category and signed-in account.
Future<MessagePage> fetchComplementPage(MessagesApiContext ctx,
    MessageKind kind, Enum category, String? cursor) async {
  final mentions = kind == MessageKind.reposts;
  final comments =
      kind == MessageKind.comments || category == MentionCategory.comments;
  final prefix = mentions ? 'mentions:' : 'comments:';
  final identity = ctx.identity;
  final expected = identity.$1;
  var positions = <String, dynamic>{
    'category': category.name,
    if (mentions) 'account': expected,
    'mobile': '1',
    'desktop': ''
  };
  if (cursor != null) {
    final allowedKeys = mentions ? _mentionCursorKeys : _commentCursorKeys;
    try {
      if (cursor.startsWith(prefix)) {
        positions = readJsonMap(jsonDecode(cursor.substring(prefix.length)));
      } else if (!mentions && cursor.startsWith('mobile:')) {
        positions['mobile'] = cursor.substring(7);
      } else if (!mentions && cursor.startsWith('desktop:')) {
        positions['desktop'] = cursor.substring(8);
      } else {
        throw const FormatException();
      }
      if (positions['category'] != category.name ||
          (mentions && positions['account'] != expected) ||
          positions.keys.any((key) => !allowedKeys.contains(key)) ||
          (positions.containsKey('desktopCoveredMobile') &&
              (positions['desktopCoveredMobile'] != true ||
                  positions.containsKey('desktop') ||
                  !positions.containsKey('mobileSignature') ||
                  (int.tryParse('${positions['mobile']}') ?? 0) < 2)) ||
          (!positions.containsKey('mobile') &&
              !positions.containsKey('desktop')) ||
          (positions.containsKey('mobileSignature') &&
              positions['mobileSignature'] is! String) ||
          (positions.containsKey('mobile') &&
              (positions['mobile'] is! String ||
                  (int.tryParse(positions['mobile']) ?? 0) < 1)) ||
          (positions.containsKey('desktop') &&
              positions['desktop'] is! String)) {
        throw const FormatException();
      }
    } catch (_) {
      throw const FeedException(Copy.unableToLoadTheNextPageRefresh);
    }
  }
  Object? failure;
  String? mobileSignature = positions['mobileSignature'] as String?;
  Future<(String, MessagePage?, String?)> read(String source) async {
    final position = positions[source];
    if (position is! String) return (source, null, null);
    final desktop = source == 'desktop';
    try {
      final result = await fetchMessageSource(
          ctx, kind, desktop ? 1 : int.parse(position),
          desktop: desktop,
          category: category,
          cursor: desktop && position.isNotEmpty ? position : null);
      final signature =
          sha256.convert(utf8.encode(jsonEncode(result.sourceIds))).toString();
      final repeated = !desktop &&
          result.sourceIds.isNotEmpty &&
          signature == mobileSignature;
      if (!desktop) mobileSignature = signature;
      return (
        source,
        result,
        repeated ? null : result.nextCursor?.substring(source.length + 1)
      );
    } catch (error) {
      // The preceding desktop terminal page already included every mobile
      // row from that batch. If the speculative mobile continuation has no
      // payload, stop this optional source until the next full refresh.
      if (!desktop &&
          positions['desktopCoveredMobile'] == true &&
          error is UnavailableMobileNotifications) {
        return (
          source,
          const MessagePage([],
              source: 'mobile', sourceIds: [], hasMore: false),
          null
        );
      }
      if (failure is! FeedException ||
          (error is FeedException && error.needsSession)) failure = error;
      // An unavailable page stays pending. A source with no valid login can
      // be rediscovered on refresh after the user restores that site session.
      // A mobile feed that does not exist for this account will not appear
      // on a retried first page either (matching likes), and a trailing
      // `mobile: 1` request would only fail again. Later pages stay pending.
      final unavailable =
          !desktop && cursor == null && error is UnavailableMobileNotifications;
      final retry = !unavailable &&
          (cursor != null || !(error is FeedException && error.needsSession));
      return (source, null, retry ? position : null);
    }
  }

  final results =
      await readPrimaryMessageSources(positions, cursor, read, () => failure);
  ctx.ensureCurrent(identity);
  final completed = results.map((result) => result.$2).nonNulls.toList();
  if (completed.isEmpty)
    throw failure is FeedException
        ? failure!
        : const FeedException(Copy.unableToLoadNotificationsTryAgain);
  final merged = <String, MessageEntry>{};
  for (final page in completed) {
    for (final entry in page.items) {
      final previous = merged[entry.id];
      merged[entry.id] = previous == null
          ? entry
          : previous.supplementFrom(entry,
              includePostMetadata: mentions || comments);
    }
  }
  // Sparse comment rows and tombstones can omit the actor. Match them only
  // when a single full identity exists for the comment ID.
  List<MessageEntry>? incompleteEntries;
  for (final entry in merged.values) {
    if ((comments || entry.deleted || entry.postDeleted) &&
        entry.id.endsWith(':')) {
      (incompleteEntries ??= []).add(entry);
    }
  }
  if (incompleteEntries != null) {
    for (final incomplete in incompleteEntries) {
      String? singleMatch;
      var multiple = false;
      for (final key in merged.keys) {
        if (key != incomplete.id && key.startsWith(incomplete.id)) {
          if (singleMatch != null) {
            multiple = true;
            break;
          }
          singleMatch = key;
        }
      }
      if (!multiple && singleMatch != null) {
        final previous = merged[singleMatch]!;
        merged.remove(incomplete.id);
        merged[previous.id] = previous.supplementFrom(incomplete,
            includePostMetadata: comments || mentions);
      }
    }
  }
  final mobile = results.first.$2;
  final desktop = results.last.$2;
  if (merged.isEmpty && failure != null) {
    if (cursor == null &&
        desktop != null &&
        desktop.items.isEmpty &&
        !desktop.hasMore &&
        failure is UnavailableMobileNotifications) {
      return const MessagePage([],
          source: 'desktop', sourceIds: [], hasMore: false);
    }
    throw failure is FeedException
        ? failure!
        : const FeedException(Copy.unableToLoadNotificationsTryAgain);
  }
  final ordered = sortMessageEntriesByTime(merged.values);
  final next = <String, dynamic>{
    for (final (source, _, position) in results)
      if (position != null) source: position
  };
  final desktopCoveredMobile = mentions &&
      (cursor == null || positions['desktop'] != '') &&
      next.containsKey('mobile') &&
      mobile != null &&
      mobile.sourceIds.isNotEmpty &&
      desktop != null &&
      !desktop.hasMore &&
      desktop.sourceIds.toSet().containsAll(mobile.sourceIds);
  String? singleSource = completed.first.source;
  for (var i = 1; i < completed.length; i++) {
    if (completed[i].source != singleSource) {
      singleSource = null;
      break;
    }
  }
  return MessagePage(
    ordered,
    source: singleSource,
    sourceIds: mergeMessageSourceIds(completed),
    hasMore: next.isNotEmpty,
    nextCursor: next.isEmpty
        ? null
        : '$prefix${jsonEncode({
                'category': category.name,
                if (mentions) 'account': expected,
                ...next,
                if (desktopCoveredMobile) 'desktopCoveredMobile': true,
                if (next.containsKey('mobile') && mobileSignature != null)
                  'mobileSignature': mobileSignature
              })}',
  );
}
