import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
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
    this.page,
    this.segmentHorizontalPadding = 12,
    this.compact = false,
  });

  final T value;
  final Map<T, String> segments;
  final ValueChanged<T>? onChanged;
  final double segmentHorizontalPadding;
  final Widget Function(T, Widget)? labelBuilder;
  final bool compact;

  /// Fractional index of the capsule during a tab transition.
  final ValueListenable<double?>? page;

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) return const SizedBox.shrink();
    final progress = page;
    if (progress == null) return _buildControl(context, null);
    return ValueListenableBuilder<double?>(
      valueListenable: progress,
      builder: (context, index, _) => _buildControl(context, index),
    );
  }

  Widget _buildControl(BuildContext context, double? index) {
    final entries = segments.entries.toList(growable: false);
    final selection = entries.indexWhere((entry) => entry.key == value);
    final livePage = index?.clamp(0.0, (entries.length - 1).toDouble());
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const capsule = BorderRadius.all(Radius.circular(appCapsuleRadius));
    final fraction = entries.length == 1
        ? .5
        : (livePage ?? selection) / (entries.length - 1);
    final position = fraction * 2 - 1;
    final indicator = FractionallySizedBox(
      widthFactor: 1 / entries.length,
      heightFactor: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: capsule,
          color: theme.brightness == Brightness.dark
              ? colors.surfaceContainerHighest
              : colors.surfaceContainerLowest,
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: capsule,
        color: colors.surfaceContainer,
        border: appIsAmoled(colors)
            ? Border.fromBorderSide(appSurfaceBorder(colors))
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.all(compact ? 2 : 3),
        child: IntrinsicWidth(
          child: Stack(
            children: [
              if (selection >= 0 || livePage != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: livePage != null
                        ? Align(
                            alignment: Alignment(
                              Directionality.of(context) == TextDirection.rtl
                                  ? -position
                                  : position,
                              0,
                            ),
                            child: indicator,
                          )
                        : AnimatedAlign(
                            alignment: AlignmentDirectional(position, 0),
                            duration: appReduceMotion(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: indicator,
                          ),
                  ),
                ),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < entries.length; i++)
                      _segment(
                          context,
                          theme,
                          entries[i],
                          capsule,
                          livePage == null
                              ? null
                              : (1.0 - (livePage - i).abs()).clamp(0.0, 1.0)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _segment(
    BuildContext context,
    ThemeData theme,
    MapEntry<T, String> entry,
    BorderRadius capsule,
    double? activation,
  ) =>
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
              constraints: BoxConstraints(minHeight: compact ? 30 : 38),
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 9 : segmentHorizontalPadding,
                vertical: compact ? 4 : 8,
              ),
              child: _label(theme, entry.key, entry.value, activation),
            ),
          ),
        ),
      );

  Widget _label(ThemeData theme, T key, String text, double? activation) {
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
        color: activation == null
            ? (selected ? colors.onSurface : colors.onSurfaceVariant)
            : Color.lerp(colors.onSurfaceVariant, colors.onSurface, activation),
        fontWeight: selected ? FontWeight.w600 : null,
      ),
    );
    return labelBuilder?.call(key, label) ?? label;
  }
}
