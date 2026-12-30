import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassQuality;
import 'package:material_ui/material_ui.dart';

import '../navigation/home_top_bar_glass_settings.dart';
import 'app_glass.dart';
import 'app_theme_data.dart';
import 'top_bar_metrics.dart';

/// Unified navigation bar for secondary pages matching [HomeStyleTopBar].
class AppPageBar extends StatelessWidget implements PreferredSizeWidget {
  const AppPageBar({
    super.key,
    this.title,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.actions,
    this.bottom,
    this.toolbarHeight,
    this.topPullUp,
    this.titleSpacing,
    this.centerTitle,
    this.leadingWidth,
    this.actionsPadding,
    this.backgroundColor,
    this.systemOverlayStyle,
    this.showBottomDivider = true,
    this.allowGlass = true,
  });

  final Widget? title;
  final Widget? leading;
  final bool automaticallyImplyLeading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final double? toolbarHeight;
  final double? topPullUp;
  final double? titleSpacing;
  final bool? centerTitle;
  final double? leadingWidth;
  final EdgeInsetsGeometry? actionsPadding;
  final Color? backgroundColor;
  final SystemUiOverlayStyle? systemOverlayStyle;
  final bool showBottomDivider;
  final bool allowGlass;

  @override
  Size get preferredSize => Size.fromHeight(
        (toolbarHeight ?? TopBarMetrics.fromDispatcher().outerToolbarHeight) +
            (bottom?.preferredSize.height ?? 0),
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: HomeTopBarGlassSettings.enabled,
        builder: (context, enabled, _) {
          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final glass = allowGlass &&
              backgroundColor == null &&
              enabled &&
              appGlassQuality(context) != GlassQuality.minimal;
          final border = !glass && showBottomDivider
              ? Border(
                  bottom: BorderSide(
                    color: colors.outlineVariant.withValues(
                        alpha: appIsAmoled(colors)
                            ? .56
                            : (theme.brightness == Brightness.dark
                                ? .36
                                : .45)),
                    width: appDividerThickness,
                  ),
                )
              : null;
          final metrics = TopBarMetrics.of(context);
          final bottomHeight = bottom?.preferredSize.height ?? 0.0;
          final pullUp =
              topPullUp ?? (toolbarHeight == null ? metrics.topPullUp : 0.0);
          return AdaptiveTopBarLayout(
            topPullUp: pullUp,
            bottomHeight: bottomHeight,
            fallbackInnerToolbarHeight:
                (toolbarHeight ?? metrics.outerToolbarHeight) + pullUp,
            builder: (context, innerHeight) {
              final bar = AppBar(
                automaticallyImplyLeading: automaticallyImplyLeading,
                leading: leading,
                leadingWidth: leadingWidth,
                titleSpacing: titleSpacing,
                centerTitle: centerTitle,
                toolbarHeight: innerHeight,
                title: title,
                actions: actions,
                actionsPadding: actionsPadding,
                bottom: bottom,
                backgroundColor: glass
                    ? Colors.transparent
                    : (backgroundColor ?? colors.surface),
                systemOverlayStyle: systemOverlayStyle ??
                    (glass
                        ? (theme.brightness == Brightness.dark
                            ? SystemUiOverlayStyle.light
                            : SystemUiOverlayStyle.dark)
                        : null),
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                elevation: 0,
                shape: border,
              );
              return glass
                  ? AppGlassBar(
                      showBottomDivider: showBottomDivider, child: bar)
                  : bar;
            },
          );
        },
      );
}
