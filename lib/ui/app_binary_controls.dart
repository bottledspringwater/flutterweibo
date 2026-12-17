import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_haptics.dart';
import 'app_pressable.dart';
import 'app_theme_data.dart';

/// Compact single-tap cycle toggle for high-frequency, mutually obvious options
/// such as comment sort order (`按热度` ↔ `按时间`).
class AppCycleToggle<T> extends StatelessWidget {
  const AppCycleToggle({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.icon = Icons.swap_vert_rounded,
    this.compact = true,
    this.tooltip,
  }) : assert(options.length >= 2);

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;
  final IconData icon;
  final bool compact;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foundIndex = options.indexWhere((entry) => entry.$1 == value);
    final currentIndex = foundIndex >= 0 ? foundIndex : 0;
    final nextIndex = (currentIndex + 1) % options.length;
    final currentValue = options[currentIndex].$1;
    final currentLabel = options[currentIndex].$2;
    final nextValue = options[nextIndex].$1;
    final nextLabel = options[nextIndex].$2;
    final active = onChanged != null;
    final reducedMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final foreground =
        active ? colors.onSurface : colors.onSurface.withValues(alpha: 0.38);
    final iconColor = active
        ? colors.onSurfaceVariant
        : colors.onSurface.withValues(alpha: 0.38);
    const capsule = BorderRadius.all(Radius.circular(appCapsuleRadius));

    final control = Semantics(
      button: true,
      enabled: active,
      onTapHint: active ? nextLabel : null,
      child: AppPressable(
        borderRadius: capsule,
        haptic: false,
        enableFeedback: false,
        onPressed: !active
            ? null
            : () {
                unawaited(AppHaptics.selection(context));
                onChanged!(nextValue);
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 10,
              vertical: compact ? 4 : 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedRotation(
                  turns: currentIndex.isOdd ? 0.5 : 0.0,
                  duration: reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    icon,
                    size: compact ? 15 : 17,
                    color: iconColor,
                  ),
                ),
                SizedBox(width: compact ? 3 : 4),
                AnimatedSwitcher(
                  duration: reducedMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: Text(
                    currentLabel,
                    key: ValueKey<T>(currentValue),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: (compact
                            ? theme.textTheme.labelMedium
                            : theme.textTheme.labelLarge)
                        ?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return control;
    return Tooltip(message: tooltip!, child: control);
  }
}

/// Option descriptor used by [showAppChoiceMenu] and [AppChoiceMenuButton].
class AppChoiceOption<T> {
  const AppChoiceOption({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// Opens a lightweight anchored popover menu next to [anchorContext] for
/// low-frequency discrete choices with a selected checkmark.
Future<T?> showAppChoiceMenu<T>(
  BuildContext anchorContext, {
  required T value,
  required List<AppChoiceOption<T>> options,
  bool alignEnd = false,
  double minWidth = 148,
  double maxWidth = 320,
}) async {
  final box = anchorContext.findRenderObject() as RenderBox?;
  final overlay =
      Overlay.of(anchorContext).context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null) return null;

  final Rect rect;
  if (alignEnd) {
    final isRtl = Directionality.of(anchorContext) == TextDirection.rtl;
    final anchor = box.localToGlobal(
      Offset(isRtl ? 0 : box.size.width, box.size.height + 4),
      ancestor: overlay,
    );
    rect = Rect.fromLTWH(anchor.dx, anchor.dy, 0, 0);
  } else {
    final topLeft = box.localToGlobal(
      Offset(0, box.size.height + 4),
      ancestor: overlay,
    );
    final bottomRight = box.localToGlobal(
      Offset(box.size.width, box.size.height + 4),
      ancestor: overlay,
    );
    rect = Rect.fromPoints(topLeft, bottomRight);
  }

  final theme = Theme.of(anchorContext);
  final colors = theme.colorScheme;
  final position = RelativeRect.fromRect(rect, Offset.zero & overlay.size);

  final picked = await showMenu<T>(
    context: anchorContext,
    position: position,
    constraints: BoxConstraints(minWidth: minWidth, maxWidth: maxWidth),
    items: [
      for (final option in options)
        PopupMenuItem<T>(
          value: option.value,
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              if (option.icon != null) ...[
                Icon(
                  option.icon,
                  size: 18,
                  color: option.value == value
                      ? colors.primary
                      : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  option.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: option.value == value
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: option.value == value
                        ? colors.primary
                        : colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 18,
                child: option.value == value
                    ? Icon(Icons.check_rounded, size: 18, color: colors.primary)
                    : null,
              ),
            ],
          ),
        ),
    ],
  );

  if (picked != null && picked != value && anchorContext.mounted) {
    unawaited(AppHaptics.selection(anchorContext));
  }
  return picked;
}

/// Compact dropdown pill that opens [showAppChoiceMenu] anchored to itself.
class AppChoiceMenuButton<T> extends StatelessWidget {
  const AppChoiceMenuButton({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.displayLabel,
    this.highlighted = false,
    this.compact = true,
    this.ghost = false,
    this.maxWidth,
    this.tooltip,
  });

  final T value;
  final List<AppChoiceOption<T>> options;
  final ValueChanged<T>? onChanged;
  final String? displayLabel;
  final bool highlighted;
  final bool compact;
  final bool ghost;
  final double? maxWidth;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = onChanged != null;
    final match = options.where((option) => option.value == value);
    final resolvedLabel =
        displayLabel ?? (match.isNotEmpty ? match.first.label : '');
    final background = ghost
        ? Colors.transparent
        : !active
            ? colors.surfaceContainerLow
            : highlighted
                ? colors.primary.withValues(alpha: 0.14)
                : colors.surfaceContainerHigh;
    final foreground = !active
        ? colors.onSurface.withValues(alpha: 0.38)
        : highlighted
            ? colors.primary
            : colors.onSurface;
    final chevronColor = !active
        ? colors.onSurface.withValues(alpha: 0.38)
        : highlighted
            ? colors.primary
            : colors.onSurfaceVariant;
    const capsule = BorderRadius.all(Radius.circular(appCapsuleRadius));

    Widget button = Builder(
      builder: (btnContext) => Semantics(
        button: true,
        enabled: active,
        child: AppPressable(
          borderRadius: capsule,
          haptic: false,
          enableFeedback: false,
          onPressed: !active
              ? null
              : () async {
                  final picked = await showAppChoiceMenu<T>(
                    btnContext,
                    value: value,
                    options: options,
                  );
                  if (picked != null && picked != value) {
                    onChanged!(picked);
                  }
                },
          child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Container(
                    height: compact ? 32 : 36,
                    padding: EdgeInsetsDirectional.fromSTEB(
                      compact ? 10 : 12,
                      0,
                      compact ? 6 : 8,
                      0,
                    ),
                    decoration: BoxDecoration(
                      color: background,
                      borderRadius: capsule,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            resolvedLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: (compact
                                    ? theme.textTheme.labelMedium
                                    : theme.textTheme.labelLarge)
                                ?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: foreground,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.arrow_drop_down_rounded,
                          size: 18,
                          color: chevronColor,
                        ),
                      ],
                    ),
                  ))),
        ),
      ),
    );

    if (maxWidth != null) {
      button = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth!),
        child: button,
      );
    }
    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}
