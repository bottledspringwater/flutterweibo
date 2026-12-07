import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_haptics.dart';
import 'app_pressable.dart';
import 'app_theme_data.dart';

class AppSegmentedControl<T> extends StatelessWidget {
  const AppSegmentedControl({
    super.key,
    required this.value,
    required this.segments,
    required this.onChanged,
    this.labelBuilder,
    this.segmentHorizontalPadding = 12,
    this.compact = false,
  });

  final T value;
  final Map<T, String> segments;
  final ValueChanged<T>? onChanged;
  final double segmentHorizontalPadding;
  final Widget Function(T, Widget)? labelBuilder;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) return const SizedBox.shrink();
    final selection = segments.keys.toList().indexOf(value);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const capsule = BorderRadius.all(Radius.circular(appCapsuleRadius));
    final position =
        segments.length == 1 ? 0.0 : -1 + 2 * selection / (segments.length - 1);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: capsule,
        color: colors.surfaceContainerHigh,
      ),
      child: Padding(
        padding: EdgeInsets.all(compact ? 2 : 3),
        child: IntrinsicWidth(
          child: Stack(
            children: [
              if (selection >= 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedAlign(
                      alignment: AlignmentDirectional(position, 0),
                      duration: MediaQuery.disableAnimationsOf(context) ||
                              MediaQuery.accessibleNavigationOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: FractionallySizedBox(
                        widthFactor: 1 / segments.length,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: capsule,
                            color: colors.surfaceContainerLowest,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in segments.entries)
                      Expanded(
                        key: ValueKey(entry.key),
                        child: Semantics(
                          selected: entry.key == value,
                          child: AppPressable(
                            borderRadius: capsule,
                            onPressed: onChanged == null
                                ? null
                                : () {
                                    if (entry.key == value) return;
                                    unawaited(AppHaptics.selection(context));
                                    onChanged!(entry.key);
                                  },
                            child: Container(
                              alignment: Alignment.center,
                              constraints:
                                  BoxConstraints(minHeight: compact ? 30 : 38),
                              padding: EdgeInsets.symmetric(
                                  horizontal: compact
                                      ? 9
                                      : segmentHorizontalPadding,
                                  vertical: compact ? 4 : 8),
                              child: _label(theme, entry.key, entry.value),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(ThemeData theme, T key, String text) {
    final selected = key == value;
    final colors = theme.colorScheme;
    final base =
        compact ? theme.textTheme.labelMedium : theme.textTheme.labelLarge;
    final label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: base?.copyWith(
        color: selected ? colors.onSurface : colors.onSurfaceVariant,
        fontWeight: selected ? FontWeight.w600 : null,
      ),
    );
    return labelBuilder?.call(key, label) ?? label;
  }
}
