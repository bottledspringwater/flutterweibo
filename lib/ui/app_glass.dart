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
  final adaptive = GlassAdaptiveScopeData.maybeOf(context)?.effectiveQuality;
  if (adaptive == GlassQuality.minimal) {
    return GlassQuality.minimal;
  }
  return defaultTargetPlatform == TargetPlatform.android
      ? GlassQuality.standard
      : adaptive;
}

/// Restrained LiquidGlass surface settings with softened specular and Fresnel
/// rim highlights so floating pills stay understated on dark and AMOLED themes.
LiquidGlassSettings appLiquidGlassSettings(
  BuildContext context, {
  required Color glassColor,
  double blur = 8,
  double thickness = 8,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return LiquidGlassSettings(
    glassColor: glassColor,
    blur: blur,
    thickness: thickness,
    chromaticAberration: 0,
    lightIntensity: dark ? 0.08 : 0.14,
    fresnelStrength: dark ? 0.14 : 0.20,
    rimLight: dark ? 0.16 : 0.22,
    glowIntensity: dark ? 0.12 : 0.18,
    specularSharpness: GlassSpecularSharpness.soft,
  );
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
    final sigma = defaultTargetPlatform == TargetPlatform.android ? 12.0 : 18.0;
    // Edge-to-edge translucent bar without a 4-sided 3D glass refraction bezel
    // (GlassContainer in premium mode on iOS draws a visible rectangular rim
    // along the top/left/right screen edges).
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surface.withValues(alpha: .80),
            border: Border(
              bottom: BorderSide(
                color: colors.outlineVariant.withValues(alpha: .26),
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
