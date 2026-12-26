import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:material_ui/material_ui.dart';

class SnappyPageScrollPhysics extends PageScrollPhysics {
  const SnappyPageScrollPhysics({super.parent});

  static final SpringDescription defaultSpring =
      SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 620.0,
    ratio: 1.0,
  );

  @override
  SnappyPageScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      SnappyPageScrollPhysics(parent: buildParent(ancestor));

  @override
  SpringDescription get spring => defaultSpring;
}

const snappySpringDuration = Duration(milliseconds: 260);
const snappySpringCurve = SnappySpringCurve();

class SnappySpringCurve extends Curve {
  const SnappySpringCurve();

  static final _simulation =
      SpringSimulation(SnappyPageScrollPhysics.defaultSpring, 0.0, 1.0, 0.0);

  @override
  double transformInternal(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    return _simulation
        .x(t * (snappySpringDuration.inMilliseconds / 1000.0))
        .clamp(0.0, 1.0);
  }
}
