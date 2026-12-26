import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/profile/subscription_feed.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/widgets/auto_pagination.dart';

class SubscriptionsTimelineView extends StatelessWidget {
  const SubscriptionsTimelineView({
    super.key,
    required this.uid,
    required this.topContentInset,
    required this.padding,
    required this.scrollController,
    required this.initializing,
    required this.initialError,
    required this.indicatorRefreshing,
    required this.feed,
    required this.getJson,
    this.header,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onRetry,
    required this.onOpenPost,
  });

  final String uid;
  final double topContentInset;
  final EdgeInsets? padding;
  final ScrollController scrollController;
  final bool initializing;
  final Object? initialError;
  final bool indicatorRefreshing;
  final SubscriptionFeedController feed;
  final Future<Map<String, dynamic>> Function(Uri) getJson;
  final Widget? header;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onLoadMore;
  final VoidCallback onRetry;
  final ValueChanged<WeiboPost> onOpenPost;

  @override
  Widget build(BuildContext context) {
    return AppRefreshIndicator(
      key: ValueKey(('subscription-feed', uid)),
      onRefresh: onRefresh,
      edgeOffset: topContentInset,
      child: Stack(
        children: [
          AutoPagination(
            enabled: !initializing &&
                !feed.loading &&
                feed.attempted &&
                feed.error == null &&
                feed.hasMore,
            progress: (feed.pages, feed.posts.length),
            onLoadMore: onLoadMore,
            child: ListView.builder(
              key: PageStorageKey('subscription-timeline:$uid'),
              controller: scrollController,
              padding: padding,
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: feed.posts.length + (header == null ? 1 : 2),
              itemBuilder: (context, index) {
                if (header != null) {
                  if (index == 0) return header!;
                  index--;
                }
                if (index < feed.posts.length) {
                  final post = feed.posts[index];
                  return PostCard(
                    post: post,
                    getJson: getJson,
                    showFullTextLink: true,
                    timelineImages: true,
                    onOpen: () => onOpenPost(post),
                    onOpenRetweet: onOpenPost,
                  );
                }
                if (!initializing &&
                    !feed.loading &&
                    !feed.attempted &&
                    initialError == null &&
                    feed.error == null &&
                    feed.posts.isEmpty) {
                  return AppStateView(
                    icon: Icons.view_timeline_outlined,
                    title: Copy.readyToBrowse,
                    detail: Copy.pullDownToLoadNewPosts,
                    actions: [
                      TextButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const UiText(Copy.refresh),
                      ),
                    ],
                  );
                }
                return PaginationFooter(
                  loading: initializing || feed.loading,
                  hasMore: feed.hasMore,
                  error: initialError ?? feed.error?.displayMessage,
                  onLoadMore: onLoadMore,
                  onRetry: onRetry,
                  endLabel: feed.posts.isEmpty
                      ? Copy.noPostsAvailable
                      : Copy.youReAllCaughtUp,
                );
              },
            ),
          ),
          if (feed.loading && feed.posts.isNotEmpty && !indicatorRefreshing)
            Positioned(
              top: topContentInset,
              left: 0,
              right: 0,
              child: const IgnorePointer(
                child: LinearProgressIndicator(
                  key: ValueKey('subscriptions-top-refresh-bar'),
                  minHeight: 2,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
