import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

@immutable
class TopBarMetrics {
  const TopBarMetrics._({
    required this.outerToolbarHeight,
    required this.topPullUp,
    required this.tabLabelBottomInset,
    required this.scopeStripHeight,
    required this.floatingActionTop,
  }) : innerToolbarHeight = outerToolbarHeight + topPullUp;

  final double outerToolbarHeight;
  final double topPullUp;
  final double innerToolbarHeight;
  final double tabLabelBottomInset;
  final double scopeStripHeight;
  final double floatingActionTop;

  static TopBarMetrics resolve({
    required TargetPlatform platform,
    required double safeTop,
  }) {
    if (platform == TargetPlatform.iOS) {
      final hasNotch = safeTop >= 44.0;
      return TopBarMetrics._(
        outerToolbarHeight: hasNotch ? 36.0 : 44.0,
        topPullUp: hasNotch ? 5.0 : 0.0,
        tabLabelBottomInset: hasNotch ? 2.0 : 0.0,
        scopeStripHeight: hasNotch ? 40.0 : 42.0,
        floatingActionTop: hasNotch ? safeTop - 4.0 : safeTop + 2.0,
      );
    }
    if (platform == TargetPlatform.android) {
      final tall = safeTop >= 30.0;
      return TopBarMetrics._(
        outerToolbarHeight: tall ? 40.0 : 42.0,
        topPullUp: 0.0,
        tabLabelBottomInset: tall ? 3.0 : 1.0,
        scopeStripHeight: 40.0,
        floatingActionTop: safeTop + (tall ? 1.0 : 2.0),
      );
    }
    return TopBarMetrics._(
      outerToolbarHeight: 48.0,
      topPullUp: 0.0,
      tabLabelBottomInset: 0.0,
      scopeStripHeight: 44.0,
      floatingActionTop: safeTop + 4.0,
    );
  }

  static TopBarMetrics of(BuildContext context) => resolve(
        platform: Theme.of(context).platform,
        safeTop: MediaQuery.paddingOf(context).top,
      );

  // PreferredSizeWidget.preferredSize has no BuildContext.
  static TopBarMetrics fromDispatcher({TargetPlatform? platform}) {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    final dpr = view?.devicePixelRatio ?? 1.0;
    final safeTop = (view != null && dpr > 0) ? view.padding.top / dpr : 0.0;
    return resolve(
      platform: platform ?? defaultTargetPlatform,
      safeTop: safeTop,
    );
  }

  static ({double outerHeight, double topPullUp}) searchToolbar({
    required TargetPlatform platform,
    required double safeTop,
    required double scaledText16,
  }) {
    final hasNotch = platform == TargetPlatform.iOS && safeTop >= 44.0;
    return (
      outerHeight: (scaledText16 + 30.0)
          .clamp(hasNotch ? 46.0 : 48.0, 92.0)
          .toDouble(),
      topPullUp: hasNotch ? 1.5 : 0.0,
    );
  }
}

class AdaptiveTopBarLayout extends StatelessWidget {
  const AdaptiveTopBarLayout({
    super.key,
    required this.topPullUp,
    required this.fallbackInnerToolbarHeight,
    this.bottomHeight = 0.0,
    required this.builder,
  });

  final double topPullUp;
  final double fallbackInnerToolbarHeight;
  final double bottomHeight;
  final Widget Function(BuildContext context, double innerToolbarHeight) builder;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final effectivePullUp = math.min(topPullUp, mq.padding.top);
    final innerSafeTop = mq.padding.top - effectivePullUp;
    return LayoutBuilder(builder: (context, constraints) {
      final innerToolbarHeight = constraints.maxHeight.isFinite
          ? math.max(1.0, constraints.maxHeight - bottomHeight - innerSafeTop)
          : fallbackInnerToolbarHeight;
      final adapted = mq.copyWith(
        padding: mq.padding.copyWith(top: innerSafeTop),
        viewPadding: mq.viewPadding.copyWith(
          top: math.max(0.0, mq.viewPadding.top - effectivePullUp),
        ),
      );
      return MediaQuery(
        data: adapted,
        child: builder(context, innerToolbarHeight),
      );
    });
  }
}
