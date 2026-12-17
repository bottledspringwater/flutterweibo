import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/app_ui.dart';
import 'home_board_navigation.dart'
    show SnappyPageScrollPhysics, snappySpringDuration, snappySpringCurve;
import 'tab_swipe_settings.dart';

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
      _clearProgress(oldWidget.pageProgress);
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
    _controller.removeListener(_reportProgress);
    _controller.dispose();
    _clearProgress(widget.pageProgress);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: TabSwipeSettings.enabled,
        builder: (context, setting, _) {
          final enabled =
              (widget.swipeEnabled ?? setting) && widget.tabs.length > 1;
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

/// Recognizes tab swipes over a shared body, such as a sliver scroll view.
///
/// Descendant horizontal scrollables compete in the gesture arena normally.
/// Progress is a fractional tab index while moving and null once settled.
class TabSwipeDetector<T> extends StatefulWidget {
  const TabSwipeDetector({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    required this.progress,
    required this.child,
    this.enabled,
    this.edgeGuard = 28.0,
  });

  final List<T> tabs;
  final T selected;
  final ValueChanged<T> onSelected;
  final ValueNotifier<double?> progress;
  final Widget child;
  final bool? enabled;
  final double edgeGuard;

  @override
  State<TabSwipeDetector<T>> createState() => _TabSwipeDetectorState<T>();
}

class _TabSwipeDetectorState<T> extends State<TabSwipeDetector<T>>
    with SingleTickerProviderStateMixin {
  static const _velocityThreshold = 280.0;
  static const _distanceThreshold = .22;

  late final AnimationController _spring;
  double? _dragStart;
  double _dragDelta = 0;
  double _pageWidth = 1;
  int? _springTarget;
  int? _committedIndex;
  int _updateRevision = 0;

  int get _index => widget.tabs.indexOf(widget.selected);
  bool get _canSlide => widget.tabs.length > 1 && _index >= 0;

  @override
  void initState() {
    super.initState();
    _spring = AnimationController.unbounded(vsync: this)
      ..addListener(_reportSpring)
      ..addStatusListener(_handleSpringStatus);
    _syncRestingProgress();
  }

  void _syncRestingProgress() {
    if (!_canSlide || widget.progress.value != null) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_canSlide ||
            _dragStart != null ||
            _springTarget != null ||
            widget.progress.value != null) {
          return;
        }
        widget.progress.value = _index.toDouble();
      });
    } else {
      widget.progress.value = _index.toDouble();
    }
  }

  void _reportSpring() {
    if (_springTarget != null) {
      widget.progress.value =
          _spring.value.clamp(0.0, (widget.tabs.length - 1).toDouble());
    }
  }

  void _handleSpringStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _springTarget = null;
    widget.progress.value = _canSlide ? _index.toDouble() : null;
  }

  void _stopSpring() {
    _springTarget = null;
    _spring.stop();
  }

  void _settle(double start, int index, double velocity) {
    _stopSpring();
    final target = index.toDouble();
    if (start == target || appReduceMotion(context)) {
      widget.progress.value = _canSlide ? target : null;
      return;
    }
    _spring.value = start;
    _springTarget = index;
    widget.progress.value = start;
    unawaited(_spring.animateWith(SpringSimulation(
      SnappyPageScrollPhysics.defaultSpring,
      start,
      target,
      velocity,
      tolerance: const Tolerance(distance: .001, velocity: .01),
    )));
  }

  @override
  void didUpdateWidget(covariant TabSwipeDetector<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIndex = oldWidget.tabs.indexOf(oldWidget.selected);
    final index = _index;
    final progressChanged = widget.progress != oldWidget.progress;
    final previousProgress = oldWidget.progress.value;
    if (progressChanged) {
      _clearProgress(oldWidget.progress);
      _syncRestingProgress();
    }

    if (_canSlide &&
        !progressChanged &&
        oldWidget.selected == widget.selected &&
        oldIndex == index) {
      return;
    }
    final revision = ++_updateRevision;
    final echoedSwipe = _committedIndex == index;
    _committedIndex = null;
    if (_canSlide && !progressChanged && echoedSwipe) return;
    _dragStart = null;
    _stopSpring();
    // Sibling tab bars may also listen to this notifier during this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _updateRevision || _dragStart != null) return;
      if (!_canSlide || oldIndex < 0) {
        widget.progress.value = _canSlide ? _index.toDouble() : null;
        return;
      }
      final start = previousProgress ?? oldIndex.toDouble();
      _settle(start.clamp(0.0, (widget.tabs.length - 1).toDouble()), index, 0);
    });
  }

  void _startDrag(double viewportWidth) {
    if (!_canSlide || viewportWidth <= 0) return;
    ++_updateRevision;
    _stopSpring();
    _pageWidth = viewportWidth;
    _dragDelta = 0;
    _committedIndex = null;
    _dragStart = _index.toDouble();
  }

  void _updateDrag(DragUpdateDetails details) {
    final start = _dragStart;
    if (start == null) return;
    _dragDelta -= details.delta.dx / _pageWidth;
    widget.progress.value =
        (start + _dragDelta).clamp(0.0, (widget.tabs.length - 1).toDouble());
  }

  void _endDrag(DragEndDetails details) {
    if (_dragStart == null) return;
    _dragStart = null;
    final index = _index;
    final velocity = -(details.primaryVelocity ?? 0);
    final reversed =
        velocity * _dragDelta < 0 && velocity.abs() >= _velocityThreshold;
    final crossedThreshold = velocity.abs() >= _velocityThreshold ||
        _dragDelta.abs() >= _distanceThreshold;
    final direction = _dragDelta != 0 ? _dragDelta.sign : velocity.sign;
    final step = crossedThreshold && !reversed ? direction.toInt() : 0;
    final target = (index + step).clamp(0, widget.tabs.length - 1);
    _settle(widget.progress.value ?? index.toDouble(), target,
        velocity / _pageWidth);
    if (target != index) {
      _committedIndex = target;
      unawaited(AppHaptics.selection(context));
      widget.onSelected(widget.tabs[target]);
    }
  }

  void _cancelDrag() {
    if (_dragStart == null) return;
    _dragStart = null;
    final index = _index;
    if (index >= 0) {
      _settle(widget.progress.value ?? index.toDouble(), index, 0);
    }
  }

  @override
  void dispose() {
    _spring.dispose();
    _clearProgress(widget.progress);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final override = widget.enabled;
    return ValueListenableBuilder<bool>(
      valueListenable: override == null
          ? TabSwipeSettings.enabled
          : AlwaysStoppedAnimation(override),
      child: widget.child,
      builder: (context, enabled, child) =>
          _buildDetector(context, enabled, child!),
    );
  }

  Widget _buildDetector(BuildContext context, bool enabled, Widget child) {
    final width = MediaQuery.sizeOf(context).width;
    final acceptDrag = enabled && _canSlide && width > widget.edgeGuard * 2;
    if (!acceptDrag && _dragStart != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cancelDrag();
      });
    }
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        if (acceptDrag)
          _EdgeGuardedHorizontalDrag:
              GestureRecognizerFactoryWithHandlers<_EdgeGuardedHorizontalDrag>(
            () => _EdgeGuardedHorizontalDrag(debugOwner: this),
            (recognizer) => recognizer
              ..screenWidth = width
              ..edgeGuard = widget.edgeGuard
              ..dragStartBehavior = DragStartBehavior.down
              ..onStart = ((_) => _startDrag(context.size?.width ?? width))
              ..onUpdate = _updateDrag
              ..onEnd = _endDrag
              ..onCancel = _cancelDrag,
          ),
      },
      child: child,
    );
  }
}

