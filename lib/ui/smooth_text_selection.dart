import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'app_haptics.dart';

abstract interface class SmoothSelectionOwner {
  void clearSelection();
}

abstract final class ActiveTextSelectionTracker {
  static SmoothSelectionOwner? _owner;
  static final _active = ValueNotifier(false);
  static ValueListenable<bool> get hasActiveSelection => _active;

  static void clearOthers(SmoothSelectionOwner owner) {
    if (_owner != owner) _owner?.clearSelection();
  }

  static void update(SmoothSelectionOwner owner, bool active) {
    if (active) {
      final previous = _owner;
      _owner = owner;
      if (previous != owner) previous?.clearSelection();
    } else if (_owner == owner) {
      _owner = null;
    } else {
      return;
    }
    // A selected row can be removed during a parent rebuild.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _publish());
    } else {
      _publish();
    }
  }

  static void _publish() => _active.value = _owner != null;

  @visibleForTesting
  static void resetForTest() {
    _owner = null;
    _publish();
  }
}

class SmoothSelectionScope extends StatelessWidget {
  const SmoothSelectionScope(
      {super.key,
      required this.delegate,
      required this.owner,
      required this.child});
  final SmoothSelectionContainerDelegate delegate;
  final SmoothSelectionOwner owner;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          ActiveTextSelectionTracker.clearOthers(owner);
          delegate._down(event);
        },
        onPointerMove: delegate._move,
        onPointerUp: delegate._finish,
        onPointerCancel: delegate._finish,
        child: SelectionContainer(delegate: delegate, child: child),
      );
}

class SmoothSelectionContainerDelegate
    extends StaticSelectionContainerDelegate {
  SmoothSelectionContainerDelegate(
      {required this.context, required this.onLongPressDragStateChanged});
  final BuildContext context;
  final ValueChanged<bool> onLongPressDragStateChanged;
  final _info = ValueNotifier(MagnifierInfo.empty);
  final _clock = Stopwatch();
  MagnifierController? _magnifier;
  int? _pointer;
  Offset? _latest;
  bool get _isPointerDown => _pointer != null;
  bool _isLongPressDragging = false;
  late Offset _originTouchGlobal;
  Offset? _originStartGlobal, _originEndGlobal;
  double _lineHeight = 0;
  int _length = 0;

  // Register the nested container in the same frame as its first paragraph.
  // Otherwise the outer delegate can miss a press before the next frame.
  bool _pendingContent = false;

  @override
  SelectionGeometry get value =>
      _pendingContent ? super.value.copyWith(hasContent: true) : super.value;

  @override
  void add(Selectable selectable) {
    super.add(selectable);
    if (!value.hasContent) {
      _pendingContent = true;
      notifyListeners();
    }
  }

  @override
  void didChangeSelectables() {
    _pendingContent = false;
    super.didChangeSelectables();
  }

  void _down(PointerDownEvent event) {
    if (_isPointerDown || event.kind != PointerDeviceKind.touch) return;
    _pointer = event.pointer;
    _latest = event.position;
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer == _pointer) _latest = event.position;
  }

  void _finish(PointerEvent event) {
    if (event.pointer == _pointer) endDrag();
  }

  void endDrag() {
    _pointer = null;
    _latest = null;
    if (!_isLongPressDragging) return;
    _isLongPressDragging = false;
    _clock.stop();
    final controller = _magnifier;
    _magnifier = null;
    if (controller?.overlayEntry != null) {
      // Detach the iOS exit animation so removal is synchronous, even on dispose.
      controller!.animationController = null;
      unawaited(controller.hide());
    }
    onLongPressDragStateChanged(false);
  }

  Offset? _center(SelectionPoint? point) => point == null
      ? null
      : MatrixUtils.transformPoint(getTransformTo(null),
          point.localPosition - Offset(0, point.lineHeight / 2));

  void _updateLoupe(Offset position) {
    final point = value.endSelectionPoint ?? value.startSelectionPoint;
    final center = _center(point) ?? position;
    final height = point?.lineHeight ?? _lineHeight;
    final bounds = MatrixUtils.transformRect(
        getTransformTo(null), Offset.zero & containerSize);
    _info.value = MagnifierInfo(
      globalGesturePosition: position,
      caretRect: Rect.fromCenter(center: center, width: 1, height: height),
      fieldBounds: bounds,
      currentLineBoundaries: Rect.fromLTWH(
          bounds.left, center.dy - height / 2, bounds.width, height),
    );
  }

  void _begin(Offset position) {
    _originTouchGlobal = position;
    _originStartGlobal = _center(value.startSelectionPoint);
    _originEndGlobal = _center(value.endSelectionPoint);
    _lineHeight = value.startSelectionPoint?.lineHeight ?? 0;
    _length = getSelectedContent()?.plainText.length ?? 0;
    _isLongPressDragging = true;
    onLongPressDragStateChanged(true);
    unawaited(AppHaptics.medium(context));
    _clock
      ..reset()
      ..start();
    if (Overlay.maybeOf(context) == null ||
        MediaQuery.maybeAccessibleNavigationOf(context) == true) return;
    final controller = MagnifierController();
    _updateLoupe(position);
    final loupe = TextMagnifier.adaptiveMagnifierConfiguration
        .magnifierBuilder(context, controller, _info);
    if (loupe == null) return;
    _magnifier = controller;
    unawaited(controller.show(context: context, builder: (_) => loupe));
  }

  @override
  SelectionResult dispatchSelectionEvent(SelectionEvent event) {
    if (event is SelectWordSelectionEvent &&
        _isPointerDown &&
        !_isLongPressDragging) {
      final result = super.dispatchSelectionEvent(event);
      _begin(event.globalPosition);
      return result;
    }
    if (event is! SelectionEdgeUpdateEvent ||
        !_isLongPressDragging ||
        event.granularity != TextGranularity.word) {
      return super.dispatchSelectionEvent(event);
    }
    final position = event.globalPosition;
    if ((position - _originTouchGlobal).distance <= 4) {
      _updateLoupe(_latest ?? position);
      return SelectionResult.end;
    }
    final start = _originStartGlobal;
    final end = _originEndGlobal;
    if (start != null && end != null) {
      final mid = (start + end) / 2;
      final dy = position.dy - mid.dy;
      final before = dy < -_lineHeight * .45 ||
          (dy.abs() <= _lineHeight * .55 && position.dx < mid.dx);
      super.dispatchSelectionEvent(SelectionEdgeUpdateEvent.forStart(
          globalPosition: before ? end : start));
    }
    final result = super.dispatchSelectionEvent(
        SelectionEdgeUpdateEvent.forEnd(globalPosition: position));
    _updateLoupe(position);
    final length = getSelectedContent()?.plainText.length ?? 0;
    if (length != _length && _clock.elapsedMilliseconds >= 28) {
      unawaited(AppHaptics.selection(context));
      _clock.reset();
    }
    _length = length;
    return result;
  }

  @override
  void dispose() {
    endDrag();
    _info.dispose();
    super.dispose();
  }
}
