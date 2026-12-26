import 'package:material_ui/material_ui.dart';

import '../../reading/reading_position.dart';
import '../../reading/reading_position_settings.dart';
import '../../reading/return_to_reading_controller.dart';
import '../feed_controller.dart';
import '../feed_data.dart';
import '../feed_list.dart';

typedef FeedRows = ({
  List<List<WeiboPost>> items,
  Map<String, int> indexes,
});

typedef PendingPrependReveal = ({
  String owner,
  double? oldMinExtent,
  double? basePixels,
  TimelinePrependKind kind,
  String? boundaryId,
  int prependRevision,
});

FeedRows groupFeedRows(
  Iterable<WeiboPost> posts,
  bool group,
  Set<String> gaps, {
  bool reverse = false,
}) {
  final rows = <List<WeiboPost>>[];
  for (final post in posts) {
    final original = post.retweet?.id;
    if (group &&
        original != null &&
        original.isNotEmpty &&
        rows.isNotEmpty &&
        rows.last.first.retweet?.id == original &&
        !gaps.contains(post.id)) {
      rows.last.add(post);
    } else {
      rows.add([post]);
    }
  }
  if (reverse) {
    for (var i = 0, j = rows.length - 1; i < j; i++, j--) {
      final first = rows[i];
      rows[i] = rows[j];
      rows[j] = first;
    }
  }
  final indexes = {
    for (final (index, row) in rows.indexed) row.first.id: index
  };
  return (items: rows, indexes: indexes);
}

/// Shared timeline state for [FeedList], composed with reading-position and
/// prepend-reveal mixins.
abstract class FeedListStateBase extends State<FeedList>
    with AutomaticKeepAliveClientMixin {
  ScrollController? ownedScroll;
  final centerSliver = GlobalKey();
  final postKeys = <String, GlobalKey>{};
  String? centerPost;
  String? renderedOwner;
  int? renderedReadingRevision;
  int? renderedSessionRestoreRevision;
  List<WeiboPost>? indexedPosts;
  Map<String, int> postIndexes = const {};
  (List<WeiboPost>, int, bool, Set<String>)? groupedInput;
  late FeedRows olderRows, newerRows;
  late final readingViewport = ReadingViewport(keys: postKeys);
  late final returnOffer = ReturnToReadingController(() => setState(() {}));

  int positionRevision = 0;
  bool returning = false;
  bool jumpingToNewest = false;
  bool revealingPrepended = false;
  bool userDragging = false;
  String? renderedTimelineHead;
  PendingPrependReveal? pendingReveal;
  int userInteractionRevision = 0;
  late int handledPrependRevision = widget.controller.timelinePrependRevision;
  FeedController? observedController;
  bool indicatorRefreshing = false;
  late int renderedStandardRefreshRevision =
      widget.controller.standardRefreshRevision;

  ScrollController get scroll =>
      widget.scrollController ?? (ownedScroll ??= ScrollController());

  bool get hasDimensions =>
      scroll.hasClients && scroll.position.hasContentDimensions;

  @override
  bool get wantKeepAlive => true;

  bool get homeReadingEnabled =>
      ReadingPositionSettings.enabled(ReadingPositionOption.home).value;

  bool get returnToReadingEnabled =>
      widget.enableReturnToReading && homeReadingEnabled;

  void resetReturnTracking() => returnOffer.reset();

  void dismissReturnToReading() {
    returnOffer.dismiss();
  }

  void syncPostIndexes(List<WeiboPost> posts) {
    if (identical(indexedPosts, posts)) return;
    indexedPosts = posts;
    postIndexes = {for (final (index, post) in posts.indexed) post.id: index};
    postKeys.removeWhere((id, _) => !postIndexes.containsKey(id));
  }
}
