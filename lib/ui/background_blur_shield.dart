import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../feed/media_system_control.dart';
import '../settings/background_blur_settings.dart';

class BackgroundBlurShield extends StatefulWidget {
  const BackgroundBlurShield({super.key, required this.child});

  final Widget child;

  @override
  State<BackgroundBlurShield> createState() => _BackgroundBlurShieldState();
}

class _BackgroundBlurShieldState extends State<BackgroundBlurShield> {
  late final AppLifecycleListener _lifecycle;
  AppLifecycleState? _previousState;
  bool _returningToForeground = false;
  late bool _visible;

  static int _lifecycleDepth(AppLifecycleState? state) => switch (state) {
        AppLifecycleState.resumed => 0,
        AppLifecycleState.inactive => 1,
        AppLifecycleState.hidden => 2,
        AppLifecycleState.paused => 3,
        AppLifecycleState.detached => 4,
        null => 0,
      };

  bool get _shouldShow {
    if (!BackgroundBlurSettings.enabled.value) return false;
    if (BackgroundBlurSettings.screenLockedOrOff.value) return false;
    if (MediaSystemControl.isInPictureInPicture.value) return false;
    if (_returningToForeground) return false;
    return switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.inactive ||
      AppLifecycleState.hidden ||
      AppLifecycleState.paused =>
        true,
      _ => false,
    };
  }

  @override
  void initState() {
    super.initState();
    BackgroundBlurSettings.ensurePlatformListener();
    MediaSystemControl.ensureInitialized();
    _previousState = WidgetsBinding.instance.lifecycleState;
    _visible = _shouldShow;
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycleChanged);
    BackgroundBlurSettings.enabled.addListener(_updateVisibility);
    BackgroundBlurSettings.screenLockedOrOff.addListener(_updateVisibility);
    MediaSystemControl.isInPictureInPicture.addListener(_updateVisibility);
  }

  void _onLifecycleChanged(AppLifecycleState state) {
    final prevDepth = _lifecycleDepth(_previousState);
    final nextDepth = _lifecycleDepth(state);
    if (state == AppLifecycleState.resumed) {
      _returningToForeground = false;
    } else if (nextDepth < prevDepth) {
      // Returning toward foreground (e.g. paused -> hidden -> inactive on
      // lock-screen unlock or app return): dismiss blur immediately so the
      // first visible frame isn't flashed through a stale blur overlay.
      _returningToForeground = true;
    } else if (nextDepth > prevDepth) {
      _returningToForeground = false;
    }
    _previousState = state;
    _updateVisibility();
  }

  void _updateVisibility() {
    final visible = _shouldShow;
    if (visible != _visible) setState(() => _visible = visible);
  }

  @override
  void dispose() {
    BackgroundBlurSettings.enabled.removeListener(_updateVisibility);
    BackgroundBlurSettings.screenLockedOrOff.removeListener(_updateVisibility);
    MediaSystemControl.isInPictureInPicture.removeListener(_updateVisibility);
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
