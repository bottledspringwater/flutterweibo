import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Connects iOS's native status-bar event to a page's active custom controller.
/// Embedded pages leave this to their shell so only one handler scrolls a list.
class StatusBarScrollToTop extends StatefulWidget {
  const StatusBarScrollToTop({
    super.key,
    required this.controller,
    required this.child,
    this.enabled = true,
    this.canScroll,
  });

  final ScrollController? Function() controller;
  final Widget child;
  final bool enabled;
  final bool Function()? canScroll;

  @override
  State<StatusBarScrollToTop> createState() => _StatusBarScrollToTopState();
}

class _StatusBarScrollToTopState extends State<StatusBarScrollToTop>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void handleStatusBarTap() {
    if (!mounted ||
        !widget.enabled ||
        Theme.of(context).platform != TargetPlatform.iOS ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent != true ||
        widget.canScroll?.call() == false) return;
    scrollControllerToTop(widget.controller());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

void scrollControllerToTop(ScrollController? scroll) {
  if (scroll == null || !scroll.hasClients || scroll.positions.length != 1) {
    return;
  }
  final position = scroll.position;
  if (!position.hasContentDimensions ||
      position.pixels == position.minScrollExtent) {
    return;
  }
  unawaited(scroll.animateTo(position.minScrollExtent,
      duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic));
}
