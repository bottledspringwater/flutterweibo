import 'dart:ui' show ImageFilter, TileMode;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../navigation/home_top_bar_glass_settings.dart';
import 'app_theme_data.dart' show appReduceMotion, appIsAmoled;

bool appGlassReduceMotion(BuildContext context) =>
    appReduceMotion(context) || GlassAccessibilityData.of(context).reduceMotion;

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
  const AppGlassBar({
    super.key,
    required this.child,
    this.showBottomDivider = true,
  });

  final Widget child;
  final bool showBottomDivider;

  @override
  Widget build(BuildContext context) => _glassSurface((context, active) {
        final colors = Theme.of(context).colorScheme;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final dividerAlpha = appIsAmoled(colors) ? .56 : (dark ? .36 : .42);
        final surface = colors.surface;
        if (!active) {
          return ColoredBox(color: surface, child: child);
        }
        final sigma =
            defaultTargetPlatform == TargetPlatform.android ? 12.0 : 18.0;
        // Edge-to-edge translucent bar without a 4-sided 3D glass refraction bezel
        // (GlassContainer in premium mode on iOS draws a visible rectangular rim
        // along the top/left/right screen edges).
        return ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color:
                    surface.withValues(alpha: appIsAmoled(colors) ? .86 : .82),
                border: showBottomDivider
                    ? Border(
                        bottom: BorderSide(
                          color: colors.outlineVariant
                              .withValues(alpha: dividerAlpha),
                          width: 0.5,
                        ),
                      )
                    : null,
              ),
              child: child,
            ),
          ),
        );
      });
}

Widget _glassSurface(Widget Function(BuildContext, bool) build,
    {bool listenToSetting = true}) {
  Widget surface(BuildContext context, bool enabled) => build(
      context, enabled && appGlassQuality(context) != GlassQuality.minimal);
  if (!listenToSetting)
    return Builder(builder: (context) => surface(context, true));
  return ValueListenableBuilder<bool>(
      valueListenable: HomeTopBarGlassSettings.enabled,
      builder: (context, enabled, _) => surface(context, enabled));
}

BackdropFilter _blur(Widget child, {double iosSigma = 16.0}) {
  final sigma =
      defaultTargetPlatform == TargetPlatform.android ? 10.0 : iosSigma;
  return BackdropFilter(
      filter: ImageFilter.blur(
          sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
      child: child);
}

class AppGlassBottomBar extends StatelessWidget {
  const AppGlassBottomBar(
      {super.key,
      required this.child,
      this.surfaceColor,
      this.borderColor,
      this.listenToSetting = true});
  final Widget child;
  final Color? surfaceColor, borderColor;
  final bool listenToSetting;

  @override
  Widget build(BuildContext context) => _glassSurface((context, active) {
        final colors = Theme.of(context).colorScheme;
        final base = surfaceColor ?? colors.surface;
        final border =
            borderColor ?? colors.outlineVariant.withValues(alpha: .45);
        final bar = DecoratedBox(
            decoration: BoxDecoration(
                color: active
                    ? base.withValues(alpha: appIsAmoled(colors) ? .86 : .82)
                    : base,
                border: Border(top: BorderSide(color: border, width: .5))),
            child: child);
        return active ? ClipRect(child: _blur(bar, iosSigma: 18)) : bar;
      }, listenToSetting: listenToSetting);
}

class AppGlassPillSurface extends StatelessWidget {
  const AppGlassPillSurface(
      {super.key,
      required this.child,
      required this.borderRadius,
      this.tintColor,
      this.borderSide,
      this.elevation = 0});
  final Widget child;
  final BorderRadius borderRadius;
  final Color? tintColor;
  final BorderSide? borderSide;
  final double elevation;

  @override
  Widget build(BuildContext context) => _glassSurface((context, active) {
        final colors = Theme.of(context).colorScheme;
        final tint = tintColor ?? colors.surfaceContainerLow;
        final shadow = colors.shadow.withValues(
            alpha: colors.brightness == Brightness.dark ? .28 : .22);
        final shape = RoundedRectangleBorder(
            borderRadius: borderRadius, side: borderSide ?? BorderSide.none);
        if (!active)
          return Material(
              elevation: elevation,
              shadowColor: shadow,
              surfaceTintColor: Colors.transparent,
              color: tint,
              shape: shape,
              child: child);
        return DecoratedBox(
            decoration: BoxDecoration(
                borderRadius: borderRadius,
                boxShadow: elevation > 0
                    ? [
                        BoxShadow(
                            color: shadow,
                            blurRadius: elevation * 3,
                            offset: Offset(0, elevation))
                      ]
                    : null),
            child: ClipRRect(
                borderRadius: borderRadius,
                child: _blur(Material(
                    type: MaterialType.transparency,
                    shape: shape,
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: tint.withValues(
                                alpha: appIsAmoled(colors) ? .88 : .84),
                            borderRadius: borderRadius),
                        child: child)))));
      });
}

class AppDarkGlassSurface extends StatelessWidget {
  const AppDarkGlassSurface(
      {super.key,
      required this.child,
      this.borderRadius,
      this.circular = false,
      this.alpha = .64,
      this.fallbackAlpha = .78,
      this.borderColor,
      this.borderWidth = .8,
      this.boxShadow});
  final Widget child;
  final BorderRadius? borderRadius;
  final bool circular;
  final double alpha, fallbackAlpha, borderWidth;
  final Color? borderColor;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) => _glassSurface((context, active) {
        final shape = circular ? BoxShape.circle : BoxShape.rectangle;
        final radius = circular ? null : borderRadius;
        final body = DecoratedBox(
            decoration: BoxDecoration(
                shape: shape,
                borderRadius: radius,
                boxShadow: active ? null : boxShadow,
                color: active
                    ? const Color(0xFF101218).withValues(alpha: alpha)
                    : Colors.black.withValues(alpha: fallbackAlpha),
                border: Border.all(
                    color: borderColor ?? Colors.white.withValues(alpha: .22),
                    width: borderWidth)),
            child: child);
        if (!active) return body;
        final blurred = _blur(body);
        return DecoratedBox(
            decoration: BoxDecoration(
                shape: shape, borderRadius: radius, boxShadow: boxShadow),
            child: circular
                ? ClipOval(child: blurred)
                : ClipRRect(
                    borderRadius: radius ?? BorderRadius.zero, child: blurred));
      });
}
