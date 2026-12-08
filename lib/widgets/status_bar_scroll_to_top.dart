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

final _scrollToTopHandlers = Expando<VoidCallback>('scrollToTopHandler');

/// Registers a custom scroll-to-top handler for [scroll] (such as a centered
/// timeline that re-anchors to its newest post without overscroll frames).
void registerScrollToTopHandler(
  ScrollController scroll,
  VoidCallback handler,
) {
  _scrollToTopHandlers[scroll] = handler;
}

/// Unregisters [handler] for [scroll] if it is still the active handler.
void unregisterScrollToTopHandler(
  ScrollController scroll,
  VoidCallback handler,
) {
  if (identical(_scrollToTopHandlers[scroll], handler)) {
    _scrollToTopHandlers[scroll] = null;
  }
}

void scrollControllerToTop(ScrollController? scroll) {
  if (scroll == null) return;
  final handler = _scrollToTopHandlers[scroll];
  if (handler != null) {
    handler();
    return;
  }
  if (!scroll.hasClients || scroll.positions.length != 1) {
    return;
  }
  final position = scroll.position;
  if (!position.hasContentDimensions ||
      (position.pixels - position.minScrollExtent).abs() < 1) {
    return;
  }
  scroll.jumpTo(position.minScrollExtent);
  // Dynamic headers or lazy top slivers can adjust minScrollExtent right after
  // jumping; settle without any pull-down animation unless the user drags.
  void settle(int remaining) {
    if (remaining <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scroll.hasClients || scroll.positions.length != 1) return;
      final current = scroll.position;
      if (!current.hasContentDimensions || current.isScrollingNotifier.value) {
        return;
      }
      if ((current.pixels - current.minScrollExtent).abs() >= 1) {
        scroll.jumpTo(current.minScrollExtent);
        settle(remaining - 1);
      }
    });
  }

  settle(4);
}
