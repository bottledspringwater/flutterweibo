import '../feed/feed_data.dart' show parseWeiboTime;
import 'post_detail_api.dart';

/// A single node in a strong-linked sub-comment conversation chain.
sealed class ReplyChainNode {
  const ReplyChainNode();
}

/// A loaded comment in the conversation chain.
final class LoadedReplyChainNode extends ReplyChainNode {
  const LoadedReplyChainNode({
    required this.entry,
    this.isRoot = false,
    this.isFocus = false,
    this.isDirectChild = false,
  });

  final DetailEntry entry;
  final bool isRoot;
  final bool isFocus;
  final bool isDirectChild;
}

/// A placeholder for an ancestor comment that is deleted or not yet loaded.
final class MissingReplyChainNode extends ReplyChainNode {
  const MissingReplyChainNode({
    required this.id,
    required this.deleted,
    this.summary,
  });

  final String id;
  final bool deleted;
  final ReplyTargetSummary? summary;
}

/// Resolved strong-link conversation chain centered around [focusId].
class ReplyChain {
  const ReplyChain({
    required this.focusId,
    required this.nodes,
    required this.hasUnloadedAncestor,
  });

  final String focusId;
  final List<ReplyChainNode> nodes;
  final bool hasUnloadedAncestor;
}

/// Returns true only when [entry] participates in an explicit `reply_comment`
/// chain (either replying to a non-root sub-comment or having a strong-linked child).
bool hasStrongReplyChain({
  required DetailEntry root,
  required DetailEntry entry,
  required Iterable<DetailEntry> loadedReplies,
  Set<String> deletedIds = const {},
}) {
  if (entry.id == root.id || deletedIds.contains(entry.id)) return false;
  final targetId = entry.replyToId?.trim();
  if (targetId != null &&
      targetId.isNotEmpty &&
      targetId != '0' &&
      targetId != entry.id &&
      targetId != root.id) {
    return true;
  }
  for (final other in loadedReplies) {
    if (other.id != entry.id &&
        !deletedIds.contains(other.id) &&
        other.replyToId == entry.id) {
      return true;
    }
  }
  return false;
}

/// Builds the upward strong-linked ancestor chain from [focus] toward [root],
/// plus direct strong-linked children of [focus] sorted oldest first.
ReplyChain buildStrongReplyChain({
  required DetailEntry root,
  required DetailEntry focus,
  required Iterable<DetailEntry> loadedReplies,
  Set<String> deletedIds = const {},
  bool includeRoot = true,
}) {
  final byId = <String, DetailEntry>{
    for (final reply in root.replies) reply.id: reply,
    for (final reply in loadedReplies) reply.id: reply,
    focus.id: focus,
  };

  final visited = <String>{focus.id, root.id};
  final ancestorsReversed = <ReplyChainNode>[];
  var hasUnloadedAncestor = false;
  var currentId = focus.replyToId?.trim();
  var currentSummary = focus.replyTarget;

  while (currentId != null &&
      currentId.isNotEmpty &&
      currentId != '0' &&
      currentId != root.id &&
      !visited.contains(currentId) &&
      ancestorsReversed.length < 50) {
    visited.add(currentId);
    final existing = byId[currentId];
    if (deletedIds.contains(currentId)) {
      ancestorsReversed.add(MissingReplyChainNode(
        id: currentId,
        deleted: true,
        summary: currentSummary,
      ));
      currentId =
          (existing?.replyToId ?? currentSummary?.parentReplyId)?.trim();
      currentSummary = existing?.replyTarget;
    } else if (existing != null) {
      ancestorsReversed.add(LoadedReplyChainNode(entry: existing));
      currentId = existing.replyToId?.trim();
      currentSummary = existing.replyTarget;
    } else {
      hasUnloadedAncestor = true;
      ancestorsReversed.add(MissingReplyChainNode(
        id: currentId,
        deleted: false,
        summary: currentSummary,
      ));
      currentId = currentSummary?.parentReplyId?.trim();
      currentSummary = null;
    }
  }

  final directChildren = [
    for (final entry in byId.values)
      if (entry.id != focus.id &&
          entry.id != root.id &&
          !deletedIds.contains(entry.id) &&
          !visited.contains(entry.id) &&
          entry.replyToId == focus.id)
        entry,
  ];
  final sortedChildren = _sortOldestFirst(directChildren);

  final nodes = <ReplyChainNode>[
    if (includeRoot) LoadedReplyChainNode(entry: root, isRoot: true),
    ...ancestorsReversed.reversed,
    LoadedReplyChainNode(entry: focus, isFocus: true),
    for (final child in sortedChildren)
      LoadedReplyChainNode(entry: child, isDirectChild: true),
  ];

  return ReplyChain(
    focusId: focus.id,
    nodes: List.unmodifiable(nodes),
    hasUnloadedAncestor: hasUnloadedAncestor,
  );
}

List<DetailEntry> _sortOldestFirst(List<DetailEntry> entries) {
  if (entries.length < 2) return entries;
  final keyed = [
    for (final (index, entry) in entries.indexed)
      (
        entry: entry,
        index: index,
        time: parseWeiboTime(entry.time.trim()),
        id: BigInt.tryParse(entry.id),
      ),
  ];
  keyed.sort((a, b) {
    final time = _compareOldestFirst(a.time, b.time);
    if (time != 0) return time;
    final id = _compareOldestFirst(a.id, b.id);
    if (id != 0) return id;
    return a.index.compareTo(b.index);
  });
  return [for (final item in keyed) item.entry];
}

int _compareOldestFirst<T extends Comparable<T>>(T? a, T? b) {
  if (a == null) return b == null ? 0 : 1;
  if (b == null) return -1;
  return a.compareTo(b);
}
