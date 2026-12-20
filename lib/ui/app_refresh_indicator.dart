import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import 'app_haptics.dart';

class AppRefreshController {
  AppRefreshController({Future<void> Function()? fallbackRefresh})
      : _fallbackRefresh = fallbackRefresh;

  static const manualCooldown = Duration(milliseconds: 1500);
  final _attachments = <GlobalKey<RefreshIndicatorState>>[];
  Future<void> Function()? _fallbackRefresh;
  DateTime? _lastCompletedAt;
  Future<void>? _inFlight;
  int _epoch = 0;

  GlobalKey<RefreshIndicatorState>? get _activeKey {
    for (final key in _attachments.reversed) {
      if (key.currentState?.mounted == true) return key;
    }
    return null;
  }

  bool get isRefreshing => _inFlight != null;
  bool get hasIndicator => _activeKey != null;

  void setFallback(Future<void> Function()? fallback) {
    _fallbackRefresh = fallback;
  }

  void reset() {
    _epoch++;
    _inFlight = null;
    _lastCompletedAt = null;
  }

  Future<void> runRefresh(Future<void> Function() action) {
    if (_inFlight != null) return _inFlight!;
    final completer = Completer<void>();
    final epoch = _epoch;
    _inFlight = completer.future;
    completer.complete(() async {
      try {
        await action();
        if (epoch == _epoch && identical(_inFlight, completer.future)) {
          _lastCompletedAt = clock.now();
        }
      } finally {
        if (epoch == _epoch && identical(_inFlight, completer.future)) {
          _inFlight = null;
        }
      }
    }());
    return completer.future;
  }

  Future<void> trigger({bool bypassCooldown = false}) async {
    if (_inFlight != null) return _inFlight!;
    if (!bypassCooldown &&
        _lastCompletedAt != null &&
        clock.now().difference(_lastCompletedAt!) < manualCooldown) {
      return;
    }
    final key = _activeKey;
    if (key?.currentState case final state? when state.mounted) {
      await state.show();
    } else if (_fallbackRefresh case final fallback?) {
      await runRefresh(fallback);
    }
  }
}

class AppRefreshSlot extends InheritedWidget {
  const AppRefreshSlot(
      {super.key, required this.controller, required super.child});

  final AppRefreshController controller;

  static AppRefreshController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppRefreshSlot>()?.controller;

  @override
  bool updateShouldNotify(AppRefreshSlot old) =>
      !identical(controller, old.controller);
}

class AppRefreshIndicator extends StatefulWidget {
  const AppRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.notificationPredicate = defaultScrollNotificationPredicate,
    this.edgeOffset = 0,
    this.haptics = true,
    this.controller,
    this.attachToSlot = true,
  });

  final Future<void> Function() onRefresh;
  final ScrollNotificationPredicate notificationPredicate;
  final Widget child;
  final AppRefreshController? controller;
  final bool attachToSlot;

  /// Height of any chrome overlapping the top of this widget.
  final double edgeOffset;
  final bool haptics;

  @override
  State<AppRefreshIndicator> createState() => _AppRefreshIndicatorState();
}

class _AppRefreshIndicatorState extends State<AppRefreshIndicator> {
  final _indicatorKey = GlobalKey<RefreshIndicatorState>();
  AppRefreshController? _controller;

  void _syncController() {
    final resolved = widget.controller ??
        (widget.attachToSlot ? AppRefreshSlot.maybeOf(context) : null);
    final next = TickerMode.valuesOf(context).enabled ? resolved : null;
    if (identical(next, _controller)) return;
    _detach();
    _controller = next;
    next?._attachments.add(_indicatorKey);
  }

  void _detach() {
    _controller?._attachments.remove(_indicatorKey);
    _controller = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncController();
  }

  @override
  void didUpdateWidget(AppRefreshIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController();
  }

  @override
  void deactivate() {
    _detach();
    super.deactivate();
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return _RefreshIndicatorWithStatus(
      key: _indicatorKey,
      onRefresh: controller == null
          ? widget.onRefresh
          : () => controller.runRefresh(widget.onRefresh),
      notificationPredicate: widget.notificationPredicate,
      edgeOffset: widget.edgeOffset,
      onStatusChange: widget.haptics
          ? (status) {
              if (status == RefreshIndicatorStatus.armed) {
                unawaited(AppHaptics.light(context));
              }
            }
          : null,
      child: widget.child,
    );
  }
}

// The spinner constructors do not accept a status callback. The framework
// state reads this getter for its own drag/arm transitions.
class _RefreshIndicatorWithStatus extends RefreshIndicator {
  const _RefreshIndicatorWithStatus({
    super.key,
    required super.onRefresh,
    required super.notificationPredicate,
    required super.edgeOffset,
    required super.child,
    required this.onStatusChange,
  }) : super(
          displacement: 40,
          triggerMode: RefreshIndicatorTriggerMode.anywhere,
        );

  @override
  final ValueChanged<RefreshIndicatorStatus?>? onStatusChange;
}
