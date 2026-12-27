import 'package:material_ui/material_ui.dart';

import '../../detail/post_actions.dart';
import '../../detail/post_detail_page.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../../ui/responsive_reading_layout.dart';
import '../../widgets/auto_pagination.dart';
import '../feed_controller.dart';
import '../feed_data.dart';
import '../feed_list.dart';
import '../feed_refresh_settings.dart';
import '../grouped_repost_card.dart';
import '../post_card.dart';
import 'feed_list_base.dart';

ValueChanged<WeiboPost>? _resolveOpenPost(
  BuildContext context,
  FeedList feed,
  ValueChanged<WeiboPost>? onOpenPost,
) {
  if (onOpenPost == null) return null;
  final api = feed.detailApi;
  if (api == null) return onOpenPost;
  return (post) {
    if (DetailPaneScope.maybeOpen(
      context,
      (_) => PostDetailPage(initial: post, api: api),
    )) {
      return;
    }
    onOpenPost(post);
  };
}

SliverList buildFeedSegment({
  required FeedRows rows,
  required FeedList feed,
  required Map<String, GlobalKey> postKeys,
  required ValueChanged<WeiboPost>? onOpenPost,
  Key? key,
}) {
  final (:items, :indexes) = rows;
  final controller = feed.controller;
  return SliverList(
    key: key,
    delegate: SliverChildBuilderDelegate(
      (context, index) {
        final row = items[index];
        final first = row.first;
        final open = _resolveOpenPost(context, feed, onOpenPost);
        Widget buildPost(WeiboPost post) => _buildFeedCard(
              feed: feed,
              post: post,
              showBottomDivider: row.length == 1,
              onOpenPost: open,
              key: postKeys.putIfAbsent(post.id, GlobalKey.new),
            );
        final content = row.length == 1
            ? buildPost(first)
            : GroupedRepostCard(
                key: ValueKey('grouped-repost-${first.id}'),
                posts: row,
                buildPost: (post) => RepaintBoundary(
                  key: ValueKey(post.id),
                  child: buildPost(post),
                ),
                postFooter: feed.postFooter,
                readingKey: (id) => postKeys.putIfAbsent(id, GlobalKey.new),
                onOpen: open,
                getJson: feed.detailApi?.getJson,
              );
        return KeyedSubtree(
          key: ValueKey(first.id),
          child: RepaintBoundary(
            child: ResponsiveReadingPadding(
              child: !controller.hasGapBefore(first.id)
                  ? content
                  : Column(children: [
                      _buildFeedGap(context, feed, first.id),
                      content,
                    ]),
            ),
          ),
        );
      },
      childCount: items.length,
      addRepaintBoundaries: false,
      findChildIndexCallback: (key) =>
          key is ValueKey<String> ? indexes[key.value] : null,
    ),
  );
}

Widget _buildFeedGap(BuildContext context, FeedList feed, String id) {
  final controller = feed.controller;
  final strings = AppLocalizations.of(context)!;
  final failed = controller.hasGapError(id);
  return Padding(
    padding: const EdgeInsets.all(8),
    child: controller.canFillGap(id)
        ? AppPillButton(
            key: ValueKey('timeline-gap-$id'),
            compact: true,
            destructive: failed,
            icon: failed ? Icons.refresh_rounded : Icons.expand_more,
            label: Text(
              failed
                  ? strings.feedGapLoadFailedTapRetry
                  : strings.continueTimelineGap,
            ),
            onPressed: controller.loading || !feed.hasSession
                ? null
                : () => controller.fillGap(id),
          )
        : Text(strings.timelineGapUnavailable),
  );
}

Widget _buildFeedCard({
  required FeedList feed,
  required WeiboPost post,
  required bool showBottomDivider,
  required ValueChanged<WeiboPost>? onOpenPost,
  Key? key,
}) =>
    Builder(builder: (context) {
      final actions = PostActions.maybeOf(context);
      final canDislike = post.negativeFeedback != null &&
          feed.hasSession &&
          !feed.sessionPending &&
          actions != null &&
          actions.canSubmitNegativeFeedback;
      return PostCard(
        key: key ?? ValueKey(post.id),
        showBottomDivider: showBottomDivider,
        post: post,
        footer: feed.postFooter?.call(context, post),
        timelineImages: true,
        canBookmark: feed.hasSession && !feed.sessionPending,
        showFullTextLink: feed.showFullTextLink,
        getJson: feed.detailApi?.getJson,
        onNotInterested: !canDislike
            ? null
            : () async {
                await actions.submitNotInterested(post);
                feed.controller.removePost(post.id);
              },
        onOpen: onOpenPost == null ? null : () => onOpenPost(post),
        onOpenRetweet: onOpenPost,
      );
    });

Widget? buildFeedTopRefreshBar({
  required FeedController controller,
  required bool indicatorRefreshing,
  required double topContentInset,
}) {
  if (!controller.refreshing ||
      indicatorRefreshing ||
      controller.posts.isEmpty) {
    return null;
  }
  return Positioned(
    top: topContentInset,
    left: 0,
    right: 0,
    child: const IgnorePointer(
      child: LinearProgressIndicator(
        key: ValueKey('feed-top-refresh-bar'),
        minHeight: 2,
      ),
    ),
  );
}

Widget buildFeedFooter({
  required FeedList feed,
  required FeedController controller,
}) =>
    ResponsiveReadingPadding(
      child: _buildFeedFooterContent(feed: feed, controller: controller),
    );

Widget _buildFeedFooterContent({
  required FeedList feed,
  required FeedController controller,
}) {
  final empty = controller.posts.isEmpty;
  if ((controller.loading && controller.loadingGapId == null) ||
      (feed.sessionPending && empty)) {
    return PaginationFooter(
        loading: true, hasMore: false, onLoadMore: controller.loadMore);
  }
  if (!feed.hasSession && !feed.canStartGuestSession && empty) {
    return AppStateView(
        icon: Icons.language_rounded,
        title: Copy.logInToViewPosts,
        detail: Copy.logInToSeeYourFollowingFeed,
        actions: [
          FilledButton.icon(
              onPressed: feed.onOpenSession,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const UiText(Copy.logInToWeibo)),
        ]);
  }
  if (controller.error case final error?) {
    return PaginationFooter(
      loading: false,
      hasMore: controller.hasMore,
      error: error.displayMessage,
      diagnosticTag: error.diagnosticTag,
      onLoadMore: controller.loadMore,
      onRetry: controller.retry,
      actions: [
        if (error.needsSession)
          TextButton(
              onPressed: feed.onOpenSession,
              child: const UiText(Copy.logInToWeibo)),
      ],
    );
  }
  if (empty && !controller.hasMore) {
    return AppStateView(
        icon: Icons.view_timeline_outlined,
        title: controller.attempted ? feed.emptyTitle : Copy.readyToBrowse,
        detail: controller.attempted
            ? Copy.noContentReturnedPullDownToRefresh
            : Copy.pullDownToLoadNewPosts,
        actions: [
          TextButton.icon(
              onPressed: () => controller.refresh(
                  snapToNewest: FeedRefreshSettings.refreshOrder.value ==
                      FeedRefreshOrder.newestFirst),
              icon: const Icon(Icons.refresh_rounded),
              label: const UiText(Copy.refresh))
        ]);
  }
  return PaginationFooter(
      loading: controller.loading,
      hasMore: controller.hasMore,
      onLoadMore: controller.loadMore,
      endLabel: Copy.youReAllCaughtUp);
}
