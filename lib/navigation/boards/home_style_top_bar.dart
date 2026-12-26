import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassQuality;
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/navigation/home_top_bar_glass_settings.dart';
import 'package:flutterweibo/ui/app_glass.dart';

class HomeStyleTopBar extends StatelessWidget implements PreferredSizeWidget {
  const HomeStyleTopBar({
    super.key,
    required this.tabs,
    this.leading,
    this.automaticallyImplyLeading = false,
    this.actions,
    this.bottom,
    this.toolbarHeight = kToolbarHeight,
  });

  final Widget tabs;
  final Widget? leading;
  final bool automaticallyImplyLeading;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final double toolbarHeight;

  @override
  Size get preferredSize =>
      Size.fromHeight(toolbarHeight + (bottom?.preferredSize.height ?? 0));

  static bool usesGlass(BuildContext context) =>
      HomeTopBarGlassSettings.enabled.value &&
      appGlassQuality(context) != GlassQuality.minimal;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: HomeTopBarGlassSettings.enabled,
        builder: (context, _, __) {
          final theme = Theme.of(context);
          final glass = usesGlass(context);
          final bar = AppBar(
            automaticallyImplyLeading: automaticallyImplyLeading,
            leading: leading,
            backgroundColor:
                glass ? Colors.transparent : theme.colorScheme.surface,
            systemOverlayStyle: glass
                ? (theme.brightness == Brightness.dark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark)
                : null,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            elevation: 0,
            centerTitle: false,
            titleSpacing: 0,
            toolbarHeight: toolbarHeight,
            title: tabs,
            actions: actions,
            bottom: bottom,
          );
          return glass ? AppGlassBar(child: bar) : bar;
        },
      );
}
