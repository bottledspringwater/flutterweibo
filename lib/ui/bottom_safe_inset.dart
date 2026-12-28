import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueListenable, ValueNotifier, visibleForTesting;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart';

/// Queries native rounded-corner metrics and resolves physical corner radii.
abstract final class DisplayCornerRadius {
  static const _channel = MethodChannel('weibo/device_info');
  static final _nativeDp = ValueNotifier<double?>(null);

  static ValueListenable<double?> get listenable => _nativeDp;
  static double? get currentNativeDp => _nativeDp.value;

  static Future<double?> load() async {
    try {
      final raw = await _channel.invokeMethod<num>('displayCornerRadiusDp');
      final value = raw?.toDouble();
      if (value != null && value.isFinite && value > 0) {
        _nativeDp.value = value;
      }
    } catch (_) {
      // Unavailable in tests, older Android API levels, or non-mobile targets.
    }
    return _nativeDp.value;
  }

  @visibleForTesting
  static void setForTest(double? radiusDp) {
    _nativeDp.value = radiusDp;
  }

  /// Resolves the physical display bottom corner radius in logical pixels.
  static double resolve({
    required Size screenSize,
    required double systemBottom,
    required TargetPlatform platform,
    double? overrideDp,
  }) {
    if (overrideDp != null && overrideDp.isFinite && overrideDp > 0) {
      return overrideDp;
    }
    if (systemBottom <= 0) return 0;

    if (platform == TargetPlatform.iOS) {
      final shortest = math.min(screenSize.width, screenSize.height);
      final longest = math.max(screenSize.width, screenSize.height);
      if (shortest >= 600) {
        return systemBottom >= 18 ? 18.0 : 0.0;
      }
      if (shortest >= 436) return 62.0;
      if (shortest >= 420 && longest >= 900) return 55.0;
      if (shortest >= 400 && longest >= 868) return 62.0;
      if (shortest >= 392) return 55.0;
      if (shortest >= 385) return 47.33;
      if (shortest >= 360) return 44.0;
      return 55.0;
    }

    if (platform == TargetPlatform.android) {
      return 36.0;
    }
    return 0.0;
  }
}

/// Computes the contracted bottom inset for an edge-to-edge bottom icon bar.
///
/// The bottom inset satisfies both:
/// 1. Outermost tab icon stays at least [circularMargin] inside the screen's
///    circular bottom corner arc of radius [displayCornerRadius].
/// 2. Bottom icons keep clear vertical separation above the gesture/home pill.
///
/// Android 3-button / 2-button bars ([systemBottom] >= 32dp) keep the full
/// system inset so system navigation buttons are never occluded.
double computeCircularBottomBarInset({
  required double systemBottom,
  required double barWidth,
  required int tabCount,
  required double barHeight,
  required double displayCornerRadius,
  required TargetPlatform platform,
  double horizontalSafeInset = 0.0,
  double iconRadius = 13.0,
  double circularMargin = 11.0,
  double indicatorGap = 9.0,
}) {
  if (systemBottom <= 0) return 0.0;
  if (platform == TargetPlatform.android && systemBottom >= 32.0) {
    return systemBottom;
  }
  if (barWidth <= 0 || tabCount <= 0) return systemBottom;

  final rSafe = iconRadius + circularMargin;
  final xc = horizontalSafeInset + (barWidth / tabCount) * 0.5;
  final r = displayCornerRadius;

  var neededCorner = 0.0;
  if (r > 0 && xc < r) {
    final innerR = r - rSafe;
    final dx = r - xc;
    if (innerR <= 0 || dx >= innerR) {
      return systemBottom;
    }
    final ycCorner = r - math.sqrt(innerR * innerR - dx * dx);
    neededCorner = ycCorner - barHeight * 0.5;
  }

  final pillTop = math.min(13.0, systemBottom * 0.55);
  final ycIndicator = pillTop + iconRadius + indicatorGap;
  final neededIndicator = ycIndicator - barHeight * 0.5;

  final needed = math.max(neededCorner, neededIndicator);
  return needed.clamp(0.0, systemBottom).toDouble();
}

