import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_haptics.dart';
import 'app_pressable.dart';
import 'app_theme_data.dart';

class AppPillButton extends StatelessWidget {
  const AppPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.selected,
    this.icon,
    this.prominent = false,
  });

  final Widget label;
  final VoidCallback? onPressed;
  final bool? selected;
  final IconData? icon;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = onPressed != null;
    final foreground = !active
        ? colors.onSurface.withValues(alpha: .38)
        : prominent
            ? colors.onPrimary
            : selected == true
                ? colors.onPrimaryContainer
                : colors.onSurfaceVariant;
    final background = !active
        ? colors.surfaceContainerLow
        : prominent
            ? colors.primary
            : selected == true
                ? colors.primaryContainer
                : colors.surfaceContainerHigh;
    const radius = BorderRadius.all(Radius.circular(appCapsuleRadius));
    return Semantics(
      button: true,
      enabled: active,
      selected: selected,
      child: AppPressable(
        borderRadius: radius,
        haptic: selected == null,
        enableFeedback: selected == null,
        onPressed: onPressed == null
            ? null
            : () {
                if (selected != null) unawaited(AppHaptics.selection(context));
                onPressed!();
              },
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: radius,
            border: colors.surface == Colors.black && !prominent
                ? Border.all(
                    color: colors.outlineVariant, width: appDividerThickness)
                : null,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: foreground),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: DefaultTextStyle(
                    style: theme.textTheme.labelLarge!.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                    child: label,
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
