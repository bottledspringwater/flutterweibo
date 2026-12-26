import 'package:flutter/rendering.dart';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class _CollapsibleWrapParentData extends ContainerBoxParentData<RenderBox> {
  bool visible = true;
}

class CollapsibleWrap extends MultiChildRenderObjectWidget {
  const CollapsibleWrap({
    super.key,
    required this.spacing,
    required this.runSpacing,
    required this.collapseRuns,
    required this.expanded,
    required this.textDirection,
    required this.onOverflowChanged,
    super.children,
  });

  final double spacing;
  final double runSpacing;
  final int collapseRuns;
  final bool expanded;
  final TextDirection textDirection;
  final ValueChanged<bool> onOverflowChanged;

  @override
  _CollapsibleWrapRenderBox createRenderObject(BuildContext context) =>
      _CollapsibleWrapRenderBox(
        spacing: spacing,
        runSpacing: runSpacing,
        collapseRuns: collapseRuns,
        expanded: expanded,
        textDirection: textDirection,
        onOverflowChanged: onOverflowChanged,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _CollapsibleWrapRenderBox renderObject,
  ) {
    renderObject
      ..spacing = spacing
      ..runSpacing = runSpacing
      ..collapseRuns = collapseRuns
      ..expanded = expanded
      ..textDirection = textDirection
      ..onOverflowChanged = onOverflowChanged;
  }
}

class _CollapsibleWrapRenderBox extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CollapsibleWrapParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _CollapsibleWrapParentData> {
  _CollapsibleWrapRenderBox({
    required double spacing,
    required double runSpacing,
    required int collapseRuns,
    required bool expanded,
    required TextDirection textDirection,
    ValueChanged<bool>? onOverflowChanged,
  })  : _spacing = spacing,
        _runSpacing = runSpacing,
        _collapseRuns = collapseRuns,
        _expanded = expanded,
        _textDirection = textDirection,
        _onOverflowChanged = onOverflowChanged;

  double _spacing;
  double get spacing => _spacing;
  set spacing(double value) {
    if (_spacing == value) return;
    _spacing = value;
    markNeedsLayout();
  }

  double _runSpacing;
  double get runSpacing => _runSpacing;
  set runSpacing(double value) {
    if (_runSpacing == value) return;
    _runSpacing = value;
    markNeedsLayout();
  }

  int _collapseRuns;
  int get collapseRuns => _collapseRuns;
  set collapseRuns(int value) {
    if (_collapseRuns == value) return;
    _collapseRuns = value;
    markNeedsLayout();
  }

  bool _expanded;
  bool get expanded => _expanded;
  set expanded(bool value) {
    if (_expanded == value) return;
    _expanded = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  ValueChanged<bool>? _onOverflowChanged;
  set onOverflowChanged(ValueChanged<bool>? value) {
    _onOverflowChanged = value;
  }

  bool? _lastReportedOverflow;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CollapsibleWrapParentData) {
      child.parentData = _CollapsibleWrapParentData();
    }
  }

  ({Size size, bool overflows}) _measureLayout(
    BoxConstraints constraints, {
    required bool applyChildLayout,
  }) {
    final maxWidth =
        constraints.hasBoundedWidth ? constraints.maxWidth : double.infinity;
    final childConstraints = BoxConstraints(maxWidth: maxWidth);
    var x = 0.0;
    var y = 0.0;
    var runHeight = 0.0;
    var run = 1;
    var visibleHeight = 0.0;
    var usedWidth = 0.0;

    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _CollapsibleWrapParentData;
      final childSize = applyChildLayout
          ? (child..layout(childConstraints, parentUsesSize: true)).size
          : child.getDryLayout(childConstraints);

      if (x > 0 && x + childSize.width > maxWidth) {
        run++;
        y += runHeight + _runSpacing;
        x = 0;
        runHeight = 0;
      }

      final isVisible = _expanded || run <= _collapseRuns;
      runHeight = math.max(runHeight, childSize.height);
      if (applyChildLayout) {
        data.visible = isVisible;
        if (isVisible) {
          final dx = _textDirection == TextDirection.rtl && maxWidth.isFinite
              ? maxWidth - x - childSize.width
              : x;
          data.offset = Offset(dx, y);
        }
      }
      if (isVisible) {
        visibleHeight = math.max(visibleHeight, y + runHeight);
        usedWidth = math.max(usedWidth, x + childSize.width);
      }
      x += childSize.width + _spacing;
      child = data.nextSibling;
    }

    final resolvedWidth =
        constraints.hasBoundedWidth ? constraints.maxWidth : usedWidth;
    return (
      size: constraints.constrain(Size(resolvedWidth, visibleHeight)),
      overflows: run > _collapseRuns,
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _measureLayout(constraints, applyChildLayout: false).size;

  @override
  void performLayout() {
    final measured = _measureLayout(constraints, applyChildLayout: true);
    size = measured.size;
    if (_lastReportedOverflow != measured.overflows) {
      _lastReportedOverflow = measured.overflows;
      final callback = _onOverflowChanged;
      if (callback != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          callback(measured.overflows);
        });
      }
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _CollapsibleWrapParentData;
      if (data.visible) {
        context.paintChild(child, data.offset + offset);
      }
      child = data.nextSibling;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var child = lastChild;
    while (child != null) {
      final data = child.parentData! as _CollapsibleWrapParentData;
      if (data.visible) {
        final isHit = result.addWithPaintOffset(
          offset: data.offset,
          position: position,
          hitTest: (result, transformed) =>
              child!.hitTest(result, position: transformed),
        );
        if (isHit) return true;
      }
      child = data.previousSibling;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _CollapsibleWrapParentData;
      if (data.visible) {
        visitor(child);
      }
      child = data.nextSibling;
    }
  }
}
