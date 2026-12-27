import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/app_ui.dart';
import '../ui/smooth_text_selection.dart';
import 'home_board_navigation.dart'
    show SnappyPageScrollPhysics, snappySpringDuration, snappySpringCurve;
import 'tab_swipe_settings.dart';
import 'tab_swipe_widgets.dart' show clearTabSwipeProgress;

export 'tab_swipe_widgets.dart'
    show RenderSliverHorizontalSlide, SliverHorizontalSlide, TabSwipeDetector;

/// A controlled horizontal pager that commits user selections when they settle.
///
/// Give each tab a unique identity. Lazy pages are built on selection or after
/// a swipe settles. Visited pages can stay mounted to preserve their state.
class SwipeableTabPages<T> extends StatefulWidget {
  const SwipeableTabPages({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.pageBuilder,
    this.pageProgress,
    this.swipeEnabled,
    this.lazy = true,
    this.keepVisitedAlive = true,
  });

  final List<T> tabs;
  final T selected;
  final ValueChanged<T> onSelected;
  final Widget Function(BuildContext context, T tab) pageBuilder;

  /// Receives the controller's fractional index, including programmatic moves.
  final ValueNotifier<double?>? pageProgress;
  final bool? swipeEnabled;
  final bool lazy;
  final bool keepVisitedAlive;

  @override
  State<SwipeableTabPages<T>> createState() => _SwipeableTabPagesState<T>();
}

class _SwipeableTabPagesState<T> extends State<SwipeableTabPages<T>> {
  late final PageController _controller;
  final _visited = <T>{};
  bool _syncing = false;
  bool _hasSwipedSelection = false;
  T? _lastSwipedSelection;
  int _syncRevision = 0;
  bool _progressScheduled = false;

  int get _selectedIndex => widget.tabs.indexOf(widget.selected);

  @override
  void initState() {
    super.initState();
    final index = _selectedIndex;
    _visitSelected();
    _controller = PageController(
      initialPage: index < 0 ? 0 : index,
      keepPage: false,
    )..addListener(_reportProgress);
    _scheduleProgress();
  }

  void _visitSelected() {
    if (widget.lazy && _selectedIndex >= 0) _visited.add(widget.selected);
  }

  void _scheduleProgress() {
    if (_progressScheduled) return;
    _progressScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _progressScheduled = false;
      if (mounted) _reportProgress();
    });
  }

  void _reportProgress() {
    final progress = widget.pageProgress;
    if (progress == null || !_controller.hasClients) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _scheduleProgress();
      return;
    }
    progress.value = widget.tabs.isEmpty ? null : _controller.page;
  }

  @override
  void didUpdateWidget(covariant SwipeableTabPages<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final tabsChanged = !listEquals(oldWidget.tabs, widget.tabs);
    if (tabsChanged) _visited.retainAll(widget.tabs);
    _visitSelected();

    if (oldWidget.pageProgress != widget.pageProgress) {
      clearTabSwipeProgress(oldWidget.pageProgress);
      _scheduleProgress();
    }
    if (!tabsChanged && oldWidget.selected == widget.selected) return;

    final echoedSwipe = !tabsChanged &&
        _hasSwipedSelection &&
        _lastSwipedSelection == widget.selected;
    _hasSwipedSelection = false;
    if (echoedSwipe) return;

    final revision = ++_syncRevision;
    _syncing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && revision == _syncRevision) {
        unawaited(_syncToSelected(revision));
      }
    });
  }

  Future<void> _syncToSelected(int revision) async {
    try {
      final index = _selectedIndex;
      if (index >= 0 &&
          _controller.hasClients &&
          (_controller.page != index ||
              _controller.position.isScrollingNotifier.value)) {
        final position = _controller.position;
        final targetPixels = position.hasViewportDimension
            ? index * position.viewportDimension
            : null;
        final staleExtent = targetPixels != null &&
            position.hasContentDimensions &&
            targetPixels > position.maxScrollExtent + 0.5;
        if (appReduceMotion(context) || staleExtent) {
          _controller.jumpToPage(index);
        } else {
          await _controller.animateToPage(index,
              duration: snappySpringDuration, curve: snappySpringCurve);
        }
      }
    } finally {
      if (mounted && revision == _syncRevision) {
        _syncing = false;
        _reportProgress();
      }
    }
  }

  bool _commitSettledPage(ScrollEndNotification event) {
    if (_syncing || event.depth != 0) return false;
    if (event.metrics case PageMetrics(:final page?)) {
      final index = page.round();
      if ((page - index).abs() >= .01 ||
          index < 0 ||
          index >= widget.tabs.length) {
        return false;
      }
      final tab = widget.tabs[index];
      if (widget.lazy && !_visited.contains(tab)) {
        setState(() => _visited.add(tab));
      }
      if (tab != widget.selected &&
          (!_hasSwipedSelection || _lastSwipedSelection != tab)) {
        _hasSwipedSelection = true;
        _lastSwipedSelection = tab;
        unawaited(AppHaptics.selection(context));
        widget.onSelected(tab);
      } else if (tab == widget.selected) {
        _hasSwipedSelection = false;
      }
    }
    return false;
  }

  @override
  void dispose() {
    ++_syncRevision;
    _controller.removeListener(_reportProgress);
    _controller.dispose();
    clearTabSwipeProgress(widget.pageProgress);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          TabSwipeSettings.enabled,
          ActiveTextSelectionTracker.hasActiveSelection,
        ]),
        builder: (context, _) {
          final enabled =
              (widget.swipeEnabled ?? TabSwipeSettings.enabled.value) &&
              !ActiveTextSelectionTracker.hasActiveSelection.value &&
              widget.tabs.length > 1;
          return NotificationListener<ScrollEndNotification>(
            onNotification: enabled ? _commitSettledPage : null,
            child: PageView.builder(
              controller: _controller,
              physics: enabled
                  ? const SnappyPageScrollPhysics()
                  : const NeverScrollableScrollPhysics(),
              itemCount: widget.tabs.length,
              findChildIndexCallback: (key) {
                final index = widget.tabs.indexOf((key as ValueKey<T>).value);
                return index < 0 ? null : index;
              },
              itemBuilder: (context, index) {
                final tab = widget.tabs[index];
                final key = ValueKey<T>(tab);
                if (widget.lazy && !_visited.contains(tab)) {
                  return SizedBox.expand(key: key);
                }
                return _TabPage(
                  key: key,
                  keepAlive: widget.keepVisitedAlive,
                  child: TickerMode(
                    enabled: tab == widget.selected,
                    child: Builder(
                      builder: (context) => widget.pageBuilder(context, tab),
                    ),
                  ),
                );
              },
            ),
          );
        },
      );
}

class _TabPage extends StatefulWidget {
  const _TabPage({super.key, required this.keepAlive, required this.child});

  final bool keepAlive;
  final Widget child;

  @override
  State<_TabPage> createState() => _TabPageState();
}

class _TabPageState extends State<_TabPage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keepAlive;

  @override
  void didUpdateWidget(covariant _TabPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.keepAlive != oldWidget.keepAlive) updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
