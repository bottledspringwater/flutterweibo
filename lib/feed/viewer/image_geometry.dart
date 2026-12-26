import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

@visibleForTesting
double imageFitWidthScale(Size imageSize, Size viewport) {
  if (imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0) {
    return 1;
  }
  final fitted = applyBoxFit(BoxFit.contain, imageSize, viewport).destination;
  if (fitted.width <= 0) return 1;
  return math.max(1.0, viewport.width / fitted.width);
}

@visibleForTesting
bool isUltraTallImage(Size imageSize, Size viewport) {
  if (imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0) {
    return false;
  }
  return (imageSize.height / imageSize.width) >= 2.5 &&
      imageFitWidthScale(imageSize, viewport) >= 1.2;
}

@visibleForTesting
double imageMaxScale(Size? imageSize, Size viewport) {
  if (imageSize == null) return 4;
  final fitWidth = imageFitWidthScale(imageSize, viewport);
  return math.max(4.0, math.min(200.0, fitWidth * 2.5));
}

@visibleForTesting
Matrix4 buildFitWidthTopTransform(Size imageSize, Size viewport) {
  final fitted = applyBoxFit(BoxFit.contain, imageSize, viewport).destination;
  final bounds = Alignment.center.inscribe(fitted, Offset.zero & viewport);
  final scale = imageFitWidthScale(imageSize, viewport);
  final tx = -bounds.left * scale;
  final ty = -bounds.top * scale;
  return Matrix4.identity()
    ..translateByDouble(tx, ty, 0, 1)
    ..scaleByDouble(scale, scale, 1, 1);
}

@visibleForTesting
bool imageCanPanHorizontally(double scale, Size? imageSize, Size? viewport) {
  if (imageSize == null ||
      viewport == null ||
      imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0 ||
      !scale.isFinite ||
      scale <= 0) {
    return true;
  }
  final fitted = applyBoxFit(BoxFit.contain, imageSize, viewport).destination;
  return fitted.width * scale > viewport.width + 0.5;
}

@visibleForTesting
Matrix4 clampImageTransform(Matrix4 matrix, Size imageSize, Size viewport) {
  if (imageSize.width <= 0 ||
      imageSize.height <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0) {
    return matrix;
  }
  final scale = matrix.getMaxScaleOnAxis();
  if (!scale.isFinite || scale <= 0) return matrix;
  final fitted = applyBoxFit(BoxFit.contain, imageSize, viewport).destination;
  final bounds = Alignment.center.inscribe(fitted, Offset.zero & viewport);

  double clampAxis(double desired, double start, double end, double extent) {
    final min = extent - end * scale;
    final max = -start * scale;
    if (min >= max) return (min + max) / 2;
    final clamped = desired.clamp(min, max);
    return clamped == 0 ? 0.0 : clamped;
  }

  final translation = matrix.getTranslation();
  final tx =
      clampAxis(translation.x, bounds.left, bounds.right, viewport.width);
  final ty =
      clampAxis(translation.y, bounds.top, bounds.bottom, viewport.height);
  if ((tx - translation.x).abs() < 1e-4 && (ty - translation.y).abs() < 1e-4) {
    return matrix;
  }
  return matrix.clone()..setTranslationRaw(tx, ty, translation.z);
}
