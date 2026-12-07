import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

bool appGlassReduceMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.accessibleNavigationOf(context) ||
    GlassAccessibilityData.of(context).reduceMotion;

GlassQuality? appGlassQuality(BuildContext context) {
  if (GlassAccessibilityData.of(context).reduceTransparency ||
      appGlassReduceMotion(context)) {
    return GlassQuality.minimal;
  }
  return defaultTargetPlatform == TargetPlatform.android ||
          GlassAdaptiveScopeData.maybeOf(context) == null
      ? GlassQuality.standard
      : null;
}

class AppGlassBar extends StatelessWidget {
  const AppGlassBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final surface = colors.surface;
    final quality = appGlassQuality(context);
    if (quality == GlassQuality.minimal) {
      return ColoredBox(color: surface, child: child);
    }
    // Edge-to-edge translucent bar without a 4-sided 3D glass refraction bezel
    // (GlassContainer in premium mode on iOS draws a visible rectangular rim
    // along the top/left/right screen edges).
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surface.withValues(alpha: .80),
            border: Border(
              bottom: BorderSide(
                color: colors.outlineVariant.withValues(alpha: .35),
                width: 0.5,
              ),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
