import 'package:material_ui/material_ui.dart';

/// Keeps scroll chrome mounted and bottom content insets stable while hiding it.
class ScrollChromeScaffold extends StatefulWidget {
  const ScrollChromeScaffold({
    super.key,
    this.scaffoldKey,
    required this.hidden,
    required this.scope,
    required this.body,
    required this.extendBody,
    this.extendBodyBehindAppBar = false,
    this.appBar,
    this.bottomNavigationBar,
    this.drawer,
  });

  final GlobalKey<ScaffoldState>? scaffoldKey;
  final bool hidden, extendBody, extendBodyBehindAppBar;
  final Object scope;
  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? bottomNavigationBar, drawer;

  @override
  State<ScrollChromeScaffold> createState() => _ScrollChromeScaffoldState();
}

class _ScrollChromeScaffoldState extends State<ScrollChromeScaffold>
    with SingleTickerProviderStateMixin {
  static const _showDuration = Duration(milliseconds: 280);
  static const _hideDuration = Duration(milliseconds: 220);
  late final _visibility = AnimationController(
    vsync: this,
    value: widget.hidden ? 0 : 1,
    duration: _showDuration,
    reverseDuration: _hideDuration,
  );
  late final _bottomPosition = Tween<Offset>(
    begin: const Offset(0, 1.5),
    end: Offset.zero,
  ).animate(_visibility);
  late final _topPosition = Tween<Offset>(
    begin: const Offset(0, -1),
    end: Offset.zero,
  ).animate(_visibility);
  late final _chromeTicking = ValueNotifier(!widget.hidden);
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _visibility.addStatusListener(_updateChromeTicking);
  }

  void _updateChromeTicking(AnimationStatus status) =>
      _chromeTicking.value = status != AnimationStatus.dismissed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (_reduceMotion) _visibility.value = widget.hidden ? 0 : 1;
  }

  @override
  void didUpdateWidget(covariant ScrollChromeScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_reduceMotion || oldWidget.scope != widget.scope) {
      _visibility.value = widget.hidden ? 0 : 1;
    } else if (oldWidget.hidden != widget.hidden) {
      // Retarget from the current value, including when direction changes
      // halfway through a transition. Each move settles with the same easing.
      if (widget.hidden) {
        _visibility.animateBack(0,
            duration: _hideDuration, curve: Curves.easeOutCubic);
      } else {
        _visibility.animateTo(1,
            duration: _showDuration, curve: Curves.easeOutCubic);
      }
    }
  }

  Widget _interactiveChrome(Widget child) => IgnorePointer(
        ignoring: widget.hidden,
        child: ExcludeSemantics(
          excluding: widget.hidden,
          child: ValueListenableBuilder<bool>(
            valueListenable: _chromeTicking,
            child: child,
            builder: (context, enabled, child) =>
                TickerMode(enabled: enabled, child: child!),
          ),
        ),
      );

  PreferredSizeWidget? _header() {
    final bar = widget.appBar;
    if (bar == null) return null;
    return PreferredSize(
      preferredSize: bar.preferredSize,
      child: ClipRect(
        child: SlideTransition(
          position: _topPosition,
          child: ValueListenableBuilder<bool>(
            valueListenable: _chromeTicking,
            child: _interactiveChrome(bar),
            builder: (context, visible, child) =>
                Visibility.maintain(visible: visible, child: child!),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        key: widget.scaffoldKey,
        extendBody: widget.extendBody,
        extendBodyBehindAppBar: widget.extendBodyBehindAppBar,
        drawer: widget.drawer,
        appBar: _header(),
        body: widget.body,
        bottomNavigationBar: widget.bottomNavigationBar == null
            ? null
            : SlideTransition(
                position: _bottomPosition,
                child: ValueListenableBuilder<bool>(
                  valueListenable: _chromeTicking,
                  child: _interactiveChrome(widget.bottomNavigationBar!),
                  builder: (context, visible, child) =>
                      Visibility.maintain(visible: visible, child: child!),
                ),
              ),
      );

  @override
  void dispose() {
    _visibility.dispose();
    _chromeTicking.dispose();
    super.dispose();
  }
}
