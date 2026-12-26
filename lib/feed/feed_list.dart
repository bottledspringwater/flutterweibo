import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../l10n/ui_text.dart';
import '../reading/reading_position_settings.dart';
import '../ui/app_ui.dart';
import '../widgets/auto_pagination.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import 'feed_controller.dart';
import 'feed_data.dart';
import 'feed_refresh_settings.dart';
import 'list/feed_list_base.dart';
import 'list/feed_prepend_reveal.dart';
import 'list/feed_reading_position.dart';
import 'list/feed_slivers.dart';
import 'repost_grouping_settings.dart';

typedef ReadingFeedButton = AppFloatingPill;

class FeedList extends StatefulWidget {
  const FeedList(
      {super.key,
      required this.controller,
      required this.storageKey,
      required this.hasSession,
      required this.onOpenSession,
      this.scrollController,
      this.canStartGuestSession = false,
      this.sessionPending = false,
      this.refreshHaptics = true,
      this.header,
      this.postFooter,
      this.topContentInset = 0,
      this.onRefresh,
      this.bottomOverlayClearance,
      this.detailApi,
      this.showFullTextLink = false,
      this.enableReturnToReading = true,
      this.emptyTitle = Copy.noPostsYet});
  final Object emptyTitle;
  final PostDetailApi? detailApi;
  final bool showFullTextLink;
  final bool enableReturnToReading;
  final FeedController controller;
  final ScrollController? scrollController;
  final String storageKey;
  final bool hasSession;
  final bool canStartGuestSession;
  final bool sessionPending;
  final bool refreshHaptics;
  final Widget? header;
  final Widget Function(BuildContext, WeiboPost)? postFooter;
  final double topContentInset;
  final FutureOr<bool> Function()? onRefresh;
  final double? bottomOverlayClearance;
  final VoidCallback onOpenSession;
  @override
  State<FeedList> createState() => _FeedListState();
}

