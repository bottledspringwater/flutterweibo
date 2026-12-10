import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app_glass.dart';
import 'app_haptics.dart';

class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    required this.child,
    required this.onPressed,
    this.onLongPress,
    this.haptic = false,
    this.enableFeedback = true,
    this.borderRadius,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final bool haptic, enableFeedback;
  final BorderRadius? borderRadius;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 110);
  static final _scaleTween = Tween<double>(begin: 1, end: .97);
  static final _opacityTween = Tween<double>(begin: 1, end: .85);

  AnimationController? _controller;
  Animation<double>? _scale;
  Animation<double>? _opacity;
  bool _pressed = false;
  bool _reduceMotion = false;

  bool get _enabled => widget.onPressed != null || widget.onLongPress != null;

  void _ensureController() {
    if (_controller != null) return;
    final controller =
        _controller = AnimationController(vsync: this, duration: _duration);
    _scale = controller.drive(_scaleTween);
    _opacity = controller.drive(_opacityTween);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = appGlassReduceMotion(context);
    if (reduceMotion != _reduceMotion) {
      _reduceMotion = reduceMotion;
      _controller?.value = !_reduceMotion && _pressed && _enabled ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(AppPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled && _pressed) _highlight(false);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _highlight(bool pressed) {
    if (_pressed == pressed) return;
    _pressed = pressed;
    if (_reduceMotion) return;
    if (pressed) {
      final created = _controller == null;
      _ensureController();
      if (created && mounted) {
        setState(() {});
      }
      _controller!.animateTo(1, curve: Curves.easeOut);
    } else {
      _controller?.animateTo(0, curve: Curves.easeOut);
    }
  }

  void _activate() {
    if (widget.haptic) unawaited(AppHaptics.light(context));
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final content = _scale != null && _opacity != null
        ? ScaleTransition(
            scale: _scale!,
            child: FadeTransition(
              opacity: _opacity!,
              child: RepaintBoundary(child: widget.child),
            ),
          )
        : widget.child;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: widget.borderRadius,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        enableFeedback: widget.enableFeedback,
        onTap: widget.onPressed == null ? null : _activate,
        onLongPress: widget.onLongPress,
        onHighlightChanged: _enabled ? _highlight : null,
        child: content,
      ),
    );
  }
}
