import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_haptics.dart';

class AppRefreshIndicator extends StatelessWidget {
  const AppRefreshIndicator({
    super.key,
    required this.onRefresh,
    required this.child,
    this.notificationPredicate = defaultScrollNotificationPredicate,
    this.edgeOffset = 0,
    this.haptics = true,
  });

  final Future<void> Function() onRefresh;
  final ScrollNotificationPredicate notificationPredicate;
  final Widget child;

  /// Height of any chrome overlapping the top of this widget.
  final double edgeOffset;
  final bool haptics;

  @override
  Widget build(BuildContext context) => _RefreshIndicatorWithStatus(
        onRefresh: onRefresh,
        notificationPredicate: notificationPredicate,
        edgeOffset: edgeOffset,
        onStatusChange: haptics
            ? (status) {
                if (status == RefreshIndicatorStatus.armed) {
                  unawaited(AppHaptics.light(context));
                }
              }
            : null,
        child: child,
      );
}

// The spinner constructors do not accept a status callback. The framework
// state reads this getter for its own drag/arm transitions.
class _RefreshIndicatorWithStatus extends RefreshIndicator {
  const _RefreshIndicatorWithStatus({
    required super.onRefresh,
    required super.notificationPredicate,
    required super.edgeOffset,
    required super.child,
    required this.onStatusChange,
  }) : super(displacement: 40);

  @override
  final ValueChanged<RefreshIndicatorStatus?>? onStatusChange;
}
