import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import 'app_glass.dart';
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
    this.haptic = true,
    this.destructive = false,
    this.showBorder = true,
    this.compact = false,
    this.frosted = false,
  });

  final Widget label;
  final VoidCallback? onPressed;
  final bool? selected;
  final IconData? icon;
  final bool showBorder, compact, frosted;
  final bool prominent, haptic, destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = onPressed != null;
    final foreground = !active
        ? colors.onSurface.withValues(alpha: .38)
        : destructive
            ? colors.error
            : prominent
                ? colors.onPrimary
                : selected == true
                    ? colors.onPrimaryContainer
                    : colors.onSurfaceVariant;
    final background = !active
        ? colors.surfaceContainerLow
        : destructive
            ? colors.errorContainer.withValues(
                alpha: theme.brightness == Brightness.dark ? .45 : .75)
            : prominent
                ? colors.primary
                : selected == true
                    ? colors.primaryContainer
                    : colors.surfaceContainerHigh;
    const radius = BorderRadius.all(Radius.circular(appCapsuleRadius));
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: compact ? 32 : 44, minWidth: 44),
      child: Padding(
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 11, vertical: 5)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
    );
    final pill = frosted &&
            selected != true &&
            !prominent &&
            !destructive &&
            active
        ? AppGlassPillSurface(
            borderRadius: radius,
            tintColor: background,
            borderSide:
                BorderSide(color: appSurfaceBorder(colors).color, width: .5),
            elevation: theme.brightness == Brightness.dark ? 1.5 : 2,
            child: content)
        : DecoratedBox(
            decoration: BoxDecoration(color: background, borderRadius: radius),
            child: content);
    return Semantics(
      button: true,
      enabled: active,
      selected: selected,
      child: AppPressable(
        borderRadius: radius,
        haptic: haptic && !destructive && selected == null,
        enableFeedback: haptic && !destructive && selected == null,
        onPressed: onPressed == null
            ? null
            : () {
                if (haptic && !destructive && selected != null)
                  unawaited(AppHaptics.selection(context));
                onPressed!();
              },
        child: compact
            ? ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 38, minWidth: 44),
                child: Center(widthFactor: 1, heightFactor: 1, child: pill),
              )
            : pill,
      ),
    );
  }
}

class AppFloatingPill extends StatelessWidget {
  const AppFloatingPill({
    super.key,
    this.label,
    this.trailingLabel,
    this.dismissHaptic = true,
    this.icon,
    required this.onPressed,
    this.buttonKey,
    this.onDismiss,
    this.dismissKey,
    this.dismissTooltip,
  });
  final String? label, trailingLabel;
  final bool dismissHaptic;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Key? buttonKey;
  final VoidCallback? onDismiss;
  final Key? dismissKey;
  final String? dismissTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final amoled = appIsAmoled(colors);
    const radius = BorderRadius.all(Radius.circular(appCapsuleRadius));
    final hasDismiss = onDismiss != null;
    final actionButton = AppPressable(
      key: buttonKey,
      borderRadius: hasDismiss
          ? const BorderRadius.horizontal(
              left: Radius.circular(appCapsuleRadius),
              right: Radius.circular(4),
            )
          : radius,
      onPressed: onPressed,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40, minWidth: 40),
        child: Padding(
          padding: hasDismiss
              ? const EdgeInsetsDirectional.fromSTEB(14, 8, 6, 8)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: DefaultTextStyle.merge(
            style: theme.textTheme.labelLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w500,
            ),
            child: IconTheme.merge(
              data: IconThemeData(color: colors.onSurface, size: 16),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[
                  Icon(icon, size: 16),
                  if (label != null) const SizedBox(width: 6),
                ],
                if (label != null)
                  Flexible(
                      child: SafeEmojiText(label!,
                          maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (trailingLabel != null) ...[
                  const SizedBox(width: 6),
                  SafeEmojiText(trailingLabel!,
                      style: TextStyle(
                          color: colors.primary, fontWeight: FontWeight.w600))
                ],
              ]),
            ),
          ),
        ),
      ),
    );
    return AppGlassPillSurface(
      elevation: dark ? 1.5 : 2.5,
      tintColor: colors.surfaceContainerLow,
      borderRadius: radius,
      borderSide: BorderSide(
          color: amoled
              ? colors.outlineVariant
              : colors.outlineVariant.withValues(alpha: dark ? .45 : .60),
          width: appDividerThickness),
      child: !hasDismiss
          ? actionButton
          : Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: actionButton),
              AppPressable(
                key: dismissKey,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(4),
                  right: Radius.circular(appCapsuleRadius),
                ),
                onPressed: () {
                  if (dismissHaptic) unawaited(AppHaptics.selection(context));
                  onDismiss!();
                },
                child: Tooltip(
                  message: dismissTooltip ??
                      MaterialLocalizations.of(context).closeButtonTooltip,
                  child: ConstrainedBox(
                    constraints:
                        const BoxConstraints(minHeight: 40, minWidth: 40),
                    child: Padding(
                      padding:
                          const EdgeInsetsDirectional.fromSTEB(6, 8, 12, 8),
                      child: Icon(Icons.close_rounded,
                          size: 16, color: colors.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
            ]),
    );
  }
}