class _FeedListState extends FeedListStateBase
    with FeedListReadingMixin, FeedListPrependMixin {
  late final _topHandler = handleScrollToTop;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) resetReturnTracking();
  }

  @override
  void initState() {
    super.initState();
    _attachController();
    ReadingPositionSettings.enabled(ReadingPositionOption.home)
        .addListener(onHomeReadingSettingChanged);
    registerScrollToTopHandler(scroll, _topHandler);
  }

  @override
  void didUpdateWidget(covariant FeedList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.storageKey != widget.storageKey) {
      positionRevision++;
      userInteractionRevision++;
      handledPrependRevision = widget.controller.timelinePrependRevision;
      revealingPrepended = false;
      userDragging = false;
      pendingReveal = null;
      renderedTimelineHead = null;
      if (oldWidget.controller != widget.controller) _attachController();
      renderedOwner = null;
      renderedSessionRestoreRevision = null;
      resetReturnTracking();
      returning = false;
      jumpingToNewest = false;
      renderedStandardRefreshRevision =
          widget.controller.standardRefreshRevision;
      postKeys.clear();
    } else if (oldWidget.enableReturnToReading !=
            widget.enableReturnToReading &&
        !widget.enableReturnToReading) {
      resetReturnTracking();
      returning = false;
    }
    if (oldWidget.scrollController != widget.scrollController) {
      resetReturnTracking();
      final oldScroll = oldWidget.scrollController ?? ownedScroll;
      if (oldScroll != null) {
        unregisterScrollToTopHandler(oldScroll, _topHandler);
      }
      registerScrollToTopHandler(scroll, _topHandler);
    }
  }

  @override
  void dispose() {
    observedController?.removeListener(onControllerChanged);
    userInteractionRevision++;
    positionRevision++;
    ReadingPositionSettings.enabled(ReadingPositionOption.home)
        .removeListener(onHomeReadingSettingChanged);
    unregisterScrollToTopHandler(scroll, _topHandler);
    ownedScroll?.dispose();
    returnOffer.dispose();
    super.dispose();
  }

  void _attachController() {
    observedController?.removeListener(onControllerChanged);
    observedController = widget.controller..addListener(onControllerChanged);
  }

  void _updateRows(List<WeiboPost> posts, int center) {
    final group = RepostGroupingSettings.enabled.value;
    final gaps = widget.controller.timelineGapIds;
    final input = (posts, center, group, gaps);
    if (groupedInput == input) return;
    groupedInput = input;
    newerRows = groupFeedRows(posts.take(center), group, gaps, reverse: true);
    olderRows = groupFeedRows(posts.skip(center), group, gaps);
  }

  SliverList _segment(FeedRows rows, {Key? key}) => buildFeedSegment(
        rows: rows,
        feed: widget,
        postKeys: postKeys,
        onOpenPost: widget.detailApi == null ? null : _openPost,
        key: key,
      );

  void _openPost(WeiboPost post) {
    saveReadingPosition();
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PostDetailPage(initial: post, api: widget.detailApi!)));
  }

  Widget _timeline(BuildContext context, List<WeiboPost> posts) {
    final controller = widget.controller;
    var triggerDeferredReveal = false;
    if (renderedOwner != controller.readingOwner ||
        renderedReadingRevision != controller.readingRevision) {
      final sessionChanged = renderedOwner != controller.readingOwner ||
          renderedSessionRestoreRevision != controller.sessionRestoreRevision;
      if (renderedOwner != controller.readingOwner) {
        userInteractionRevision++;
        jumpingToNewest = false;
        userDragging = false;
        pendingReveal = null;
        renderedTimelineHead = null;
      }
      final prevHandled = handledPrependRevision;
      revealingPrepended = false;
      renderedReadingRevision = controller.readingRevision;
      renderedSessionRestoreRevision = controller.sessionRestoreRevision;
      renderedOwner = controller.readingOwner;
      positionRevision++;
      if (sessionChanged) resetReturnTracking();
      returning = false;
      renderedStandardRefreshRevision = controller.standardRefreshRevision;
      centerPost = homeReadingEnabled ? controller.readingAnchor : null;
      postKeys.clear();
      triggerDeferredReveal = FeedRefreshSettings.refreshOrder.value ==
              FeedRefreshOrder.oldestFirst &&
          controller.timelinePrependRevision != prevHandled &&
          controller.lastPrependKind == TimelinePrependKind.refresh &&
          centerPost != null &&
          centerPost == controller.lastPrependBoundaryId;
      handledPrependRevision = controller.timelinePrependRevision;
    }
    syncPostIndexes(posts);
    final keepSessionAnchor = homeReadingEnabled ||
        FeedRefreshSettings.refreshOrder.value == FeedRefreshOrder.oldestFirst;
    if (!keepSessionAnchor || !postIndexes.containsKey(centerPost)) {
      centerPost = posts.first.id;
    }
    final center = postIndexes[centerPost]!;
    if (triggerDeferredReveal && center > 0 && renderedOwner != null) {
      final deferredOwner = renderedOwner!;
      final expectedHead = posts.first.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !identical(controller, widget.controller) ||
            controller.readingOwner != deferredOwner ||
            userDragging ||
            returning ||
            jumpingToNewest ||
            !hasDimensions) return;
        unawaited(revealPrependedPosts(
          controller: controller,
          owner: deferredOwner,
          oldMinExtent: 0.0,
          basePixels: 0.0,
          isGapFill: false,
          expectedHead: expectedHead,
        ));
      });
    }
    renderedTimelineHead = posts.first.id;
    _updateRows(posts, center);

    return Stack(children: [
      NotificationListener<ScrollNotification>(
        onNotification: handleScrollNotification,
        child: LayoutBuilder(builder: (context, constraints) {
          final inset = widget.topContentInset;
          return CustomScrollView(
            key: ValueKey(renderedOwner),
            controller: scroll,
            center: centerSliver,
            anchor: center > 0 && constraints.maxHeight > 0
                ? (inset / constraints.maxHeight).clamp(0.0, 1.0)
                : 0,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (inset > 0)
                SliverToBoxAdapter(
                  key: const ValueKey('timeline-newer-inset'),
                  child: SizedBox(height: center > 0 ? inset : 0),
                ),
              _segment(newerRows,
                  key: const ValueKey('timeline-newer-segment')),
              SliverMainAxisGroup(
                key: centerSliver,
                slivers: [
                  if (center == 0 && inset > 0)
                    SliverToBoxAdapter(child: SizedBox(height: inset)),
                  if (widget.header case final header?)
                    SliverToBoxAdapter(child: header),
                  _segment(olderRows),
                ],
              ),
              SliverToBoxAdapter(
                  child: buildFeedFooter(feed: widget, controller: controller)),
              SliverToBoxAdapter(
                child:
                    SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
              ),
            ],
          );
        }),
      ),
      if (buildFeedTopRefreshBar(
        controller: controller,
        indicatorRefreshing: indicatorRefreshing,
        topContentInset: widget.topContentInset,
      )
          case final bar?)
        bar,
      if (returnToReadingEnabled && returnOffer.target != null)
        buildReturnOverlay(context),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedBuilder(
        animation: Listenable.merge([
          widget.controller,
          FeedRefreshSettings.refreshOrder,
          RepostGroupingSettings.enabled,
          ReadingPositionSettings.enabled(ReadingPositionOption.home),
        ]),
        builder: (context, _) {
          final controller = widget.controller;
          final posts = controller.posts;
          if (controller.readingOwner != null && posts.isNotEmpty) {
            return AutoPagination(
                enabled: !controller.loading &&
                    controller.error == null &&
                    controller.hasMore &&
                    widget.hasSession &&
                    !widget.sessionPending,
                progress: (
                  controller.readingOwner,
                  posts.length,
                  controller.nextCursor?.parameters.toString()
                ),
                onLoadMore: controller.loadMore,
                child: AppRefreshIndicator(
                  edgeOffset: widget.topContentInset,
                  haptics: widget.refreshHaptics && !widget.sessionPending,
                  onRefresh: refreshFeed,
                  child: _timeline(context, posts),
                ));
          }
          if (renderedStandardRefreshRevision !=
              controller.standardRefreshRevision) {
            renderedStandardRefreshRevision =
                controller.standardRefreshRevision;
            positionRevision++;
            resetReturnTracking();
            returning = false;
            if (FeedRefreshSettings.refreshOrder.value ==
                    FeedRefreshOrder.newestFirst &&
                posts.isNotEmpty) {
              final expectedRevision = positionRevision;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted ||
                    expectedRevision != positionRevision ||
                    !identical(controller, widget.controller) ||
                    !hasDimensions) return;
                final pos = scroll.position;
                if ((pos.pixels - pos.minScrollExtent).abs() >= 0.5) {
                  scroll.jumpTo(pos.minScrollExtent);
                }
              });
            }
          }
          syncPostIndexes(posts);
          if (returnOffer.target != null && posts.isEmpty) {
            returnOffer.reset();
          }
          _updateRows(posts, 0);
          return AutoPagination(
              enabled: !controller.loading &&
                  controller.error == null &&
                  controller.hasMore &&
                  widget.hasSession &&
                  !widget.sessionPending,
              progress: (
                widget.storageKey,
                posts.length,
                controller.nextCursor?.parameters.toString()
              ),
              onLoadMore: controller.loadMore,
              child: AppRefreshIndicator(
                  edgeOffset: widget.topContentInset,
                  haptics: widget.refreshHaptics && !widget.sessionPending,
                  onRefresh: refreshFeed,
                  child: Stack(children: [
                    NotificationListener<ScrollNotification>(
                      onNotification: handleScrollNotification,
                      child: CustomScrollView(
                        key: PageStorageKey(widget.storageKey),
                        controller: scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          if (widget.topContentInset > 0)
                            SliverToBoxAdapter(
                                child:
                                    SizedBox(height: widget.topContentInset)),
                          if (widget.header case final header?)
                            SliverToBoxAdapter(child: header)
                          else
                            const SliverToBoxAdapter(
                                child: SizedBox(height: 12)),
                          _segment(olderRows),
                          SliverToBoxAdapter(
                              child: buildFeedFooter(
                                  feed: widget, controller: controller)),
                          SliverToBoxAdapter(
                              child: SizedBox(
                            height: 24 + MediaQuery.paddingOf(context).bottom,
                          )),
                        ],
                      ),
                    ),
                    if (buildFeedTopRefreshBar(
                      controller: controller,
                      indicatorRefreshing: indicatorRefreshing,
                      topContentInset: widget.topContentInset,
                    )
                        case final bar?)
                      bar,
                    if (returnToReadingEnabled && returnOffer.target != null)
                      buildReturnOverlay(context),
                  ])));
        });
  }
}
