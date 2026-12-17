import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'app_glass.dart';
import 'app_pressable.dart';

const _height = 40.0;
const _radius = BorderRadius.all(Radius.circular(_height / 2));

/// A single glass-backed top-bar action.
class GlassCircleButton extends StatelessWidget {
  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.darkOverlay = false,
  });

  const GlassCircleButton.back({super.key, this.darkOverlay = false})
      : icon = const BackButtonIcon(),
        tooltip = null,
        onPressed = null;

  final Widget icon;
  final String? tooltip;
  final VoidCallback? onPressed;
  final bool darkOverlay;

  /// Mirrors an app bar's automatic back or close action for the current route.
  static Widget? maybeLeadingOf(BuildContext context,
      {bool darkOverlay = false}) {
    final route = ModalRoute.of(context);
    if (route == null || !route.impliesAppBarDismissal) return null;
    final strings = MaterialLocalizations.of(context);
    return Center(
      child: route.fullscreenDialog
          ? GlassCircleButton(
              key: StandardComponentType.closeButton.key,
              icon: const CloseButtonIcon(),
              tooltip: strings.closeButtonTooltip,
              onPressed: () => Navigator.maybePop(context),
              darkOverlay: darkOverlay,
            )
          : GlassCircleButton.back(darkOverlay: darkOverlay),
    );
  }

  @override
  Widget build(BuildContext context) {
    final back = tooltip == null;
    return _GlassTopSurface(
      darkOverlay: darkOverlay,
      shape: const LiquidOval(),
      child: GlassTopAction(
        key: back ? StandardComponentType.backButton.key : null,
        icon: icon,
        tooltip: tooltip ?? MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: back ? () => Navigator.maybePop(context) : onPressed,
      ),
    );
  }
}

/// A labelled top-bar action with a trailing icon.
class GlassPillButton extends StatelessWidget {
  const GlassPillButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.darkOverlay = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool darkOverlay;

  @override
  Widget build(BuildContext context) => _GlassTopSurface(
        darkOverlay: darkOverlay,
        child: _TopPressable(
          tooltip: label,
          onPressed: onPressed,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 8, 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: _foreground(context, darkOverlay),
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(width: 2),
                Icon(icon),
              ],
            ),
          ),
        ),
      );
}

/// A glass surface shared by adjacent controls and their progress indicators.
class GlassActionGroup extends StatelessWidget {
  const GlassActionGroup({
    super.key,
    required this.actions,
    this.darkOverlay = false,
  });

  final List<Widget> actions;
  final bool darkOverlay;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    final divider = _foreground(context, darkOverlay).withValues(alpha: .22);
    return _GlassTopSurface(
      darkOverlay: darkOverlay,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0)
              VerticalDivider(
                width: 1,
                thickness: 1 / MediaQuery.devicePixelRatioOf(context),
                indent: 10,
                endIndent: 10,
                color: divider,
              ),
            actions[i],
          ],
        ],
      ),
    );
  }
}

/// An individually focusable icon action inside a [GlassActionGroup].
class GlassTopAction extends StatelessWidget {
  const GlassTopAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: _height,
        child: _TopPressable(
          tooltip: tooltip,
          onPressed: onPressed,
          child: Center(child: icon),
        ),
      );
}

class _TopPressable extends StatelessWidget {
  const _TopPressable({
    required this.tooltip,
    required this.onPressed,
    required this.child,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onPressed != null,
        label: tooltip,
        child: Tooltip(
          message: tooltip,
          child: AppPressable(
            onPressed: onPressed,
            borderRadius: _radius,
            child: ExcludeSemantics(
              child:
                  Opacity(opacity: onPressed == null ? .52 : 1, child: child),
            ),
          ),
        ),
      );
}

Color _foreground(BuildContext context, bool darkOverlay) =>
    darkOverlay ? Colors.white : Theme.of(context).colorScheme.onSurface;

class _GlassTopSurface extends StatelessWidget {
  const _GlassTopSurface({
    required this.darkOverlay,
    required this.child,
    this.shape = const LiquidRoundedSuperellipse(borderRadius: _height / 2),
  });

  final bool darkOverlay;
  final LiquidShape shape;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = _foreground(context, darkOverlay);
    final fill = darkOverlay
        ? const Color(0xff202020)
        : colors.surface == Colors.black
            ? colors.surface
            : colors.surfaceContainerHigh;
    final quality = appGlassQuality(context);
    final content = SizedBox(
      height: _height,
      child: IconTheme.merge(
        data: IconThemeData(color: foreground, size: 20),
        child: child,
      ),
    );
    if (quality == GlassQuality.minimal) {
      return Material(
        color: fill,
        shape: StadiumBorder(
          side: BorderSide(color: foreground.withValues(alpha: .45)),
        ),
        child: content,
      );
    }
    return GlassContainer(
      shape: shape,
      quality: quality,
      useOwnLayer: true,
      settings: appLiquidGlassSettings(
        context,
        glassColor: fill.withValues(alpha: .80),
        blur: 8,
        thickness: 8,
      ),
      child: content,
    );
  }
}
