import 'package:flutter/widgets.dart';

import 'follow_groups_controller.dart';

/// Provides access to the current account's [FollowGroups] controller across routes.
class FollowGroupsScope extends InheritedWidget {
  const FollowGroupsScope({
    super.key,
    required this.resolveGroups,
    required super.child,
  });

  factory FollowGroupsScope.value({
    Key? key,
    required FollowGroups groups,
    required Widget child,
  }) =>
      FollowGroupsScope(
        key: key,
        resolveGroups: () => groups,
        child: child,
      );

  final FollowGroups? Function() resolveGroups;

  static FollowGroups? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FollowGroupsScope>()
      ?.resolveGroups();

  @override
  bool updateShouldNotify(FollowGroupsScope oldWidget) =>
      resolveGroups != oldWidget.resolveGroups;
}
