import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show
        RenderSliverSingleBoxAdapter,
        RenderViewport,
        SemanticsConfiguration,
        SliverGeometry;
import 'package:material_ui/material_ui.dart';

import '../../ui/app_ui.dart';

const coverBaseHeight = 100.0;
const profileAvatarSize = 64.0;
const avatarRing = 3.0;

double profileTabStripHeight(BuildContext context) =>
    TopBarMetrics.of(context).innerToolbarHeight + appCardDividerThickness;

/// Passes inner edge motion to the outer header as overscroll.
class ProfileInnerScrollPhysics extends ScrollPhysics {
  const ProfileInnerScrollPhysics({
    required this.canExpandOuter,
    required this.canCollapseOuter,
    super.parent,
  });

  final bool Function() canExpandOuter;
  final bool Function() canCollapseOuter;

  @override
  ProfileInnerScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      ProfileInnerScrollPhysics(
        canExpandOuter: canExpandOuter,
        canCollapseOuter: canCollapseOuter,
        parent: buildParent(ancestor),
      );

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if ((offset > 0 &&
            position.pixels <= position.minScrollExtent &&
            canExpandOuter()) ||
        (offset < 0 &&
            position.pixels >= position.maxScrollExtent &&
            canCollapseOuter())) {
      return offset;
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (value < position.minScrollExtent &&
        position.pixels <= position.minScrollExtent &&
        canExpandOuter()) {
      return value - position.minScrollExtent;
    }
    if (value > position.maxScrollExtent &&
        position.pixels >= position.maxScrollExtent &&
        canCollapseOuter()) {
      return value - position.maxScrollExtent;
    }
    return super.applyBoundaryConditions(position, value);
  }
}

class ProfileInnerScrollBehavior extends MaterialScrollBehavior {
  const ProfileInnerScrollBehavior({
    required this.canExpandOuter,
    required this.canCollapseOuter,
  });

  final bool Function() canExpandOuter;
  final bool Function() canCollapseOuter;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      ProfileInnerScrollPhysics(
        canExpandOuter: canExpandOuter,
        canCollapseOuter: canCollapseOuter,
        parent: super.getScrollPhysics(context),
      );
}

/// Pins its child below [topInset] once scrolled up to the status bar.
class PinnedBelowStatusBarSliver extends StatelessWidget {
  const PinnedBelowStatusBarSliver({
    super.key,
    required this.topInset,
    this.child,
  });

  final double topInset;
  final Widget? child;

  @override
  Widget build(BuildContext context) => PinnedBelowStatusBarRenderObjectWidget(
        topInset: topInset,
        child:
            Semantics(container: true, explicitChildNodes: true, child: child),
      );
}

class PinnedBelowStatusBarRenderObjectWidget
    extends SingleChildRenderObjectWidget {
  const PinnedBelowStatusBarRenderObjectWidget({
    required this.topInset,
    super.child,
  });

  final double topInset;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderPinnedBelowStatusBarSliver(topInset);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderPinnedBelowStatusBarSliver renderObject,
  ) {
    renderObject.topInset = topInset;
  }
}

class RenderPinnedBelowStatusBarSliver extends RenderSliverSingleBoxAdapter {
  RenderPinnedBelowStatusBarSliver(this._topInset);

  double _topInset;
  bool _pinned = false;
  bool get isPinned => _pinned;

  set topInset(double value) {
    if (_topInset == value) return;
    _topInset = value;
    markNeedsLayout();
  }

  double get _childExtent {
    final c = child;
    if (c == null) return 0.0;
    assert(c.hasSize);
    return switch (constraints.axis) {
      Axis.vertical => c.size.height,
      Axis.horizontal => c.size.width,
    };
  }

  @override
  double childMainAxisPosition(covariant RenderObject child) => 0;

  @override
  void performLayout() {
    final constraints = this.constraints;
    child?.layout(constraints.asBoxConstraints(), parentUsesSize: true);
    final childExtent = _childExtent;
    final double naturalTop = constraints.viewportMainAxisExtent.isFinite
        ? math.max(
            0.0,
            constraints.viewportMainAxisExtent -
                constraints.remainingPaintExtent,
          )
        : 0.0;
    final double pinnedOrigin = math.max(0.0, _topInset - naturalTop);
    _pinned = pinnedOrigin > 0;
    final double paintOrigin = math.max(constraints.overlap, pinnedOrigin);
    final double paintExtent = math.min(
      childExtent,
      math.max(0.0, constraints.remainingPaintExtent - paintOrigin),
    );
    final double layoutExtent = (childExtent - constraints.scrollOffset)
        .clamp(0.0, paintExtent)
        .toDouble();
    geometry = SliverGeometry(
      scrollExtent: childExtent,
      paintOrigin: paintOrigin,
      paintExtent: paintExtent,
      layoutExtent: layoutExtent,
      maxPaintExtent: childExtent,
      maxScrollObstructionExtent: childExtent,
      cacheExtent:
          calculateCacheOffset(constraints, from: 0.0, to: childExtent),
      hasVisualOverflow: true,
    );
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (geometry != null &&
        (geometry!.layoutExtent < _childExtent || _pinned)) {
      config.addTagForChildren(RenderViewport.excludeFromScrolling);
    }
  }
}