/// Computes the contracted bottom margin for a corner-aligned floating pill.
double computeCircularCornerPillBottomMargin({
  required double systemBottom,
  required double displayCornerRadius,
  required TargetPlatform platform,
  double horizontalMargin = 16.0,
  double pillCornerRadius = 24.0,
  double circularMargin = 10.0,
  double minMargin = 10.0,
}) {
  if (systemBottom <= 0) return minMargin;
  if (platform == TargetPlatform.android && systemBottom >= 32.0) {
    return math.max(minMargin, systemBottom);
  }

  final xc = horizontalMargin + pillCornerRadius;
  final rSafe = pillCornerRadius + circularMargin;
  final r = displayCornerRadius;

  var neededCorner = minMargin;
  if (r > 0 && xc < r) {
    final innerR = r - rSafe;
    final dx = r - xc;
    if (innerR <= 0 || dx >= innerR) {
      return math.max(minMargin, systemBottom);
    }
    final ycCorner = r - math.sqrt(innerR * innerR - dx * dx);
    neededCorner = ycCorner - pillCornerRadius;
  }

  return neededCorner
      .clamp(minMargin, math.max(minMargin, systemBottom))
      .toDouble();
}

/// Resolves [computeCircularBottomBarInset] from [MediaQueryData].
double resolveCircularBottomBarInset(
  MediaQueryData media, {
  required TargetPlatform platform,
  required int tabCount,
  required double barHeight,
  double? barWidth,
  bool useViewPadding = false,
  double? nativeCornerRadiusDp,
}) {
  final systemBottom =
      useViewPadding ? media.viewPadding.bottom : media.padding.bottom;
  final cornerRadius = DisplayCornerRadius.resolve(
    screenSize: media.size,
    systemBottom: systemBottom,
    platform: platform,
    overrideDp: nativeCornerRadiusDp ?? DisplayCornerRadius.currentNativeDp,
  );
  final insetLeft =
      useViewPadding ? media.viewPadding.left : media.padding.left;
  final insetRight =
      useViewPadding ? media.viewPadding.right : media.padding.right;
  final horizontalSafeInset = math.min(insetLeft, insetRight);
  final resolvedWidth = (barWidth != null && barWidth.isFinite && barWidth > 0)
      ? barWidth
      : math.max(0.0, media.size.width - insetLeft - insetRight);
  return computeCircularBottomBarInset(
    systemBottom: systemBottom,
    barWidth: resolvedWidth,
    tabCount: tabCount,
    barHeight: barHeight,
    displayCornerRadius: cornerRadius,
    platform: platform,
    horizontalSafeInset: horizontalSafeInset,
  );
}

/// Resolves [EdgeInsets] for corner-aligned floating pills from [MediaQueryData].
EdgeInsets resolveCircularCornerPillPadding(
  MediaQueryData media, {
  required TargetPlatform platform,
  double horizontalMargin = 16.0,
  double pillCornerRadius = 24.0,
  double circularMargin = 10.0,
  double minBottomMargin = 10.0,
  double? nativeCornerRadiusDp,
}) {
  final systemBottom = media.padding.bottom;
  final cornerRadius = DisplayCornerRadius.resolve(
    screenSize: media.size,
    systemBottom: systemBottom,
    platform: platform,
    overrideDp: nativeCornerRadiusDp ?? DisplayCornerRadius.currentNativeDp,
  );
  final bottomMargin = computeCircularCornerPillBottomMargin(
    systemBottom: systemBottom,
    displayCornerRadius: cornerRadius,
    platform: platform,
    horizontalMargin: horizontalMargin,
    pillCornerRadius: pillCornerRadius,
    circularMargin: circularMargin,
    minMargin: minBottomMargin,
  );
  return EdgeInsets.fromLTRB(
    math.max(horizontalMargin, media.padding.left),
    0,
    math.max(horizontalMargin, media.padding.right),
    bottomMargin,
  );
}
