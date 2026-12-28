import 'package:material_ui/material_ui.dart';

import 'app_theme_data.dart';

class AppBadge extends StatelessWidget {
  const AppBadge(
      {super.key,
      required this.label,
      this.pill = false,
      this.backgroundColor,
      this.foregroundColor,
      this.border});

  final String label;
  final bool pill;
  final Color? backgroundColor, foregroundColor;
  final BoxBorder? border;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor ?? colors.secondaryContainer,
        border: border,
        borderRadius:
            BorderRadius.circular(pill ? appCapsuleRadius : appBadgeRadius),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: pill ? 8 : 6, vertical: 2),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
                color: foregroundColor ?? colors.onSecondaryContainer,
                fontWeight: pill ? FontWeight.w600 : null)),
      ),
    );
  }
}

/// Unified unread badge supporting red dots, tabular 99+ counts, and muted gray rows.
class AppUnreadBadge extends StatelessWidget {
  const AppUnreadBadge({
    super.key,
    this.count,
    this.isLabelVisible = true,
    this.muted = false,
    this.badgeKey,
    this.child,
  });

  final int? count;
  final bool isLabelVisible;
  final bool muted;
  final Key? badgeKey;
  final Widget? child;

  static const _tabularStyle = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = count == null
        ? null
        : Text(
            count! > 99 ? '99+' : '$count',
            style: _tabularStyle,
          );
    if (child == null && !isLabelVisible) {
      return const SizedBox.shrink();
    }
    return Badge(
      key: badgeKey,
      isLabelVisible: isLabelVisible,
      backgroundColor: muted ? colors.surfaceContainerHighest : null,
      textColor: muted ? colors.onSurfaceVariant : null,
      label: label,
      child: child,
    );
  }
}
