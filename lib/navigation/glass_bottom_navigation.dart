import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/app_pressable.dart';
import '../ui/bottom_safe_inset.dart';

/// Conservative cold-start adaptive quality policy for LiquidGlass surfaces.
///
/// Starts directly in runtime hysteresis at [GlassQuality.standard]
/// (lightweight 2D shader, zero active [GlassQuality.premium] surfaces on
/// cold start) to eliminate multi-pass frost/SDF raster stalls on simulators
/// and mid/low-end GPUs, while stepping up through frost-free premium on
/// capable 60 fps hardware and stepping down to [GlassQuality.minimal] under
/// sustained over-budget raster load.
const appGlassAdaptiveConfig = GlassAdaptiveScopeConfig(
  initialQuality: GlassQuality.standard,
  frostStep: true,
  allowStepUp: true,
);

// The adapter's 60 Hz tuning would let a 120 Hz Android device promote
// 9 ms frames to premium. Retain recovery from minimal to standard.
const _androidGlassAdaptiveConfig = GlassAdaptiveScopeConfig(
  initialQuality: GlassQuality.standard,
  maxQuality: GlassQuality.standard,
);

const _appGlassTheme = GlassThemeData(
  style: GlassStyle.ios27,
  light: GlassThemeVariant(
    settings: GlassThemeSettings(
      glassColor: Color(0x87F8F8F8),
      saturation: 1.6,
      blur: 0.6,
      blurWeight: 0.8,
      frost: 14,
      frostOpacity: 0.73,
      frostClamp: 0.4,
      frostWeight: 2.0,
      thickness: 24,
      refractiveIndex: 1.18,
      lensModel: GlassLensModel.paraxial,
      lightAngle: 1.5707963267948966,
      lightIntensity: 0.10,
      ambientStrength: 0,
      fresnelStrength: 0.16,
      chromaticAberration: 0,
      edgeAbsorption: 0.03,
      rimShade: 0.5,
      rimLight: 0.22,
      bodyShade: 0,
      specularSharpness: GlassSpecularSharpness.soft,
    ),
    quality: null,
    glowColors: GlassGlowColors.fallback,
  ),
  dark: GlassThemeVariant(
    settings: GlassThemeSettings(
      glassColor: Color(0x1FFFFFFF),
      saturation: 1.25,
      blur: 0.6,
      blurWeight: 2.5,
      frost: 14,
      frostOpacity: 0.85,
      frostClamp: -0.45,
      frostWeight: 0.5,
      thickness: 24,
      refractiveIndex: 1.18,
      lensModel: GlassLensModel.paraxial,
      lightAngle: -1.5707963267948966,
      lightIntensity: 0.06,
      ambientStrength: 0,
      fresnelStrength: 0.12,
      chromaticAberration: 0,
      edgeAbsorption: 0.03,
      rimShade: 0.45,
      rimShadeEnds: 0,
      rimLight: 0.18,
      bodyShade: 0.24,
      specularSharpness: GlassSpecularSharpness.soft,
    ),
    quality: null,
    glowColors: GlassGlowColors.fallback,
  ),
);

/// Wraps [child] in the app's adaptive LiquidGlass scope, softened iOS 27 theme,
/// Material [Theme.maybeBrightnessOf] bridge, and system accessibility flags.
Widget wrapWithAppLiquidGlass(Widget child) => LiquidGlassWidgets.wrap(
      adaptiveQuality: true,
      adaptiveConfig: defaultTargetPlatform == TargetPlatform.android
          ? _androidGlassAdaptiveConfig
          : appGlassAdaptiveConfig,
      respectSystemAccessibility: true,
      brightnessResolver: Theme.maybeBrightnessOf,
      theme: _appGlassTheme,
      child: child,
    );

/// Clean, solid icon-only bottom navigation bar.
class GlassBottomNavigation extends StatelessWidget {
  const GlassBottomNavigation({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.onLongPress = const {},
    this.onLongPressShortTap = const {},
  });

  static const _height = 50.0;
  // Bar height and a little room for feed controls.
  static const overlayClearance = _height;

  static double bottomInsetOf(
    BuildContext context, {
    double? barWidth,
    int tabCount = 5,
    bool useViewPadding = false,
    double? nativeCornerRadiusDp,
  }) =>
      resolveCircularBottomBarInset(
        MediaQuery.of(context),
        platform: Theme.of(context).platform,
        tabCount: tabCount,
        barHeight: _height,
        barWidth: barWidth,
        useViewPadding: useViewPadding,
        nativeCornerRadiusDp: nativeCornerRadiusDp,
      );

  static double effectiveHeightOf(
    BuildContext context, {
    double? barWidth,
    int tabCount = 5,
    bool useViewPadding = false,
    double? nativeCornerRadiusDp,
  }) =>
      _height +
      bottomInsetOf(
        context,
        barWidth: barWidth,
        tabCount: tabCount,
        useViewPadding: useViewPadding,
        nativeCornerRadiusDp: nativeCornerRadiusDp,
      );

  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  /// Destinations whose pointer activation requires a hold.
  final Map<int, VoidCallback> onLongPress;

  /// Optional hint callback when a long-press-only destination is short-tapped.
  final Map<int, VoidCallback> onLongPressShortTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = colors.onSurface.withValues(alpha: .56);
    final borderColor = colors.outlineVariant.withValues(alpha: .45);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(top: BorderSide(color: borderColor, width: .5)),
      ),
      child: SafeArea(
        top: false,
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) => ValueListenableBuilder<double?>(
            valueListenable: DisplayCornerRadius.listenable,
            builder: (context, cornerRadiusDp, child) {
              final bottomInset = bottomInsetOf(
                context,
                barWidth:
                    constraints.hasBoundedWidth ? constraints.maxWidth : null,
                tabCount: destinations.length,
                nativeCornerRadiusDp: cornerRadiusDp,
              );
              return Padding(
                padding: EdgeInsets.only(bottom: bottomInset),
                child: child,
              );
            },
            child: SizedBox(
              height: _height,
              child: Row(
                children: [
                  for (var i = 0; i < destinations.length; i++)
                    Expanded(
                      child: _PlainNavButton(
                        destination: destinations[i],
                        selected: i == selectedIndex,
                        activeColor: colors.primary,
                        inactiveColor: muted,
                        onTap: onLongPress.containsKey(i)
                            ? onLongPressShortTap[i]
                            : () => onDestinationSelected(i),
                        onLongPress: onLongPress[i],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlainNavButton extends StatelessWidget {
  const _PlainNavButton({
    required this.destination,
    required this.selected,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
    required this.onLongPress,
  });

  final NavigationDestination destination;
  final bool selected;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final icon = selected
        ? (destination.selectedIcon ?? destination.icon)
        : destination.icon;
    final centeredIcon = Center(
      child: IconTheme(
        data: IconThemeData(
          size: 26,
          color: selected ? activeColor : inactiveColor,
        ),
        child: icon,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      onTap: onTap ?? onLongPress,
      child: Tooltip(
        message: destination.label,
        triggerMode: onLongPress != null ? TooltipTriggerMode.manual : null,
        child: AppPressable(
            onPressed: onTap,
            onLongPress: onLongPress,
            enableFeedback: false,
            child: SizedBox.expand(child: centeredIcon)),
      ),
    );
  }
}
