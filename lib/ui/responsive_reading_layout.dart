import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

const double kReadingColumnMaxWidth = 688.0;
const double kReadingColumnTriggerWidth = 804.0;
const double kAdaptiveRailBreakpoint = 840.0;
const double kMasterDetailBreakpoint = 960.0;

/// Computes symmetric horizontal padding to center a [kReadingColumnMaxWidth]
/// reading column when [availableWidth] >= [kReadingColumnTriggerWidth].
EdgeInsets responsiveReadingPadding(double availableWidth,
    {EdgeInsetsGeometry base = EdgeInsets.zero}) {
  final resolved = base is EdgeInsets ? base : base.resolve(TextDirection.ltr);
  if (availableWidth < kReadingColumnTriggerWidth) return resolved;
  final extra = math.max(0.0, (availableWidth - kReadingColumnMaxWidth) / 2);
  return EdgeInsets.fromLTRB(resolved.left + extra, resolved.top,
      resolved.right + extra, resolved.bottom);
}

/// Constrains box children to the responsive reading column width.
class ResponsiveReadingPadding extends StatelessWidget {
  const ResponsiveReadingPadding(
      {super.key, this.base = EdgeInsets.zero, required this.child});
  final EdgeInsetsGeometry base;
  final Widget child;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (_, c) => Padding(
          padding: responsiveReadingPadding(c.maxWidth, base: base),
          child: child));
}

/// Constrains a sliver to the responsive reading column width.
class ResponsiveReadingSliverPadding extends StatelessWidget {
  const ResponsiveReadingSliverPadding(
      {super.key, this.base = EdgeInsets.zero, required this.sliver});
  final EdgeInsetsGeometry base;
  final Widget sliver;
  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
      builder: (_, c) => SliverPadding(
          padding: responsiveReadingPadding(c.crossAxisExtent, base: base),
          sliver: sliver));
}

/// Exposes whether the current shell displays a bottom navigation bar.
class AdaptiveShellLayoutScope extends InheritedWidget {
  const AdaptiveShellLayoutScope({
    super.key,
    required this.hasBottomBar,
    this.displayCornerRadiusDp,
    required super.child,
  });
  final bool hasBottomBar;
  final double? displayCornerRadiusDp;
  static bool hasBottomBarOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AdaptiveShellLayoutScope>()
          ?.hasBottomBar ??
      true;
  static double? displayCornerRadiusDpOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<AdaptiveShellLayoutScope>()
      ?.displayCornerRadiusDp;
  @override
  bool updateShouldNotify(AdaptiveShellLayoutScope oldWidget) =>
      hasBottomBar != oldWidget.hasBottomBar ||
      displayCornerRadiusDp != oldWidget.displayCornerRadiusDp;
}

/// Inherited handle to open, inspect, or close the tablet right-hand detail pane.
class DetailPaneScope extends InheritedWidget {
  const DetailPaneScope(
      {super.key,
      required this.enabled,
      required this.detailNavigatorKey,
      required this.detailHasRoute,
      required this.open,
      required this.close,
      required super.child});

  final bool enabled;
  final GlobalKey<NavigatorState> detailNavigatorKey;
  final ValueNotifier<bool> detailHasRoute;
  final bool Function(BuildContext callerContext, WidgetBuilder builder) open;
  final VoidCallback close;

  static DetailPaneScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DetailPaneScope>();

  static bool maybeOpen(BuildContext context, WidgetBuilder builder) {
    final scope = context.getInheritedWidgetOfExactType<DetailPaneScope>();
    return scope != null && scope.enabled && scope.open(context, builder);
  }

  static bool maybeHandleBack(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<DetailPaneScope>();
    if (scope == null || !scope.enabled || !scope.detailHasRoute.value) {
      return false;
    }
    final nav = scope.detailNavigatorKey.currentState;
    nav != null && nav.canPop() ? nav.pop() : scope.close();
    return true;
  }

  @override
  bool updateShouldNotify(DetailPaneScope oldWidget) =>
      enabled != oldWidget.enabled ||
      detailNavigatorKey != oldWidget.detailNavigatorKey ||
      detailHasRoute != oldWidget.detailHasRoute;
}

class _DetailObserver extends NavigatorObserver {
  _DetailObserver(this.onEmpty);
  final VoidCallback onEmpty;
  final routes = <Route<dynamic>>[];
  void _check() {
    if (routes.isEmpty) onEmpty();
  }

  @override
  void didPush(Route<dynamic> r, Route<dynamic>? _) => routes.add(r);
  @override
  void didPop(Route<dynamic> r, Route<dynamic>? _) {
    routes.remove(r);
    _check();
  }

