import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../settings/background_blur_settings.dart';

class BackgroundBlurShield extends StatefulWidget {
  const BackgroundBlurShield({super.key, required this.child});

  final Widget child;

  @override
  State<BackgroundBlurShield> createState() => _BackgroundBlurShieldState();
}

class _BackgroundBlurShieldState extends State<BackgroundBlurShield> {
  late final AppLifecycleListener _lifecycle;
  late bool _visible;

  bool get _shouldShow =>
      BackgroundBlurSettings.enabled.value &&
      switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.inactive ||
        AppLifecycleState.hidden ||
        AppLifecycleState.paused =>
          true,
        _ => false,
      };

  @override
  void initState() {
    super.initState();
    _visible = _shouldShow;
    _lifecycle =
        AppLifecycleListener(onStateChange: (_) => _updateVisibility());
    BackgroundBlurSettings.enabled.addListener(_updateVisibility);
  }

  void _updateVisibility() {
    final visible = _shouldShow;
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  void dispose() {
    BackgroundBlurSettings.enabled.removeListener(_updateVisibility);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_visible)
            Positioned.fill(
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: ColoredBox(
                    color: Theme.of(context)
                        .scaffoldBackgroundColor
                        .withValues(alpha: 0.65),
                  ),
                ),
              ),
            ),
        ],
      );
}
