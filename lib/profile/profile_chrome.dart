import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../navigation/home_board_navigation.dart' show HomeStyleTabs;
import '../navigation/tab_swipe_pages.dart';
import '../ui/app_ui.dart';

export '../navigation/tab_swipe_pages.dart'
    show SliverHorizontalSlide, TabSwipeDetector;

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

/// Unified profile tab strip with optional trailing and pinned controls.
class ProfileTabStrip extends StatelessWidget {
  const ProfileTabStrip({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.page,
    this.onDoubleTapSelected,
    this.trailing,
    this.pinnedProgress,
    this.canScroll,
    this.backToTopTooltip,
    this.onBackToTop,
    this.onPinnedBack,
    this.pinnedBackTooltip,
  });

  final Map<String, String> labels;
  final String selected;
  final ValueChanged<String> onSelected;
  final ValueListenable<double?>? page;
  final VoidCallback? onDoubleTapSelected;
  final Widget? trailing;
  final ValueListenable<double>? pinnedProgress;
  final ValueListenable<bool>? canScroll;
  final String? backToTopTooltip;
  final VoidCallback? onBackToTop;
  final VoidCallback? onPinnedBack;
  final String? pinnedBackTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final showPinnedControl = onPinnedBack == null &&
        theme.platform == TargetPlatform.android &&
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
              if (pinnedProgress != null && onPinnedBack != null)
                ValueListenableBuilder<double>(
                  valueListenable: pinnedProgress!,
                  builder: (context, progress, _) {
                    final show = progress > 0.45;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      curve: Curves.easeOutCubic,
                      width: show ? 36 : 0,
                      height: 36,
                      clipBehavior: Clip.hardEdge,
                      decoration: const BoxDecoration(),
                      child: show
                          ? Tooltip(
                              message: pinnedBackTooltip ?? '',
                              child: Semantics(
                                button: true,
                                label: pinnedBackTooltip ?? '',
                                child: AppPressable(
                                  key: const ValueKey('profile-pinned-back'),
                                  onPressed: onPinnedBack,
                                  borderRadius: BorderRadius.circular(18),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: colors.surfaceContainerHigh,
                                      shape: BoxShape.circle,
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      Icons.arrow_back_ios_new_rounded,
                                      size: 16,
                                      color: colors.onSurface,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : null,
                    );
                  },
                ),
              Expanded(
                child: HomeStyleTabs<String>(
                  id: 'profile',
                  labels: labels,
                  selected: selected,
                  page: page,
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
                          animation:
                              Listenable.merge([pinnedProgress!, canScroll!]),
                          builder: (context, _) {
                            final show = pinnedProgress!.value > 0.45 &&
                                canScroll!.value;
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
                                                Icons
                                                    .vertical_align_top_rounded,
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

/// Maps the profile's existing tab API to the shared swipe detector.
class ProfileTabSwipeDetector extends StatefulWidget {
  const ProfileTabSwipeDetector({
    super.key,
    required this.tabIds,
    required this.selected,
    required this.onSelect,
    required this.child,
    this.pageProgress,
  });

  final List<String> tabIds;
  final String selected;
  final ValueChanged<String> onSelect;
  final Widget child;
  final ValueNotifier<double?>? pageProgress;

  @override
  State<ProfileTabSwipeDetector> createState() =>
      _ProfileTabSwipeDetectorState();
}

class _ProfileTabSwipeDetectorState extends State<ProfileTabSwipeDetector> {
  late final _internalProgress = ValueNotifier<double?>(null);

  @override
  void dispose() {
    _internalProgress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TabSwipeDetector<String>(
        tabs: widget.tabIds,
        selected: widget.selected,
        onSelected: widget.onSelect,
        progress: widget.pageProgress ?? _internalProgress,
        child: widget.child,
      );
}
