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