// Reject edge pointers before joining the arena so a back gesture can win.
class _EdgeGuardedHorizontalDrag extends HorizontalDragGestureRecognizer {
  _EdgeGuardedHorizontalDrag({super.debugOwner});

  late double screenWidth;
  late double edgeGuard;

  @override
  bool isPointerAllowed(PointerEvent event) {
    final x = event.position.dx;
    return x >= edgeGuard &&
        x <= screenWidth - edgeGuard &&
        super.isPointerAllowed(event);
  }
}

/// Translates a vertical scroll view's sliver horizontally without relayout.
///
/// Use the same progress source and index as the tab that owns the sliver.
class SliverHorizontalSlide extends SingleChildRenderObjectWidget {
  const SliverHorizontalSlide({
    super.key,
    required this.progress,
    required this.activeIndex,
    required Widget sliver,
  }) : super(child: sliver);

  final ValueListenable<double?> progress;
  final int activeIndex;

  @override
  RenderSliverHorizontalSlide createRenderObject(BuildContext context) =>
      RenderSliverHorizontalSlide(progress: progress, activeIndex: activeIndex);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSliverHorizontalSlide renderObject,
  ) {
    renderObject
      ..progress = progress
      ..activeIndex = activeIndex;
  }
}

class RenderSliverHorizontalSlide extends RenderProxySliver {
  RenderSliverHorizontalSlide({
    required ValueListenable<double?> progress,
    required int activeIndex,
  })  : _progress = progress,
        _activeIndex = activeIndex;

  final _transformLayer = LayerHandle<TransformLayer>();
  ValueListenable<double?> _progress;
  int _activeIndex;

  set progress(ValueListenable<double?> value) {
    if (identical(value, _progress)) return;
    if (attached) _progress.removeListener(_progressChanged);
    _progress = value;
    if (attached) _progress.addListener(_progressChanged);
    _progressChanged();
  }

  set activeIndex(int value) {
    if (value == _activeIndex) return;
    _activeIndex = value;
    _progressChanged();
  }

  double get _dx {
    final page = _progress.value;
    if (page == null) return 0.0;
    final delta = page - _activeIndex;
    return delta.abs() < 1e-4 ? 0.0 : -delta * constraints.crossAxisExtent;
  }

  void _progressChanged() {
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(_progressChanged);
  }

  @override
  void detach() {
    _progress.removeListener(_progressChanged);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final dx = _dx;
    if (dx == 0.0) {
      _transformLayer.layer = null;
      super.paint(context, offset);
      return;
    }
    _transformLayer.layer = context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.translationValues(dx, 0, 0),
      super.paint,
      oldLayer: _transformLayer.layer,
    );
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    transform.translateByDouble(_dx, 0, 0, 1);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final dx = _dx;
    return result.addWithAxisOffset(
      paintOffset: dx.abs() >= 1.0 ? Offset(dx, 0) : null,
      mainAxisOffset: 0,
      crossAxisOffset: dx.abs() >= 1.0 ? dx : 0,
      mainAxisPosition: mainAxisPosition,
      crossAxisPosition: crossAxisPosition,
      hitTest: super.hitTestChildren,
    );
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    super.dispose();
  }
}

/// Avoids rebuilding another listener during a widget update or teardown.
void _clearProgress(ValueNotifier<double?>? progress) {
  final previous = progress?.value;
  if (progress == null || previous == null) return;
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The notifier's owner may have unmounted after this widget.
      var disposed = false;
      assert(() {
        try {
          return ChangeNotifier.debugAssertNotDisposed(progress);
        } on FlutterError {
          disposed = true;
          return true;
        }
      }());
      if (!disposed && progress.value == previous) progress.value = null;
    });
  } else {
    progress.value = null;
  }
}