  @override
  void didRemove(Route<dynamic> r, Route<dynamic>? _) {
    routes.remove(r);
    _check();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    routes.remove(oldRoute);
    if (newRoute != null) routes.add(newRoute);
    _check();
  }
}

/// Hosts a master workspace and an on-demand right-hand detail [Navigator].
class MasterDetailPostWorkspace extends StatefulWidget {
  const MasterDetailPostWorkspace(
      {super.key, required this.enabled, required this.child});
  final bool enabled;
  final Widget child;
  @override
  State<MasterDetailPostWorkspace> createState() =>
      _MasterDetailPostWorkspaceState();
}

class _MasterDetailPostWorkspaceState extends State<MasterDetailPostWorkspace> {
  final _masterKey = GlobalKey();
  final _detailNavigatorKey = GlobalKey<NavigatorState>();
  final _detailHasRoute = ValueNotifier<bool>(false);
  late final _observer = _DetailObserver(_scheduleClose);
  WidgetBuilder? _initialBuilder;

  void _scheduleClose() {
    if (!_detailHasRoute.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _observer.routes.isEmpty && _detailHasRoute.value) {
        _closeDetail();
      }
    });
  }

  bool _openDetail(BuildContext callerContext, WidgetBuilder builder) {
    if (!widget.enabled || !mounted) return false;
    final nav = _detailNavigatorKey.currentState;
    if (nav != null && _detailHasRoute.value) {
      final route = MaterialPageRoute<void>(builder: builder);
      Navigator.maybeOf(callerContext) == nav
          ? nav.push<void>(route)
          : nav.pushAndRemoveUntil<void>(route, (_) => false);
      return true;
    }
    _initialBuilder = builder;
    _detailHasRoute.value = true;
    return true;
  }

  void _closeDetail() {
    _initialBuilder = null;
    _observer.routes.clear();
    if (_detailHasRoute.value) _detailHasRoute.value = false;
  }

  @override
  void didUpdateWidget(MasterDetailPostWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) _closeDetail();
  }

  @override
  void dispose() {
    _detailHasRoute.dispose();
    super.dispose();
  }

  double _detailPaneWidth(double totalWidth) {
    final minW = math.min(380.0, totalWidth * 0.55);
    final maxW = math.max(minW, totalWidth * 0.48);
    return math
        .max(380.0, (totalWidth * 0.45).roundToDouble())
        .clamp(minW, maxW);
  }

  Widget _buildDetailPane(BuildContext context, double width) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final border =
        BorderSide(color: theme.colorScheme.outlineVariant, width: 0.5);
    final closeStyle = TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6));
    return SizedBox(
      key: const ValueKey('master-detail-right-pane'),
      width: width,
      child: Material(
        color: theme.scaffoldBackgroundColor,
        child: SafeArea(
            top: true,
            bottom: false,
            left: false,
            child: Column(children: [
              DecoratedBox(
                decoration: BoxDecoration(border: Border(bottom: border)),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  child:
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton.icon(
                        key: const ValueKey('detail-pane-close-button'),
                        onPressed: _closeDetail,
                        style: closeStyle,
                        icon: const Icon(Icons.close, size: 18),
                        label: Text(strings.tabletCloseDetailPane)),
                  ]),
                ),
              ),
              Expanded(
                  child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: Navigator(
                  key: _detailNavigatorKey,
                  observers: [_observer],
                  onGenerateInitialRoutes: (_, __) => [
                    MaterialPageRoute<void>(
                        builder:
                            _initialBuilder ?? (_) => const SizedBox.shrink()),
                  ],
                  onGenerateRoute: (s) => MaterialPageRoute<void>(
                      settings: s, builder: (_) => const SizedBox.shrink()),
                ),
              )),
            ])),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final master = KeyedSubtree(key: _masterKey, child: widget.child);
    return DetailPaneScope(
      enabled: widget.enabled,
      detailNavigatorKey: _detailNavigatorKey,
      detailHasRoute: _detailHasRoute,
      open: _openDetail,
      close: _closeDetail,
      child: !widget.enabled
          ? master
          : LayoutBuilder(
              builder: (_, c) => ValueListenableBuilder<bool>(
                valueListenable: _detailHasRoute,
                child: master,
                builder: (context, hasRoute, m) => Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: m!),
                      if (hasRoute) ...[
                        const VerticalDivider(width: 1, thickness: 1),
                        _buildDetailPane(context, _detailPaneWidth(c.maxWidth)),
                      ],
                    ]),
              ),
            ),
    );
  }
}
