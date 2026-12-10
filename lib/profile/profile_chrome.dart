import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../navigation/home_board_navigation.dart' show HomeStyleTabs;
import '../ui/app_ui.dart';
import 'profile_tab_swipe_settings.dart';

/// Shared Android top-bar action button that jumps the active profile view back to the top.
class ProfileBackToTopAction extends StatelessWidget {
  const ProfileBackToTopAction({
    super.key,
    required this.canScroll,
    required this.tooltip,
    required this.onPressed,
  });

  final ValueListenable<bool> canScroll;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: canScroll,
        builder: (context, enabled, _) => GlassTopAction(
          key: const ValueKey('profile-scroll-to-top'),
          tooltip: tooltip,
          onPressed: enabled ? onPressed : null,
          icon: const Icon(Icons.vertical_align_top_rounded),
        ),
      );
}

/// Unified profile tab strip with an optional filter slot and pinned Android back-to-top button.
class ProfileTabStrip extends StatelessWidget {
  const ProfileTabStrip({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.onDoubleTapSelected,
    this.trailing,
    this.pinnedProgress,
    this.canScroll,
    this.backToTopTooltip,
    this.onBackToTop,
  });

  final Map<String, String> labels;
  final String selected;
  final ValueChanged<String> onSelected;
  final VoidCallback? onDoubleTapSelected;
  final Widget? trailing;
  final ValueListenable<double>? pinnedProgress;
  final ValueListenable<bool>? canScroll;
  final String? backToTopTooltip;
  final VoidCallback? onBackToTop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final showPinnedControl = Theme.of(context).platform == TargetPlatform.android &&
        pinnedProgress != null &&
        canScroll != null &&
        onBackToTop != null;
    return Material(
      key: const ValueKey('profile-tabs'),
      color: theme.scaffoldBackgroundColor,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: HomeStyleTabs<String>(
                  id: 'profile',
                  labels: labels,
                  selected: selected,
                  onSelected: onSelected,
                  onDoubleTapSelected: onDoubleTapSelected ?? onBackToTop,
                  compact: true,
                ),
              ),
              if (trailing != null || showPinnedControl)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6, end: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (trailing case final trailingWidget?) trailingWidget,
                      if (showPinnedControl)
                        AnimatedBuilder(
                          animation: Listenable.merge([pinnedProgress!, canScroll!]),
                          builder: (context, _) {
                            final show =
                                pinnedProgress!.value > 0.45 && canScroll!.value;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              curve: Curves.easeOutCubic,
                              width: show ? (trailing != null ? 38 : 32) : 0,
                              height: 32,
                              clipBehavior: Clip.hardEdge,
                              decoration: const BoxDecoration(),
                              child: show
                                  ? Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: Tooltip(
                                        message: backToTopTooltip ?? '',
                                        child: Semantics(
                                          button: true,
                                          label: backToTopTooltip ?? '',
                                          child: AppPressable(
                                            key: const ValueKey(
                                                'profile-pinned-scroll-to-top'),
                                            onPressed: onBackToTop,
                                            borderRadius:
                                                BorderRadius.circular(16),
                                            child: Container(
                                              width: 32,
                                              height: 32,
                                              decoration: BoxDecoration(
                                                color:
                                                    colors.surfaceContainerHigh,
                                                shape: BoxShape.circle,
                                              ),
                                              alignment: Alignment.center,
                                              child: Icon(
                                                Icons.vertical_align_top_rounded,
                                                size: 18,
                                                color: colors.onSurface,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            );
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ),
          Divider(height: 1, thickness: 1, color: colors.outlineVariant),
        ],
      ),
    );
  }
}

/// Optional horizontal swipe-to-switch-tab detector governed by [ProfileTabSwipeSettings].
///
/// Horizontal scrollables (e.g., tab strip or album category chips) claim horizontal
/// scroll notifications and suppress tab switching for that pointer gesture.
class ProfileTabSwipeDetector extends StatefulWidget {
  const ProfileTabSwipeDetector({
    super.key,
    required this.tabIds,
    required this.selected,
    required this.onSelect,
    required this.child,
  });

  final List<String> tabIds;
  final String selected;
  final ValueChanged<String> onSelect;
  final Widget child;

  @override
  State<ProfileTabSwipeDetector> createState() =>
      _ProfileTabSwipeDetectorState();
}

class _ProfileTabSwipeDetectorState extends State<ProfileTabSwipeDetector> {
  static const _edgeGuard = 24.0;
  static const _minSwipeDistance = 64.0;

  int? _pointer;
  Offset? _downPosition;
  bool _horizontalScrollClaimed = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: ProfileTabSwipeSettings.enabled,
        builder: (context, enabled, child) {
          if (!enabled || widget.tabIds.length <= 1) {
            return child!;
          }
          return NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (_pointer != null &&
                  notification.metrics.axis == Axis.horizontal &&
                  (notification is ScrollStartNotification ||
                      notification is ScrollUpdateNotification ||
                      notification is OverscrollNotification)) {
                _horizontalScrollClaimed = true;
              }
              return false;
            },
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (event) {
                if (Theme.of(context).platform == TargetPlatform.iOS &&
                    event.position.dx < _edgeGuard) {
                  _pointer = null;
                  _downPosition = null;
                  return;
                }
                _pointer = event.pointer;
                _downPosition = event.position;
                _horizontalScrollClaimed = false;
              },
              onPointerCancel: (event) {
                if (event.pointer == _pointer) {
                  _pointer = null;
                  _downPosition = null;
                  _horizontalScrollClaimed = false;
                }
              },
              onPointerUp: (event) {
                if (event.pointer != _pointer || _downPosition == null) return;
                final down = _downPosition!;
                final claimed = _horizontalScrollClaimed;
                _pointer = null;
                _downPosition = null;
                _horizontalScrollClaimed = false;
                if (claimed) return;
                final delta = event.position - down;
                if (delta.dx.abs() < _minSwipeDistance ||
                    delta.dx.abs() <= delta.dy.abs() * 1.4) {
                  return;
                }
                final rtl = Directionality.of(context) == TextDirection.rtl;
                final step = (delta.dx < 0 ? 1 : -1) * (rtl ? -1 : 1);
                final currentIndex = widget.tabIds.indexOf(widget.selected);
                if (currentIndex < 0) return;
                final targetIndex = currentIndex + step;
                if (targetIndex < 0 || targetIndex >= widget.tabIds.length) {
                  return;
                }
                widget.onSelect(widget.tabIds[targetIndex]);
              },
              child: child!,
            ),
          );
        },
        child: widget.child,
      );
}
