import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'reading_position.dart';

/// Ephemeral return offer for a single list or message category.
class ReturnToReadingController {
  ReturnToReadingController(this._changed);

  final VoidCallback _changed;
  ReadingPosition? _target, _anchor;
  ReadingPosition? get target => _target;
  Timer? _timer;
  bool _consumed = false;
  bool _userScroll = false;
  double _downward = 0;
  // A jump lands at the new minimum, which may change during recentering.
  double? _shownAt;

  static double dismissDistance(ScrollMetrics metrics) =>
      math.max(600.0, metrics.viewportDimension * .85);

  void beforeJump(ScrollMetrics metrics, ReadingPosition? Function() capture,
      {bool recenter = false}) {
    _anchor = null;
    _consumed = false;
    _downward = 0;
    if (_target != null) {
      _shownAt = null;
      return;
    }
    if (!recenter && metrics.pixels - metrics.minScrollExtent < 120) return;
    final saved = capture();
    if (saved != null) _show(saved);
  }

  void _show(ReadingPosition saved, [double? pixels]) {
    _timer?.cancel();
    _anchor = null;
    _target = saved;
    _shownAt = pixels;
    _timer = Timer(const Duration(seconds: 8), dismiss);
    _changed();
  }

  void dismiss() {
    reset();
    _consumed = true;
    _changed();
  }

  void reset() {
    _timer?.cancel();
    _timer = null;
    _target = _anchor = null;
    _shownAt = null;
    _consumed = false;
    _userScroll = false;
    _downward = 0;
  }

  void dispose() => reset();

  void observe(ScrollNotification event, ReadingPosition? Function() capture,
      {bool Function(ReadingPosition, double)? reachedTarget}) {
    final m = event.metrics;
    final pixels = m.pixels.clamp(m.minScrollExtent, m.maxScrollExtent);
    if (event is ScrollEndNotification) {
      _userScroll = false;
      return;
    }
    if (event is ScrollStartNotification) {
      _userScroll = event.dragDetails != null;
      if (!_userScroll) {
        _anchor = null;
      } else if (!_consumed && _target == null) {
        _anchor ??= capture();
      }
      return;
    }
    if (event is! ScrollUpdateNotification) return;
    if (event.dragDetails != null) _userScroll = true;
    final previous = (m.pixels - (event.scrollDelta ?? 0))
        .clamp(m.minScrollExtent, m.maxScrollExtent);
    final delta = pixels - previous;
    if (delta == 0) return;
    final saved = _target;
    if (saved != null) {
      if (delta > 0 &&
          (pixels - (_shownAt ?? m.minScrollExtent) >= dismissDistance(m) ||
              (reachedTarget?.call(saved, pixels) ??
                  (pixels >= saved.pixels)))) {
        dismiss();
      }
      return;
    }
    if (delta > 0) _anchor = null;
    if (!_userScroll && event.dragDetails == null) return;
    if (delta > 0) {
      if (_consumed) {
        _downward += delta;
        if (_downward >= 120) _consumed = false;
      }
      return;
    }
    _downward = 0;
    if (_consumed) return;
    final anchor = _anchor ??= capture();
    if (anchor != null &&
        anchor.pixels - pixels >= math.max(1000.0, m.viewportDimension * 1.5)) {
      _show(anchor, pixels);
    }
  }
}
