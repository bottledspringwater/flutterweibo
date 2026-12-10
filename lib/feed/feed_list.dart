import 'dart:async';
import 'dart:math' as math;

import '../reading/reading_position.dart';
import '../reading/reading_position_settings.dart';
import '../ui/app_theme_data.dart' show appCapsuleRadius, appDividerThickness;
import '../widgets/auto_pagination.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import '../ui/app_ui.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollDirection;
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import 'feed_controller.dart';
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
  final _showNewer = ValueNotifier(false);
  List<WeiboPost>? _indexedPosts;
  Map<String, int> _postIndexes = const {};
  (List<WeiboPost>, int, bool, Set<String>)? _groupedInput;
  late _FeedRows _olderRows, _newerRows;
  late final _readingViewport = ReadingViewport(keys: _postKeys);
  static const _upwardReturnThreshold = 120.0;
  static const _returnClearTolerance = 40.0;

  ReadingPosition? _returnPosition;
  ReadingPosition? _upwardAnchor;
  double? _lastScrollPixels;
  bool _returnDismissed = false;
  double? _dismissedAtPixels;
  int _positionRevision = 0;
  bool _returning = false;
  bool _jumpingToNewest = false;
  int _lastCenter = 0;
  late int _renderedStandardRefreshRevision =
      widget.controller.standardRefreshRevision;

  bool get _homeReadingEnabled =>
      ReadingPositionSettings.enabled(ReadingPositionOption.home).value;
  bool get _returnToReadingEnabled =>
      widget.enableReturnToReading && _homeReadingEnabled;

  bool _hasReturnTarget() {
    final saved = _returnPosition;
    if (saved == null) return false;
    if (_postIndexes.containsKey(saved.id)) return true;
    return saved.neighbours.any(_postIndexes.containsKey);
  }

  void _onHomeReadingSettingChanged() {
    if (!mounted || _homeReadingEnabled) return;
    _positionRevision++;
    _resetReturnTracking();
    _returning = false;
    _jumpingToNewest = false;
    _lastCenter = 0;
    _showNewer.value = false;
    if (widget.controller.readingOwner != null &&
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

  void _resetReturnTracking() {
    _returnPosition = null;
    _upwardAnchor = null;
    _lastScrollPixels = null;
    _returnDismissed = false;
    _dismissedAtPixels = null;
  }

  void _dismissReturnToReading() {
    unawaited(AppHaptics.selection(context));
    setState(() {
      _returnPosition = null;
      _upwardAnchor = null;
      _returnDismissed = true;
      _dismissedAtPixels = _scroll.hasClients &&
              _scroll.position.hasContentDimensions
          ? math.max(_scroll.position.pixels, _scroll.position.minScrollExtent)
          : null;
    });
  }

  void _handleScrollToTop() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    if (widget.controller.readingOwner != null &&
        widget.controller.posts.isNotEmpty) {
      if (_homeReadingEnabled) {
        unawaited(_showNewest(haptic: false));
        return;
      }
    }
    final position = _scroll.position;
    if (_returnToReadingEnabled &&
        position.pixels - position.minScrollExtent >= _upwardReturnThreshold) {
      _returnDismissed = false;
      _dismissedAtPixels = null;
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
    if (!needsRecenter &&
        (position.pixels - position.minScrollExtent).abs() < 1) {
      return;
    }
    if (haptic) unawaited(AppHaptics.light(context));
    _returnDismissed = false;
    _dismissedAtPixels = null;
    // Preserve the initial reading anchor across repeated taps or multi-chunk
    // jumps; never overwrite an existing return position with an intermediate
    // scroll/refresh node.
    if (_returnToReadingEnabled && _returnPosition == null) {
      final saved = _upwardAnchor ?? _captureCurrentReadingPosition();
      if (saved != null &&
          (saved.id != newestId ||
              (position.pixels - position.minScrollExtent).abs() >= 1)) {
        setState(() {
          _returnPosition = saved;
          _upwardAnchor = null;
        });
      }
    }
    final revision = ++_positionRevision;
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
          _lastCenter = 0;
        });
        _showNewer.value = false;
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
        _showNewer.value = false;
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
        if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
          _lastScrollPixels = _scroll.position.pixels;
        }
      }
    }
  }

  Future<void> _returnToReading() async {
    BottomTabTapGuardScope.maybeOf(context)?.call();
    final saved = _returnPosition, controller = widget.controller;
    if (saved == null || _returning) return;
    unawaited(AppHaptics.light(context));
    final owner = controller.readingOwner, revision = ++_positionRevision;
    final readingRevision = controller.readingRevision;
    final canRecenter = owner != null &&
        _postIndexes.containsKey(saved.id) &&
        _centerPost != saved.id;
    if (canRecenter &&
        _scroll.hasClients &&
        _scroll.position.hasContentDimensions) {
      final pos = _scroll.position;
      _scroll.jumpTo(0.0.clamp(pos.minScrollExtent, pos.maxScrollExtent));
    }
    setState(() {
      _returning = true;
      if (canRecenter) _centerPost = saved.id;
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
    setState(() {
      _returning = false;
      if (restored && revision == _positionRevision) {
        _returnPosition = null;
        _upwardAnchor = null;
        _returnDismissed = false;
        _dismissedAtPixels = null;
      }
    });
    if (restored) {
      if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
        _lastScrollPixels = _scroll.position.pixels;
        _upwardAnchor = _captureCurrentReadingPosition();
      }
      _saveReadingPosition();
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification &&
            notification.dragDetails != null ||
        notification is UserScrollNotification &&
            notification.direction != ScrollDirection.idle) {
      _positionRevision++;
    }
    if (notification is ScrollStartNotification &&
        _returnToReadingEnabled &&
        !_returning &&
        !_jumpingToNewest &&
        _returnPosition == null &&
        !_returnDismissed &&
        _scroll.hasClients &&
        _scroll.position.hasContentDimensions) {
      final pixels =
          math.max(_scroll.position.pixels, _scroll.position.minScrollExtent);
      if (_upwardAnchor == null || pixels >= _upwardAnchor!.pixels - 20) {
        _upwardAnchor = _captureCurrentReadingPosition();
      }
    }
    if (notification is ScrollEndNotification &&
        !_jumpingToNewest &&
        !_returning) {
      _saveReadingPosition();
      if (_returnToReadingEnabled &&
          _returnPosition == null &&
          !_returnDismissed &&
          _scroll.hasClients &&
          _scroll.position.hasContentDimensions) {
        final pixels =
            math.max(_scroll.position.pixels, _scroll.position.minScrollExtent);
        if (_upwardAnchor == null || pixels >= _upwardAnchor!.pixels - 20) {
          _upwardAnchor = _captureCurrentReadingPosition();
        }
      }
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
      if (start >= position.viewportDimension || end <= 1 || start >= best)
        continue;
      visibleId = entry.key;
      best = start;
    }
    if (visibleId != null) widget.controller.rememberPost(visibleId);
  }

  Widget _timeline(BuildContext context, List<WeiboPost> posts) {
    final controller = widget.controller;
    if (_renderedOwner != controller.readingOwner ||
        _renderedReadingRevision != controller.readingRevision) {
      _renderedReadingRevision = controller.readingRevision;
      _renderedOwner = controller.readingOwner;
      _positionRevision++;
      _resetReturnTracking();
      _returning = false;
      _jumpingToNewest = false;
      _lastCenter = 0;
      _renderedStandardRefreshRevision = controller.standardRefreshRevision;
      _centerPost = _homeReadingEnabled ? controller.readingAnchor : null;
      _postKeys.clear();
      // This build also rebuilds the overlay. Publish the reset afterwards
      // so its previous builder is never marked dirty during the list build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showNewer.value =
            _homeReadingEnabled && (_postIndexes[_centerPost] ?? 0) > 0;
        if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
          _lastScrollPixels = _scroll.position.pixels;
          if (_returnToReadingEnabled) {
            _upwardAnchor ??= _captureCurrentReadingPosition();
          }
        }
      });
    }
    if (!identical(_indexedPosts, posts)) {
      _indexedPosts = posts;
      _postIndexes = {
        for (final (index, post) in posts.indexed) post.id: index
      };
      _postKeys.removeWhere((id, _) => !_postIndexes.containsKey(id));
    }
    if (!_homeReadingEnabled || !_postIndexes.containsKey(_centerPost)) {
      _centerPost = posts.first.id;
    }
    final center = _postIndexes[_centerPost]!;
    final becameBehind = _homeReadingEnabled && center > _lastCenter;
    _lastCenter = center;
    if (becameBehind) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_homeReadingEnabled ||
            widget.controller.readingOwner == null) {
          return;
        }
        final currentCenter = _postIndexes[_centerPost] ?? 0;
        if (currentCenter <= 0) {
          _showNewer.value = false;
          return;
        }
        if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
          final pos = _scroll.position;
          _showNewer.value = pos.pixels - pos.minScrollExtent > 120 ||
              (pos.pixels >= 0 && pos.minScrollExtent < 0);
        } else {
          _showNewer.value = true;
        }
      });
    } else if (center == 0 && _showNewer.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (_postIndexes[_centerPost] ?? 0) == 0) {
          _showNewer.value = false;
        }
      });
    }
    if (!_returnToReadingEnabled || !_hasReturnTarget()) {
      _returnPosition = null;
    }
    _updateRows(posts, center);
    final strings = AppLocalizations.of(context)!;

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
              if (center > 0 && inset > 0)
                SliverToBoxAdapter(child: SizedBox(height: inset)),
              _segment(_newerRows),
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
      if (_homeReadingEnabled && center > 0)
        Positioned(
          top: widget.topContentInset + 12,
          left: 12,
          right: 12,
          child: ValueListenableBuilder<bool>(
            valueListenable: _showNewer,
            builder: (context, show, _) => !show
                ? const SizedBox.shrink()
                : Align(
                    alignment: Alignment.topCenter,
                    child: ReadingFeedButton(
                      label: strings.showNewerPosts,
                      icon: Icons.arrow_upward,
                      onPressed: _returning ? null : _showNewest,
                    ),
                  ),
          ),
        ),
      if (_returnToReadingEnabled && _returnPosition != null)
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

  SliverList _segment(_FeedRows rows) {
    final (:items, :indexes) = rows;
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final row = items[index];
          final first = row.first;
          Widget buildPost(WeiboPost post) =>
              _card(post, key: _postKeys.putIfAbsent(post.id, GlobalKey.new));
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
    return Padding(
      padding: const EdgeInsets.all(8),
      child: controller.canFillGap(id)
          ? OutlinedButton.icon(
              onPressed: controller.loading || !widget.hasSession
                  ? null
                  : () => controller.fillGap(id),
              icon: const Icon(Icons.expand_more),
              label: Text(strings.continueTimelineGap))
          : Text(strings.timelineGapUnavailable),
    );
  }

  Widget _card(WeiboPost post, {Key? key}) => Builder(builder: (context) {
        final actions = PostActions.maybeOf(context);
        final canDislike = post.negativeFeedback != null &&
            widget.hasSession &&
            !widget.sessionPending &&
            actions != null &&
            actions.canSubmitNegativeFeedback;
        return PostCard(
          key: key ?? ValueKey(post.id),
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
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_updateScrollState);
    ReadingPositionSettings.enabled(ReadingPositionOption.home)
        .addListener(_onHomeReadingSettingChanged);
    registerScrollToTopHandler(_scroll, _handleScrollToTop);
  }

  @override
  void didUpdateWidget(covariant FeedList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.storageKey != widget.storageKey) {
      _positionRevision++;
      _renderedOwner = null;
      _resetReturnTracking();
      _returning = false;
      _jumpingToNewest = false;
      _lastCenter = 0;
      _renderedStandardRefreshRevision = widget.controller.standardRefreshRevision;
      _postKeys.clear();
    } else if (oldWidget.enableReturnToReading != widget.enableReturnToReading &&
        !widget.enableReturnToReading) {
      _resetReturnTracking();
      _returning = false;
    }
    if (oldWidget.scrollController != widget.scrollController) {
      final oldScroll = oldWidget.scrollController ?? _ownedScroll;
      oldScroll?.removeListener(_updateScrollState);
      if (oldScroll != null) {
        unregisterScrollToTopHandler(oldScroll, _handleScrollToTop);
      }
      _scroll.addListener(_updateScrollState);
      registerScrollToTopHandler(_scroll, _handleScrollToTop);
    }
  }

  bool _hasScrolledDownToReturnTarget(
    ReadingPosition saved,
    double prev,
    double pixels,
    double clampedPixels,
  ) {
    if (pixels <= prev) return false;
    if (widget.controller.readingOwner != null &&
        _postIndexes.containsKey(saved.id)) {
      if (_centerPost == saved.id) {
        return clampedPixels >= saved.pixels - _returnClearTolerance;
      }
      final savedIndex = _postIndexes[saved.id]!;
      final box = _postKeys[saved.id]?.currentContext?.findRenderObject();
      if (box != null && box.attached) {
        final viewport = RenderAbstractViewport.maybeOf(box);
        if (viewport != null) {
          final start = viewport.getOffsetToReveal(box, 0).offset - pixels;
          return start <= saved.leading + _returnClearTolerance;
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
    return clampedPixels >= saved.pixels - _returnClearTolerance;
  }

  void _updateScrollState() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    final pixels = position.pixels;

    if (widget.controller.readingOwner != null) {
      final center = _postIndexes[_centerPost] ?? 0;
      final show = _homeReadingEnabled &&
          center > 0 &&
          pixels - position.minScrollExtent > 120;
      _showNewer.value = show;
    }

    final prev = _lastScrollPixels;
    _lastScrollPixels = pixels;
    if (!_returnToReadingEnabled ||
        _returning ||
        _jumpingToNewest ||
        widget.controller.posts.isEmpty) {
      return;
    }

    final clampedPixels = math.max(pixels, position.minScrollExtent);

    final saved = _returnPosition;
    if (saved != null) {
      if (prev != null &&
          _hasScrolledDownToReturnTarget(saved, prev, pixels, clampedPixels)) {
        setState(() {
          _returnPosition = null;
          _upwardAnchor = null;
        });
      }
      return;
    }

    if (_returnDismissed) {
      final baseline = _dismissedAtPixels;
      if (baseline == null || clampedPixels < baseline) {
        _dismissedAtPixels = clampedPixels;
      } else if (clampedPixels > baseline + 60) {
        _returnDismissed = false;
        _dismissedAtPixels = null;
      }
      return;
    }

    // Scrolling downward (deeper into older posts): discard stale upward
    // anchor so the next upward scroll captures the new reading position.
    if (prev != null && pixels > prev + 1) {
      if (_upwardAnchor != null && clampedPixels > _upwardAnchor!.pixels + 20) {
        _upwardAnchor = null;
      }
      return;
    }

    // Scrolling upward (toward newer posts / top): allow returning to the
    // prior reading position once the user has scrolled up meaningfully.
    if (prev != null && pixels < prev) {
      final anchor = _upwardAnchor ??= _captureCurrentReadingPosition();
      if (anchor != null &&
          anchor.pixels - clampedPixels >= _upwardReturnThreshold) {
        setState(() {
          _returnPosition = anchor;
          _upwardAnchor = null;
        });
      }
    }
  }

  @override
  void dispose() {
    _positionRevision++;
    ReadingPositionSettings.enabled(ReadingPositionOption.home)
        .removeListener(_onHomeReadingSettingChanged);
    _scroll.removeListener(_updateScrollState);
    unregisterScrollToTopHandler(_scroll, _handleScrollToTop);
    _ownedScroll?.dispose();
    _showNewer.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final controller = widget.controller;
    if (widget.sessionPending || controller.refreshing) return;
    final allowed = await widget.onRefresh?.call();
    if (allowed == false ||
        !mounted ||
        !identical(controller, widget.controller) ||
        widget.sessionPending ||
        controller.refreshing) return;
    if (controller.readingOwner == null &&
        (_returnPosition != null ||
            _upwardAnchor != null ||
            _returnDismissed)) {
      setState(_resetReturnTracking);
    }
    await controller.refresh();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedBuilder(
        animation: Listenable.merge([
          widget.controller,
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
          if (!_returnToReadingEnabled || !_hasReturnTarget()) {
            _returnPosition = null;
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
                                child: SizedBox(height: widget.topContentInset)),
                          if (widget.header case final header?)
                            SliverToBoxAdapter(child: header)
                          else
                            const SliverToBoxAdapter(child: SizedBox(height: 12)),
                          _segment(_olderRows),
                          SliverToBoxAdapter(child: _footer(context, controller)),
                          SliverToBoxAdapter(
                              child: SizedBox(
                            height: 24 + MediaQuery.paddingOf(context).bottom,
                          )),
                        ],
                      ),
                    ),
                    if (_returnToReadingEnabled && _returnPosition != null)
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
    if (controller.loading || (widget.sessionPending && empty))
      return PaginationFooter(
          loading: true, hasMore: false, onLoadMore: controller.loadMore);
    if (!widget.hasSession && !widget.canStartGuestSession && empty)
      return _empty(
          context,
          Icons.language_rounded,
          Copy.logInToViewPosts,
          Copy.logInToSeeYourFollowingFeed,
          Wrap(alignment: WrapAlignment.center, children: [
            FilledButton.icon(
                onPressed: widget.onOpenSession,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const UiText(Copy.logInToWeibo)),
          ]));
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
      return _empty(
          context,
          Icons.view_timeline_outlined,
          controller.attempted ? widget.emptyTitle : Copy.readyToBrowse,
          controller.attempted
              ? Copy.noContentReturnedPullDownToRefresh
              : Copy.pullDownToLoadNewPosts,
          TextButton.icon(
              onPressed: controller.refresh,
              icon: const Icon(Icons.refresh_rounded),
              label: const UiText(Copy.refresh)));
    return PaginationFooter(
        loading: controller.loading,
        hasMore: controller.hasMore,
        onLoadMore: controller.loadMore,
        endLabel: Copy.youReAllCaughtUp);
  }

  Widget _empty(BuildContext context, IconData icon, Object title,
          Object detail, Widget action) =>
      Padding(
          padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
          child: Column(children: [
            Icon(icon, size: 44, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 20),
            UiText(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            UiText(detail,
                textAlign: TextAlign.center,
                style: TextStyle(
                    height: 1.6,
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 20),
            action,
          ]));
}

class ReadingFeedButton extends StatelessWidget {
  const ReadingFeedButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.buttonKey,
    this.onDismiss,
    this.dismissKey,
    this.dismissTooltip,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final Key? buttonKey;
  final VoidCallback? onDismiss;
  final Key? dismissKey;
  final String? dismissTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final amoled = dark && colors.surface == Colors.black;
    const radius = BorderRadius.all(Radius.circular(appCapsuleRadius));
    final hasDismiss = onDismiss != null;
    final actionButton = AppPressable(
      key: buttonKey,
      borderRadius: hasDismiss
          ? const BorderRadius.horizontal(
              left: Radius.circular(appCapsuleRadius),
              right: Radius.circular(4),
            )
          : radius,
      onPressed: onPressed,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 38),
        child: Padding(
          padding: hasDismiss
              ? const EdgeInsetsDirectional.fromSTEB(14, 8, 6, 8)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: DefaultTextStyle.merge(
            style: theme.textTheme.labelLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w500,
            ),
            child: IconTheme.merge(
              data: IconThemeData(color: colors.onSurface, size: 16),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 16),
                const SizedBox(width: 6),
                Flexible(child: Text(label)),
              ]),
            ),
          ),
        ),
      ),
    );
    return Material(
      elevation: dark ? 1.5 : 2.5,
      shadowColor: colors.shadow.withValues(alpha: dark ? .28 : .22),
      surfaceTintColor: Colors.transparent,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
              color: amoled
                  ? colors.outlineVariant
                  : colors.outlineVariant
                      .withValues(alpha: dark ? .45 : .60),
              width: appDividerThickness)),
      child: !hasDismiss
          ? actionButton
          : Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: actionButton),
              AppPressable(
                key: dismissKey,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(4),
                  right: Radius.circular(appCapsuleRadius),
                ),
                onPressed: onDismiss,
                child: Tooltip(
                  message: dismissTooltip ?? '',
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 38),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(6, 8, 12, 8),
                      child: Icon(Icons.close_rounded,
                          size: 16, color: colors.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
            ]),
    );
  }
}
