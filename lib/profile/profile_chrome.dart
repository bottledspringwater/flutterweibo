import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../navigation/home_board_navigation.dart' show HomeStyleTabs;
import '../navigation/tab_swipe_pages.dart';
import '../ui/app_theme_data.dart'
    show appCapsuleRadius, appCardDividerColor, appCardDividerThickness;
import '../ui/app_ui.dart';

export '../navigation/tab_swipe_pages.dart'
    show SliverHorizontalSlide, TabSwipeDetector;

/// Scrolls the active profile to the top on platforms without the iOS status-bar gesture.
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
        theme.platform != TargetPlatform.iOS &&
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
                      duration: appReduceMotion(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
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
                                  borderRadius:
                                      BorderRadius.circular(appCapsuleRadius),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: colors.surfaceContainerHigh,
                                      shape: BoxShape.circle,
                                    ),
                                    alignment: Alignment.center,
                                    child: const BackButtonIcon(),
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
                              duration: appReduceMotion(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 140),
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
                                            borderRadius: BorderRadius.circular(
                                                appCapsuleRadius),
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
          Divider(
              height: appCardDividerThickness,
              thickness: appCardDividerThickness,
              color: appCardDividerColor(theme)),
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

class ProfileMetricEntry {
  const ProfileMetricEntry({
    required this.child,
    required this.estimatedWidth,
  });

  final Widget child;
  final double estimatedWidth;
}

/// Renders inline profile metrics separated by [separatorText] within each
/// visual row so line wraps never leave a trailing or leading separator dot.
class ProfileStatsWrap extends StatelessWidget {
  const ProfileStatsWrap({
    super.key,
    required this.entries,
    this.separatorText = ' · ',
    this.separatorStyle,
    this.runSpacing = 2,
  });

  final List<ProfileMetricEntry> entries;
  final String separatorText;
  final TextStyle? separatorStyle;
  final double runSpacing;

  static double measureTextWidth(
    BuildContext context,
    String text,
    TextStyle? style,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final sepWidth =
            measureTextWidth(context, separatorText, separatorStyle);
        final rows = <List<Widget>>[];
        var currentRow = <Widget>[];
        var currentWidth = 0.0;
        for (final entry in entries) {
          final itemWidth = entry.estimatedWidth;
          if (currentRow.isEmpty) {
            currentRow.add(entry.child);
            currentWidth = itemWidth;
            continue;
          }
          if (!maxWidth.isFinite ||
              currentWidth + sepWidth + itemWidth + 0.5 <= maxWidth) {
            currentRow.add(entry.child);
            currentWidth += sepWidth + itemWidth;
          } else {
            rows.add(currentRow);
            currentRow = <Widget>[entry.child];
            currentWidth = itemWidth;
          }
        }
        if (currentRow.isNotEmpty) rows.add(currentRow);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var r = 0; r < rows.length; r++) ...[
              if (r > 0) SizedBox(height: runSpacing),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  for (var i = 0; i < rows[r].length; i++) ...[
                    if (i > 0) Text(separatorText, style: separatorStyle),
                    if (rows[r].length == 1)
                      Flexible(child: rows[r][i])
                    else
                      rows[r][i],
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
