import 'package:flutter/gestures.dart'
    show
        Drag,
        GestureDisposition,
        OneSequenceGestureRecognizer,
        VelocityTracker,
        computeHitSlop,
        kMaxFlingVelocity,
        kMinFlingVelocity;
import 'package:material_ui/material_ui.dart';

class GalleryHorizontalPageDragRecognizer
    extends OneSequenceGestureRecognizer {
  GalleryHorizontalPageDragRecognizer({
    required this.canPage,
    required this.onStartDrag,
  });

  bool Function() canPage;
  Drag? Function(DragStartDetails details, VoidCallback disposeCallback)
      onStartDrag;

  int? _pointer;
  Offset? _startGlobal;
  Offset? _lastGlobal;
  VelocityTracker? _velocity;
  bool _thresholdMet = false;
  bool _accepted = false;
  Drag? _drag;

  @override
  void addPointer(PointerDownEvent event) {
    if (_pointer != null) {
      if (!_accepted) {
        resolve(GestureDisposition.rejected);
      }
      return;
    }
    if (!canPage()) return;
    _pointer = event.pointer;
    _startGlobal = event.position;
    _lastGlobal = event.position;
    _thresholdMet = false;
    _accepted = false;
    _velocity = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
    super.addPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      if (!event.synthesized) {
        _velocity?.addPosition(event.timeStamp, event.position);
      }
      if (_accepted) {
        final dx = event.position.dx - _lastGlobal!.dx;
        _lastGlobal = event.position;
        _drag?.update(DragUpdateDetails(
          sourceTimeStamp: event.timeStamp,
          delta: Offset(dx, 0),
          primaryDelta: dx,
          globalPosition: event.position,
          localPosition: event.position,
        ));
      } else {
        if (!canPage()) {
          resolve(GestureDisposition.rejected);
          stopTrackingPointer(event.pointer);
          return;
        }
        final total = event.position - _startGlobal!;
        final slop = computeHitSlop(event.kind, gestureSettings);
        if (total.dy.abs() > slop && total.dy.abs() >= total.dx.abs()) {
          resolve(GestureDisposition.rejected);
          stopTrackingPointer(event.pointer);
          return;
        }
        _lastGlobal = event.position;
        if (total.dx.abs() > slop && total.dx.abs() > total.dy.abs()) {
          _thresholdMet = true;
          resolve(GestureDisposition.accepted);
        }
      }
    } else if (event is PointerUpEvent) {
      if (_accepted) {
        var velocity = Velocity.zero;
        var primaryVelocity = 0.0;
        final estimate = _velocity?.getVelocityEstimate();
        if (estimate != null &&
            estimate.pixelsPerSecond.dx.abs() > kMinFlingVelocity &&
            estimate.offset.dx.abs() >
                computeHitSlop(event.kind, gestureSettings)) {
          final dx = estimate.pixelsPerSecond.dx
              .clamp(-kMaxFlingVelocity, kMaxFlingVelocity)
              .toDouble();
          velocity = Velocity(pixelsPerSecond: Offset(dx, 0));
          primaryVelocity = dx;
        }
        _drag?.end(DragEndDetails(
          velocity: velocity,
          primaryVelocity: primaryVelocity,
          globalPosition: event.position,
          localPosition: event.position,
        ));
        _drag = null;
      } else {
        resolve(GestureDisposition.rejected);
      }
      stopTrackingPointer(event.pointer);
    } else if (event is PointerCancelEvent) {
      _drag?.cancel();
      _drag = null;
      resolve(GestureDisposition.rejected);
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer != _pointer || _accepted || !_thresholdMet || !canPage()) {
      stopTrackingPointer(pointer);
      return;
    }
    _accepted = true;
    final start = _startGlobal!;
    _drag = onStartDrag(
      DragStartDetails(globalPosition: start, localPosition: start),
      () => _drag = null,
    );
    final current = _lastGlobal;
    if (current != null) {
      final dx = current.dx - start.dx;
      if (dx != 0) {
        _drag?.update(DragUpdateDetails(
          delta: Offset(dx, 0),
          primaryDelta: dx,
          globalPosition: current,
          localPosition: current,
        ));
      }
    }
  }

  @override
  void rejectGesture(int pointer) {
    _drag?.cancel();
    _drag = null;
    stopTrackingPointer(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    _startGlobal = null;
    _lastGlobal = null;
    _velocity = null;
    _thresholdMet = false;
    _accepted = false;
  }

  @override
  void dispose() {
    _drag?.cancel();
    _drag = null;
    super.dispose();
  }

  @override
  String get debugDescription => 'gallery horizontal page drag';
}
