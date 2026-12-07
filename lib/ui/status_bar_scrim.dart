import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

/// Fades content beneath a transparent status bar into the current theme.
class StatusBarScrim extends StatelessWidget {
  const StatusBarScrim(
      {super.key, this.extraFade = 18.0, this.darkOverlay = false});

  final double extraFade;
  final bool darkOverlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background =
        darkOverlay ? Colors.black : theme.scaffoldBackgroundColor;
    final dark = darkOverlay || theme.brightness == Brightness.dark;
    return IgnorePointer(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarBrightness: dark ? Brightness.dark : Brightness.light,
          statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        ),
        child: SizedBox(
          width: double.infinity,
          height: MediaQuery.paddingOf(context).top + extraFade,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  background.withValues(alpha: dark ? 0.78 : 0.85),
                  background.withValues(alpha: dark ? 0.38 : 0.45),
                  background.withValues(alpha: 0),
                ],
                stops: const [0.0, 0.55, 1.0],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
