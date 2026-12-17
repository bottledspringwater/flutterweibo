import 'dart:async';
import 'dart:math' as math;

import '../reading/reading_position.dart';
import '../reading/return_to_reading_controller.dart';
import '../reading/reading_position_settings.dart';
import '../widgets/auto_pagination.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import '../ui/app_ui.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollDirection;
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import 'feed_controller.dart';
import 'feed_refresh_settings.dart';
import 'post_card.dart';
import 'grouped_repost_card.dart';
import 'repost_grouping_settings.dart';
import '../detail/post_actions.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import 'feed_data.dart';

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

typedef _FeedRows = ({
  List<List<WeiboPost>> items,
  Map<String, int> indexes,
});

class _FeedListState extends State<FeedList>
    with AutomaticKeepAliveClientMixin {
  ScrollController? _ownedScroll;
  final _centerSliver = GlobalKey();
  final _postKeys = <String, GlobalKey>{};
  String? _centerPost;
  String? _renderedOwner;
  int? _renderedReadingRevision;
  List<WeiboPost>? _indexedPosts;
  Map<String, int> _postIndexes = const {};
  (List<WeiboPost>, int, bool, Set<String>)? _groupedInput;
  late _FeedRows _olderRows, _newerRows;
  late final _readingViewport = ReadingViewport(keys: _postKeys);
  late final _returnOffer = ReturnToReadingController(() => setState(() {}));

  int _positionRevision = 0;
  bool _returning = false;
  bool _jumpingToNewest = false;
  bool _revealingPrepended = false;
  bool _userDragging = false;
  String? _renderedTimelineHead;
  ({
    String owner,
    double? oldMinExtent,
    double? basePixels,
    TimelinePrependKind kind,
    String? boundaryId,
    int prependRevision,
  })? _pendingReveal;
  int _userInteractionRevision = 0;
  late int _handledPrependRevision = widget.controller.timelinePrependRevision;
  FeedController? _observedController;
  bool _indicatorRefreshing = false;
  late int _renderedStandardRefreshRevision =
      widget.controller.standardRefreshRevision;

  bool get _homeReadingEnabled =>
      ReadingPositionSettings.enabled(ReadingPositionOption.home).value;
  bool get _returnToReadingEnabled =>
      widget.enableReturnToReading && _homeReadingEnabled;

  String? _resolveReturnAnchor(ReadingPosition saved) => [
        saved.id,
        ...saved.neighbours
      ].where(_postIndexes.containsKey).firstOrNull;

  void _onHomeReadingSettingChanged() {
    if (!mounted || _homeReadingEnabled) return;
    _positionRevision++;
    _userInteractionRevision++;
    _revealingPrepended = false;
    _userDragging = false;
    _pendingReveal = null;
    _resetReturnTracking();
    _returning = false;
    _jumpingToNewest = false;
    if (FeedRefreshSettings.refreshOrder.value ==
            FeedRefreshOrder.newestFirst &&
        widget.controller.readingOwner != null &&
        widget.controller.posts.isNotEmpty &&
        _centerPost != widget.controller.posts.first.id) {
      if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
        final pos = _scroll.position;
        _scroll.jumpTo(0.0.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      }
      _centerPost = widget.controller.posts.first.id;
    }
    setState(() {});
  }

  ReadingPosition? _captureCurrentReadingPosition() {
    if (!_scroll.hasClients || widget.controller.posts.isEmpty) return null;
    return _readingViewport.capture(
      _scroll,
      widget.controller.posts.map((p) => p.id).toList(),
    );
  }

  void _resetReturnTracking() => _returnOffer.reset();

  void _dismissReturnToReading() {
    _returnOffer.dismiss();
  }

  Future<void> _handleScrollToTop() async {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    if (widget.controller.readingOwner != null &&
        widget.controller.posts.isNotEmpty &&
        _homeReadingEnabled) {
      return _showNewest(haptic: false);
    }
    final position = _scroll.position;
    if (_returnToReadingEnabled) {
      _returnOffer.beforeJump(position, _captureCurrentReadingPosition);
    }
    if ((position.pixels - position.minScrollExtent).abs() >= 1) {
      _scroll.jumpTo(position.minScrollExtent);
    }
  }

  Future<void> _showNewest({bool haptic = true}) async {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final position = _scroll.position;
    final newestId = widget.controller.posts.firstOrNull?.id;
    final needsRecenter = widget.controller.readingOwner != null &&
        newestId != null &&
        _centerPost != newestId;
    if (_returnToReadingEnabled) {
      _returnOffer.beforeJump(position, _captureCurrentReadingPosition,
          recenter: needsRecenter);
    }
    if (!needsRecenter &&
        (position.pixels - position.minScrollExtent).abs() < 1) {
      return;
    }
    if (haptic) unawaited(AppHaptics.light(context));
    final revision = ++_positionRevision;
    _revealingPrepended = false;
    _pendingReveal = null;
    _jumpingToNewest = true;
    try {
      if (needsRecenter) {
        // Stop any momentum at zero before re-centering so Viewport never
        // clamps or bounces from a stale negative scroll offset.
        _scroll.jumpTo(
          0.0.clamp(position.minScrollExtent, position.maxScrollExtent),
        );
        if (!mounted || revision != _positionRevision) return;
        setState(() {
          _centerPost = newestId;
        });
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || revision != _positionRevision || !_scroll.hasClients) {
          return;
        }
        final settled = _scroll.position;
        if (settled.hasContentDimensions &&
            (settled.pixels - settled.minScrollExtent).abs() >= 0.5) {
          _scroll.jumpTo(settled.minScrollExtent);
        }
      } else {
        _scroll.jumpTo(position.minScrollExtent);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || revision != _positionRevision || !_scroll.hasClients) {
          return;
        }
        final settled = _scroll.position;
        if (settled.hasContentDimensions &&
            (settled.pixels - settled.minScrollExtent).abs() >= 1) {
          _scroll.jumpTo(settled.minScrollExtent);
        }
      }
    } finally {
      if (revision == _positionRevision) {
        _jumpingToNewest = false;
      }
    }
  }

  Future<void> _returnToReading() async {
    BottomTabTapGuardScope.maybeOf(context)?.call();
    final saved = _returnOffer.target, controller = widget.controller;
    if (saved == null || _returning) return;
    unawaited(AppHaptics.light(context));
    _returnOffer.dismiss();
    final anchorId = _resolveReturnAnchor(saved);
    if (anchorId == null) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('zh'));
      showAppToast(context, strings.returnToReadingUpdated);
      return;
    }
    final owner = controller.readingOwner, revision = ++_positionRevision;
    _pendingReveal = null;
    final readingRevision = controller.readingRevision;
    final canRecenter = owner != null && _centerPost != anchorId;
    if (canRecenter &&
        _scroll.hasClients &&
        _scroll.position.hasContentDimensions) {
      final pos = _scroll.position;
      _scroll.jumpTo(0.0.clamp(pos.minScrollExtent, pos.maxScrollExtent));
    }
    setState(() {
      _returning = true;
      if (canRecenter) _centerPost = anchorId;
    });
    final target = canRecenter
        ? ReadingPosition(
            id: saved.id,
            leading: saved.leading,
            pixels: 0.0,
            neighbours: saved.neighbours,
          )
        : saved;
    final restored = await _readingViewport.restore(
        target, _scroll, controller.posts.map((p) => p.id).toList(),
        isCurrent: () =>
            mounted &&
            revision == _positionRevision &&
            identical(controller, widget.controller) &&
            owner == controller.readingOwner &&
            readingRevision == controller.readingRevision);
    if (!mounted) return;
    setState(() => _returning = false);
    if (restored) {
      _saveReadingPosition();
    } else if (revision == _positionRevision &&
        identical(controller, widget.controller) &&
        owner == controller.readingOwner &&
        readingRevision == controller.readingRevision &&
        _resolveReturnAnchor(saved) == null) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('zh'));
      showAppToast(context, strings.returnToReadingUpdated);
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification.metrics.axis == Axis.vertical) {
      if ((notification is ScrollStartNotification &&
              notification.dragDetails != null) ||
          (notification is ScrollUpdateNotification &&
              notification.dragDetails != null) ||
          (notification is OverscrollNotification &&
              notification.dragDetails != null)) {
        _userDragging = true;
      } else if (notification is ScrollEndNotification ||
          (notification is ScrollUpdateNotification &&
              notification.dragDetails == null) ||
          (notification is UserScrollNotification &&
              notification.direction == ScrollDirection.idle)) {
        _userDragging = false;
      }
      if (_pendingReveal case final pending?) {
        final metrics = notification.metrics;
        final referenceMin = pending.oldMinExtent ?? metrics.minScrollExtent;
        final movedAway = switch (pending.kind) {
          TimelinePrependKind.refresh => metrics.pixels - referenceMin > 120,
          TimelinePrependKind.gapFill =>
            metrics.pixels > 120 || metrics.pixels < -80,
        };
        if (movedAway) _pendingReveal = null;
      }
    }
    if (notification is ScrollStartNotification &&
            notification.dragDetails != null ||
        notification is ScrollUpdateNotification &&
            notification.dragDetails != null ||
        notification is OverscrollNotification &&
            notification.dragDetails != null ||
        notification is ScrollEndNotification &&
            notification.dragDetails != null ||
        notification is UserScrollNotification &&
            notification.direction != ScrollDirection.idle) {
      _positionRevision++;
      _userInteractionRevision++;
      _revealingPrepended = false;
      _jumpingToNewest = false;
    }
    if (!_userDragging && _pendingReveal != null) {
      final pending = _pendingReveal!;
      _pendingReveal = null;
      final controller = widget.controller;
      if (mounted &&
          _hasDimensions &&
          FeedRefreshSettings.refreshOrder.value ==
              FeedRefreshOrder.oldestFirst &&
          controller.readingOwner == pending.owner &&
          !_returning &&
          !_jumpingToNewest) {
        final pos = _scroll.position;
        final referenceMin = pending.oldMinExtent ?? pos.minScrollExtent;
        final isGapFill = pending.kind == TimelinePrependKind.gapFill;
        final valid = isGapFill
            ? (pending.boundaryId == _centerPost &&
                pos.pixels <= 120 &&
                pos.pixels >= -80)
            : (pos.pixels - referenceMin <= 120);
        if (valid) {
          final base = pending.basePixels ?? pos.minScrollExtent;
          _startReveal(
            controller: controller,
            owner: pending.owner,
            oldMinExtent: referenceMin,
            basePixels: base,
            isGapFill: isGapFill,
            expectedHead: controller.posts.firstOrNull?.id,
          );
        }
      }
    }
    if (!_returning && !_jumpingToNewest && !_revealingPrepended) {
      if (_returnToReadingEnabled) {
        _returnOffer.observe(notification, _captureCurrentReadingPosition,
            reachedTarget: _hasScrolledDownToReturnTarget);
      }
      if (notification is ScrollEndNotification) _saveReadingPosition();
    }
    return false;
  }

  Widget _returnOverlay(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Positioned(
      left: 16,
      right: 16,
      bottom: 12 +
          math.max(
            widget.bottomOverlayClearance ?? 0,
            MediaQuery.paddingOf(context).bottom,
          ),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ReadingFeedButton(
          label: strings.returnToReading,
          icon: Icons.arrow_downward,
          onPressed: _returning ? null : _returnToReading,
          onDismiss: _returning ? null : _dismissReturnToReading,
          dismissKey: const ValueKey('feed-return-dismiss'),
          dismissTooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        ),
      ),
    );
  }

  void _saveReadingPosition() {
    if (!_scroll.hasClients || widget.controller.readingOwner == null) return;
    final position = _scroll.position;
    String? visibleId;
    var best = double.infinity;
    for (final entry in _postKeys.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box == null || !box.attached) continue;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) continue;
      final start = viewport.getOffsetToReveal(box, 0).offset - position.pixels;
      final end = viewport.getOffsetToReveal(box, 1).offset -
          position.pixels +
          position.viewportDimension;
      if (start >= position.viewportDimension ||
          end <= widget.topContentInset + 1 ||
          start >= best) continue;
      visibleId = entry.key;
      best = start;
    }
    if (visibleId != null) widget.controller.rememberPost(visibleId);
  }

  Widget _timeline(BuildContext context, List<WeiboPost> posts) {
    final controller = widget.controller;
    var triggerDeferredReveal = false;
    if (_renderedOwner != controller.readingOwner ||
        _renderedReadingRevision != controller.readingRevision) {
      if (_renderedOwner != controller.readingOwner) {
        _userInteractionRevision++;
        _jumpingToNewest = false;
        _userDragging = false;
        _pendingReveal = null;
        _renderedTimelineHead = null;
      }
      final prevHandled = _handledPrependRevision;
      _revealingPrepended = false;
      _renderedReadingRevision = controller.readingRevision;
      _renderedOwner = controller.readingOwner;
      _positionRevision++;
      _resetReturnTracking();
      _returning = false;
      _renderedStandardRefreshRevision = controller.standardRefreshRevision;
      _centerPost = _homeReadingEnabled ? controller.readingAnchor : null;
      _postKeys.clear();
      triggerDeferredReveal = FeedRefreshSettings.refreshOrder.value ==
              FeedRefreshOrder.oldestFirst &&
          controller.timelinePrependRevision != prevHandled &&
          controller.lastPrependKind == TimelinePrependKind.refresh &&
          _centerPost != null &&
          _centerPost == controller.lastPrependBoundaryId;
      _handledPrependRevision = controller.timelinePrependRevision;
    }
    if (!identical(_indexedPosts, posts)) {
      _indexedPosts = posts;
      _postIndexes = {
        for (final (index, post) in posts.indexed) post.id: index
      };
      _postKeys.removeWhere((id, _) => !_postIndexes.containsKey(id));
    }
    final keepSessionAnchor = _homeReadingEnabled ||
        FeedRefreshSettings.refreshOrder.value == FeedRefreshOrder.oldestFirst;
    if (!keepSessionAnchor || !_postIndexes.containsKey(_centerPost)) {
      _centerPost = posts.first.id;
    }
    final center = _postIndexes[_centerPost]!;
    if (triggerDeferredReveal && center > 0 && _renderedOwner != null) {
      final deferredOwner = _renderedOwner!;
      final expectedHead = posts.first.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !identical(controller, widget.controller) ||
            controller.readingOwner != deferredOwner ||
            _userDragging ||
            _returning ||
            _jumpingToNewest ||
            !_hasDimensions) return;
        unawaited(_revealPrependedPosts(
          controller: controller,
          owner: deferredOwner,
          oldMinExtent: 0.0,
          basePixels: 0.0,
          isGapFill: false,
          expectedHead: expectedHead,
        ));
      });
    }
    _renderedTimelineHead = posts.first.id;
    _updateRows(posts, center);

    return Stack(children: [
      NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: LayoutBuilder(builder: (context, constraints) {
          final inset = widget.topContentInset;
          return CustomScrollView(
            key: ValueKey(_renderedOwner),
            controller: _scroll,
            center: _centerSliver,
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
              _segment(_newerRows,
                  key: const ValueKey('timeline-newer-segment')),
              SliverMainAxisGroup(
                key: _centerSliver,
                slivers: [
                  if (center == 0 && inset > 0)
                    SliverToBoxAdapter(child: SizedBox(height: inset)),
                  if (widget.header case final header?)
                    SliverToBoxAdapter(child: header),
                  _segment(_olderRows),
                ],
              ),
              SliverToBoxAdapter(child: _footer(context, controller)),
              SliverToBoxAdapter(
                child:
                    SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom),
              ),
            ],
          );
        }),
      ),
      if (_topRefreshBar(context, controller) case final bar?) bar,
      if (_returnToReadingEnabled && _returnOffer.target != null)
        _returnOverlay(context),
    ]);
  }

  void _updateRows(List<WeiboPost> posts, int center) {
    final group = RepostGroupingSettings.enabled.value;
    final gaps = widget.controller.timelineGapIds;
    final input = (posts, center, group, gaps);
    if (_groupedInput == input) return;
    _groupedInput = input;
    _newerRows = _groupRows(posts.take(center), group, gaps, reverse: true);
    _olderRows = _groupRows(posts.skip(center), group, gaps);
  }

  _FeedRows _groupRows(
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
    final items = reverse ? rows.reversed.toList() : rows;
    final indexes = {
      for (final (index, row) in items.indexed) row.first.id: index
    };
    return (items: items, indexes: indexes);
  }

  SliverList _segment(_FeedRows rows, {Key? key}) {
    final (:items, :indexes) = rows;
    return SliverList(
      key: key,
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final row = items[index];
          final first = row.first;
          Widget buildPost(WeiboPost post) => _card(post,
              showBottomDivider: row.length == 1,
              key: _postKeys.putIfAbsent(post.id, GlobalKey.new));
          final content = row.length == 1
              ? buildPost(first)
              : GroupedRepostCard(
                  key: ValueKey('grouped-repost-${first.id}'),
                  posts: row,
                  buildPost: (post) => RepaintBoundary(
                    key: ValueKey(post.id),
                    child: buildPost(post),
                  ),
                  postFooter: widget.postFooter,
                  readingKey: (id) => _postKeys.putIfAbsent(id, GlobalKey.new),
                  onOpen: widget.detailApi == null ? null : _openPost,
                  getJson: widget.detailApi?.getJson,
                );
          return KeyedSubtree(
            key: ValueKey(first.id),
            child: RepaintBoundary(
              child: !widget.controller.hasGapBefore(first.id)
                  ? content
                  : Column(children: [_gap(context, first.id), content]),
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

  Widget _gap(BuildContext context, String id) {
    final controller = widget.controller;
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
              onPressed: controller.loading || !widget.hasSession
                  ? null
                  : () => controller.fillGap(id),
            )
          : Text(strings.timelineGapUnavailable),
    );
  }

  Widget _card(WeiboPost post, {Key? key, required bool showBottomDivider}) =>
      Builder(builder: (context) {
        final actions = PostActions.maybeOf(context);
        final canDislike = post.negativeFeedback != null &&
            widget.hasSession &&
            !widget.sessionPending &&
            actions != null &&
            actions.canSubmitNegativeFeedback;
        return PostCard(
          key: key ?? ValueKey(post.id),
          showBottomDivider: showBottomDivider,
          post: post,
          footer: widget.postFooter?.call(context, post),
          timelineImages: true,
          canBookmark: widget.hasSession && !widget.sessionPending,
          showFullTextLink: widget.showFullTextLink,
          getJson: widget.detailApi?.getJson,
          onNotInterested: !canDislike
              ? null
              : () async {
                  await actions.submitNotInterested(post);
                  widget.controller.removePost(post.id);
                },
          onOpen: widget.detailApi == null ? null : () => _openPost(post),
          onOpenRetweet: widget.detailApi == null ? null : _openPost,
        );
      });
  ScrollController get _scroll =>
      widget.scrollController ?? (_ownedScroll ??= ScrollController());
  @override
  bool get wantKeepAlive => true;
  late final _topHandler = _handleScrollToTop;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) _resetReturnTracking();
  }

  @override
  void initState() {
    super.initState();
    _attachController();
    ReadingPositionSettings.enabled(ReadingPositionOption.home)
        .addListener(_onHomeReadingSettingChanged);
    registerScrollToTopHandler(_scroll, _topHandler);
  }

  @override
  void didUpdateWidget(covariant FeedList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.storageKey != widget.storageKey) {
      _positionRevision++;
      _userInteractionRevision++;
      _handledPrependRevision = widget.controller.timelinePrependRevision;
      _revealingPrepended = false;
      _userDragging = false;
      _pendingReveal = null;
      _renderedTimelineHead = null;
      if (oldWidget.controller != widget.controller) _attachController();
      _renderedOwner = null;
      _resetReturnTracking();
      _returning = false;
      _jumpingToNewest = false;
      _renderedStandardRefreshRevision =
          widget.controller.standardRefreshRevision;
      _postKeys.clear();
    } else if (oldWidget.enableReturnToReading !=
            widget.enableReturnToReading &&
        !widget.enableReturnToReading) {
      _resetReturnTracking();
      _returning = false;
    }
    if (oldWidget.scrollController != widget.scrollController) {
      _resetReturnTracking();
      final oldScroll = oldWidget.scrollController ?? _ownedScroll;
      if (oldScroll != null) {
        unregisterScrollToTopHandler(oldScroll, _topHandler);
      }
      registerScrollToTopHandler(_scroll, _topHandler);
    }
  }

  bool _hasScrolledDownToReturnTarget(
    ReadingPosition saved,
    double pixels,
  ) {
    if (widget.controller.readingOwner != null &&
        _postIndexes.containsKey(saved.id)) {
      if (_centerPost == saved.id) {
        return pixels >= saved.pixels;
      }
      final savedIndex = _postIndexes[saved.id]!;
      final box = _postKeys[saved.id]?.currentContext?.findRenderObject();
      if (box != null && box.attached) {
        final viewport = RenderAbstractViewport.maybeOf(box);
        if (viewport != null) {
          final start = viewport.getOffsetToReveal(box, 0).offset - pixels;
          return start <= saved.leading;
        }
      }
      for (final entry in _postKeys.entries) {
        if (entry.value.currentContext == null) continue;
        final visibleIndex = _postIndexes[entry.key];
        if (visibleIndex == null || visibleIndex <= savedIndex) continue;
        if (_readingViewport.isVisible(_scroll, entry.key)) {
          return true;
        }
      }
      return false;
    }
    return pixels >= saved.pixels;
  }

  @override
  void dispose() {
    _observedController?.removeListener(_onControllerChanged);
    _userInteractionRevision++;
    _positionRevision++;
    ReadingPositionSettings.enabled(ReadingPositionOption.home)
        .removeListener(_onHomeReadingSettingChanged);
    unregisterScrollToTopHandler(_scroll, _topHandler);
    _ownedScroll?.dispose();
    _returnOffer.dispose();
    super.dispose();
  }

  void _attachController() {
    _observedController?.removeListener(_onControllerChanged);
    _observedController = widget.controller..addListener(_onControllerChanged);
  }

  bool get _hasDimensions =>
      _scroll.hasClients && _scroll.position.hasContentDimensions;

  void _onControllerChanged() {
    final controller = widget.controller;
    final owner = controller.readingOwner;
    if (owner != null &&
        owner == _renderedOwner &&
        controller.readingRevision != _renderedReadingRevision) {
      _handledPrependRevision = controller.timelinePrependRevision;
      if (_hasDimensions) {
        unawaited(_settleRecenterAfterRevision(
            controller, owner, controller.readingRevision));
      }
      return;
    }
    if (controller.timelinePrependRevision == _handledPrependRevision) return;
    if (FeedRefreshSettings.refreshOrder.value !=
            FeedRefreshOrder.oldestFirst ||
        owner == null) {
      _handledPrependRevision = controller.timelinePrependRevision;
      return;
    }
    if (owner != _renderedOwner || !_hasDimensions) return;
    _handledPrependRevision = controller.timelinePrependRevision;
    if (_returning || _jumpingToNewest) return;

    // Capture the previous layout before the new slivers change the extent.
    final pos = _scroll.position;
    final oldMin = pos.minScrollExtent;
    final clamped = pos.pixels.clamp(oldMin, pos.maxScrollExtent);
    final kind = controller.lastPrependKind;
    final double basePixels;
    if (kind == TimelinePrependKind.refresh) {
      if (clamped - oldMin > 120) return;
      basePixels = oldMin;
    } else if (kind == TimelinePrependKind.gapFill) {
      if (controller.lastPrependBoundaryId != _centerPost ||
          clamped > 120 ||
          clamped < -80) return;
      basePixels = 0;
    } else {
      return;
    }
    if (_userDragging) {
      _pendingReveal = (
        owner: owner,
        oldMinExtent: oldMin,
        basePixels: basePixels,
        kind: kind!,
        boundaryId: controller.lastPrependBoundaryId,
        prependRevision: controller.timelinePrependRevision,
      );
      return;
    }
    _startReveal(
      controller: controller,
      owner: owner,
      oldMinExtent: oldMin,
      basePixels: basePixels,
      isGapFill: kind == TimelinePrependKind.gapFill,
      expectedHead: controller.posts.firstOrNull?.id,
    );
  }

  void _startReveal({
    required FeedController controller,
    required String owner,
    required double oldMinExtent,
    required double basePixels,
    required bool isGapFill,
    String? expectedHead,
  }) {
    ScrollHoldController? activeHold;
    if (!isGapFill && _hasDimensions) {
      final pos = _scroll.position;
      if (pos.pixels < oldMinExtent && pos.isScrollingNotifier.value) {
        // Stop iOS overscroll-return spring velocity before prepended slivers
        // make negative pixels in-range (otherwise BallisticScrollActivity's
        // applyNewDimensions turns the upward spring velocity into a downward
        // friction fling past 0).
        activeHold = pos.hold(() {
          activeHold = null;
        });
      }
    }
    void releaseHold() {
      final hold = activeHold;
      activeHold = null;
      if (hold != null && mounted && _hasDimensions) {
        hold.cancel();
      }
    }

    unawaited(_revealPrependedPosts(
      controller: controller,
      owner: owner,
      oldMinExtent: oldMinExtent,
      basePixels: basePixels,
      isGapFill: isGapFill,
      expectedHead: expectedHead,
      releaseHold: releaseHold,
    ));
  }

  Future<void> _revealPrependedPosts({
    required FeedController controller,
    required String owner,
    required double oldMinExtent,
    required double basePixels,
    required bool isGapFill,
    String? expectedHead,
    VoidCallback? releaseHold,
  }) async {
    final revision = ++_positionRevision;
    final userInteractionBefore = _userInteractionRevision;
    try {
      ScrollPosition? settled;
      for (var attempt = 0; attempt < 4; attempt++) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted ||
            revision != _positionRevision ||
            userInteractionBefore != _userInteractionRevision ||
            _userDragging ||
            !identical(controller, widget.controller) ||
            controller.readingOwner != owner ||
            !_hasDimensions) return;
        final candidate = _scroll.position;
        settled = candidate;
        final builtExpected =
            expectedHead == null || _renderedTimelineHead == expectedHead;
        final extentGrew = isGapFill ||
            candidate.minScrollExtent < oldMinExtent - 1 ||
            candidate.minScrollExtent < basePixels - 1;
        if (builtExpected && extentGrew) break;
      }
      if (settled == null || !settled.hasContentDimensions) return;
      if (!isGapFill &&
          settled.minScrollExtent >= oldMinExtent - 1 &&
          settled.minScrollExtent >= basePixels - 1) return;
      final reveal = math.min(112.0, settled.viewportDimension * 0.22);
      final target = (basePixels - reveal)
          .clamp(settled.minScrollExtent, settled.maxScrollExtent);
      if (target >= basePixels - 1 ||
          ((settled.pixels - target).abs() < 1 &&
              !settled.isScrollingNotifier.value)) return;
      _revealingPrepended = true;
      try {
        final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
            MediaQuery.accessibleNavigationOf(context) ||
            !TickerMode.valuesOf(context).enabled;
        if (reduceMotion) {
          _scroll.jumpTo(target);
        } else {
          await _scroll.animateTo(target,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic);
        }
      } finally {
        if (revision == _positionRevision) _revealingPrepended = false;
      }
    } finally {
      releaseHold?.call();
    }
  }

  Future<void> _snapToTopWithoutReturn() async {
    if (!_hasDimensions) return;
    final controller = widget.controller;
    final owner = controller.readingOwner;
    final newestId = controller.posts.firstOrNull?.id;
    if (owner == null || newestId == null) return;
    final pos = _scroll.position;
    final needsRecenter = _centerPost != newestId;
    if (!needsRecenter && (pos.pixels - pos.minScrollExtent).abs() < 1) return;
    await _settleRecenterAfterRevision(
        controller, owner, controller.readingRevision,
        joinedHead: newestId);
  }

  Future<void> _settleRecenterAfterRevision(
      FeedController controller, String owner, int targetRevision,
      {String? joinedHead}) async {
    // A reading revision also changes _positionRevision during the next build.
    final userInteractionBefore = _userInteractionRevision;
    bool current() =>
        mounted &&
        identical(controller, widget.controller) &&
        controller.readingOwner == owner &&
        controller.readingRevision == targetRevision;
    _jumpingToNewest = true;
    _revealingPrepended = false;
    _pendingReveal = null;
    try {
      final pos = _scroll.position;
      _scroll.jumpTo(0.0.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      if (joinedHead != null && _centerPost != joinedHead) {
        setState(() => _centerPost = joinedHead);
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!current() ||
          userInteractionBefore != _userInteractionRevision ||
          !_hasDimensions) return;
      if (joinedHead != null ||
          (controller.posts.isNotEmpty &&
              controller.readingAnchor == controller.posts.first.id) ||
          (!_homeReadingEnabled &&
              FeedRefreshSettings.refreshOrder.value ==
                  FeedRefreshOrder.newestFirst)) {
        final settled = _scroll.position;
        if ((settled.pixels - settled.minScrollExtent).abs() >= 0.5) {
          _scroll.jumpTo(settled.minScrollExtent);
        }
        if (joinedHead != null) controller.rememberPost(joinedHead);
      }
    } finally {
      if (current()) _jumpingToNewest = false;
    }
  }

  Future<void> _refresh() async {
    final controller = widget.controller;
    if (!mounted || widget.sessionPending) return;
    final hadPosts = controller.posts.isNotEmpty;
    if (!controller.refreshing) {
      final allowed = await widget.onRefresh?.call();
      if (allowed == false ||
          !mounted ||
          !identical(controller, widget.controller) ||
          widget.sessionPending) return;
    }
    final joining = controller.refreshing;
    setState(() {
      _indicatorRefreshing = true;
      _resetReturnTracking();
    });
    try {
      if (joining) {
        await controller.waitForRefresh();
        if (mounted &&
            identical(controller, widget.controller) &&
            FeedRefreshSettings.refreshOrder.value ==
                FeedRefreshOrder.newestFirst &&
            controller.readingOwner != null &&
            controller.posts.isNotEmpty) {
          await _snapToTopWithoutReturn();
        }
      } else {
        final snapToNewest = FeedRefreshSettings.refreshOrder.value ==
            FeedRefreshOrder.newestFirst;
        await controller.refresh(snapToNewest: snapToNewest);
      }
      if (mounted &&
          identical(controller, widget.controller) &&
          (hadPosts || controller.posts.isNotEmpty)) {
        if (controller.error case final error?) {
          final message = ui(context, error.displayMessage).trim();
          showAppToast(
            context,
            message.isEmpty
                ? ui(context, Copy.unableToRefreshTryAgain)
                : message,
            tone: AppToastTone.error,
          );
        }
      }
    } finally {
      if (mounted) setState(() => _indicatorRefreshing = false);
    }
  }

  Widget? _topRefreshBar(BuildContext context, FeedController controller) {
    if (!controller.refreshing ||
        _indicatorRefreshing ||
        controller.posts.isEmpty) return null;
    return Positioned(
      top: widget.topContentInset,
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
                  onRefresh: _refresh,
                  child: _timeline(context, posts),
                ));
          }
          if (_renderedStandardRefreshRevision !=
              controller.standardRefreshRevision) {
            _renderedStandardRefreshRevision =
                controller.standardRefreshRevision;
            _positionRevision++;
            _resetReturnTracking();
            _returning = false;
          }
          if (!identical(_indexedPosts, posts)) {
            _indexedPosts = posts;
            _postIndexes = {
              for (final (index, post) in posts.indexed) post.id: index
            };
            _postKeys.removeWhere((id, _) => !_postIndexes.containsKey(id));
          }
          if (_returnOffer.target != null && posts.isEmpty) {
            _returnOffer.reset();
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
                  onRefresh: _refresh,
                  child: Stack(children: [
                    NotificationListener<ScrollNotification>(
                      onNotification: _handleScrollNotification,
                      child: CustomScrollView(
                        key: PageStorageKey(widget.storageKey),
                        controller: _scroll,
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
                          _segment(_olderRows),
                          SliverToBoxAdapter(
                              child: _footer(context, controller)),
                          SliverToBoxAdapter(
                              child: SizedBox(
                            height: 24 + MediaQuery.paddingOf(context).bottom,
                          )),
                        ],
                      ),
                    ),
                    if (_topRefreshBar(context, controller) case final bar?)
                      bar,
                    if (_returnToReadingEnabled && _returnOffer.target != null)
                      _returnOverlay(context),
                  ])));
        });
  }

  void _openPost(WeiboPost post) {
    _saveReadingPosition();
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PostDetailPage(initial: post, api: widget.detailApi!)));
  }

  Widget _footer(BuildContext context, FeedController controller) {
    final empty = controller.posts.isEmpty;
    if ((controller.loading && controller.loadingGapId == null) ||
        (widget.sessionPending && empty))
      return PaginationFooter(
          loading: true, hasMore: false, onLoadMore: controller.loadMore);
    if (!widget.hasSession && !widget.canStartGuestSession && empty)
      return AppStateView(
          icon: Icons.language_rounded,
          title: Copy.logInToViewPosts,
          detail: Copy.logInToSeeYourFollowingFeed,
          actions: [
            FilledButton.icon(
                onPressed: widget.onOpenSession,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const UiText(Copy.logInToWeibo)),
          ]);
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
                onPressed: widget.onOpenSession,
                child: const UiText(Copy.logInToWeibo)),
        ],
      );
    }
    if (empty && !controller.hasMore)
      return AppStateView(
          icon: Icons.view_timeline_outlined,
          title: controller.attempted ? widget.emptyTitle : Copy.readyToBrowse,
          detail: controller.attempted
              ? Copy.noContentReturnedPullDownToRefresh
              : Copy.pullDownToLoadNewPosts,
          actions: [
            TextButton.icon(
                onPressed: controller.refresh,
                icon: const Icon(Icons.refresh_rounded),
                label: const UiText(Copy.refresh))
          ]);
    return PaginationFooter(
        loading: controller.loading,
        hasMore: controller.hasMore,
        onLoadMore: controller.loadMore,
        endLabel: Copy.youReAllCaughtUp);
  }
}

typedef ReadingFeedButton = AppFloatingPill;
