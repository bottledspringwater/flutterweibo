import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/navigation/top_tab_double_tap_settings.dart';
import 'package:flutterweibo/ui/app_ui.dart';

String homeBoardLabel(BuildContext context, HomeBoard board) {
  if (board.source == HomeSource.subscriptions) {
    return AppLocalizations.of(context)!.subscriptions;
  }
  return board.isFollowingGroup && board.source != HomeSource.secret
      ? board.label
      : ui(context, board.label);
}

class HomeBoardTabs extends StatelessWidget {
  const HomeBoardTabs({
    super.key,
    required this.boards,
    required this.selected,
    required this.selectedTabKey,
    required this.onSelected,
    this.onDoubleTapSelected,
    this.page,
  });

  final List<HomeBoard> boards;
  final String selected;
  final GlobalKey selectedTabKey;
  final ValueChanged<String> onSelected;
  final VoidCallback? onDoubleTapSelected;
  final ValueListenable<double?>? page;

  @override
  Widget build(BuildContext context) => HomeStyleTabs<String>(
        id: 'home',
        labels: {
          for (final board in boards) board.key: homeBoardLabel(context, board)
        },
        selected: selected,
        selectedTabKey: selectedTabKey,
        onSelected: onSelected,
        onDoubleTapSelected: onDoubleTapSelected,
        page: page,
      );
}

class HomeStyleTabs<T> extends StatefulWidget {
  const HomeStyleTabs({
    super.key,
    required this.id,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.onDoubleTapSelected,
    this.selectedTabKey,
    this.labelBuilder,
    this.compact = false,
    this.page,
  });

  final String id;
  final Map<T, String> labels;
  final T selected;
  final ValueChanged<T> onSelected;
  final VoidCallback? onDoubleTapSelected;
  final GlobalKey? selectedTabKey;
  final Widget Function(T tab, Widget label)? labelBuilder;
  final bool compact;
  final ValueListenable<double?>? page;

  @override
  State<HomeStyleTabs<T>> createState() => _HomeStyleTabsState<T>();
}

class _HomeStyleTabsState<T> extends State<HomeStyleTabs<T>> {
  static const _compactConstraints =
      BoxConstraints(minWidth: 46, maxWidth: 168);
  static const _regularConstraints =
      BoxConstraints(minWidth: 64, maxWidth: 168);
  static const _compactPadding = EdgeInsets.symmetric(horizontal: 8);
  static const _regularPadding = EdgeInsets.symmetric(horizontal: 13);

  final _scrollController = ScrollController();
  bool _fadeStart = false;
  bool _fadeEnd = false;
  final _rowKey = GlobalKey();
  final _tabKeys = <T, GlobalKey>{};
  late List<MapEntry<T, String>> _entries;
  late int _selectedIndex;
  T? _lastTappedTab;
  DateTime? _lastTapAt;

  GlobalKey _tabKeyFor(T tab) => _tabKeys.putIfAbsent(tab, GlobalKey.new);

  void _syncLabels() {
    _entries = widget.labels.entries.toList(growable: false);
    _selectedIndex =
        _entries.indexWhere((entry) => entry.key == widget.selected);
  }

  void _clearLastTap() {
    _lastTappedTab = null;
    _lastTapAt = null;
  }

  void _handleTabTap(T tab) {
    if (tab != widget.selected) {
      _clearLastTap();
      widget.onSelected(tab);
      return;
    }
    final onDoubleTap = widget.onDoubleTapSelected;
    if (!TopTabDoubleTapSettings.enabled.value || onDoubleTap == null) {
      _clearLastTap();
      widget.onSelected(tab);
      return;
    }
    final now = clock.now();
    final lastAt = _lastTapAt;
    if (lastAt != null &&
        _lastTappedTab == tab &&
        now.difference(lastAt) <= kDoubleTapTimeout) {
      _clearLastTap();
      onDoubleTap();
      return;
    }
    _lastTappedTab = tab;
    _lastTapAt = now;
    widget.onSelected(tab);
  }

  @override
  void initState() {
    super.initState();
    _syncLabels();
    _scrollController.addListener(_syncEdgeFade);
    _scheduleEdgeFade();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleEdgeFade() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncEdgeFade());
  }

  void _syncEdgeFade() {
    if (!mounted) return;
    var nextStart = false;
    var nextEnd = false;
    if (_scrollController.hasClients) {
      final position = _scrollController.position;
      if (position.hasContentDimensions &&
          position.hasViewportDimension &&
          position.maxScrollExtent > 0) {
        final pixels = position.pixels;
        nextStart = pixels > 0.5;
        nextEnd = position.maxScrollExtent - pixels > 0.5;
      }
    }
    if (nextStart == _fadeStart && nextEnd == _fadeEnd) return;
    setState(() {
      _fadeStart = nextStart;
      _fadeEnd = nextEnd;
    });
  }

  @override
  void didUpdateWidget(covariant HomeStyleTabs<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncLabels();
    if (widget.labels != oldWidget.labels ||
        widget.compact != oldWidget.compact) {
      _scheduleEdgeFade();
    }
    _tabKeys.removeWhere((tab, _) => !widget.labels.containsKey(tab));
    if (widget.selected != oldWidget.selected) {
      _clearLastTap();
      if (widget.selectedTabKey == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              widget.selectedTabKey != null ||
              !_scrollController.hasClients) {
            return;
          }
          final position = _scrollController.position;
          if (!position.hasContentDimensions ||
              !position.hasViewportDimension ||
              position.maxScrollExtent <= 0) {
            return;
          }
          final tabContext = _tabKeyFor(widget.selected).currentContext;
          final tabObject = tabContext?.findRenderObject();
          if (tabContext == null ||
              tabObject is! RenderBox ||
              !tabObject.hasSize) {
            return;
          }
          final viewport = RenderAbstractViewport.maybeOf(tabObject);
          if (viewport == null) return;
          final target = viewport
              .getOffsetToReveal(tabObject, 0.5)
              .offset
              .clamp(position.minScrollExtent, position.maxScrollExtent);
          if ((target - position.pixels).abs() < 1.0) return;
          final duration = appReduceMotion(tabContext)
              ? Duration.zero
              : const Duration(milliseconds: 160);
          if (duration == Duration.zero) {
            _scrollController.jumpTo(target);
          } else {
            unawaited(_scrollController.animateTo(
              target,
              duration: duration,
              curve: Curves.easeOutCubic,
            ));
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pageListenable = widget.page;
    if (pageListenable == null) {
      return _buildStrip(context, null);
    }
    return ValueListenableBuilder<double?>(
      valueListenable: pageListenable,
      builder: (context, pageValue, _) => _buildStrip(context, pageValue),
    );
  }

  Widget _buildStrip(BuildContext context, double? livePage) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entries = _entries;
    final double? rawPage =
        livePage ?? (_selectedIndex >= 0 ? _selectedIndex.toDouble() : null);
    final double? currentPage = rawPage == null || entries.isEmpty
        ? null
        : rawPage.clamp(0.0, (entries.length - 1).toDouble());
    final isSettled = currentPage == null ||
        (currentPage - currentPage.round()).abs() < 0.001;
    final slidingCenterX = isSettled || entries.length < 2
        ? null
        : _slidingCenter(entries, currentPage);

    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : TopBarMetrics.of(context).innerToolbarHeight,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            _syncEdgeFade();
            return false;
          },
          child: _withEdgeFade(
              context,
              SingleChildScrollView(
                controller: _scrollController,
                padding: widget.compact
                    ? const EdgeInsetsDirectional.only(start: 4, end: 8)
                    : null,
                scrollDirection: Axis.horizontal,
                child: Stack(
                  children: [
                    Row(
                      key: _rowKey,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < entries.length; i++)
                          _buildTab(
                            theme: theme,
                            colors: colors,
                            tab: entries[i].key,
                            label: entries[i].value,
                            activation: currentPage == null
                                ? 0.0
                                : (1.0 - (currentPage - i).abs())
                                    .clamp(0.0, 1.0),
                            showStaticIndicator: slidingCenterX == null &&
                                currentPage != null &&
                                (livePage != null
                                    ? i == currentPage.round()
                                    : entries[i].key == widget.selected),
                          ),
                      ],
                    ),
                    if (slidingCenterX != null)
                      Positioned(
                        left: slidingCenterX - 12,
                        bottom: 1,
                        child: IgnorePointer(
                          child: _ActiveTabIndicator(
                            indicatorKey:
                                ValueKey('${widget.id}-active-sliding'),
                            color: colors.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              )),
        ),
      ),
    );
  }

  Widget _withEdgeFade(BuildContext context, Widget child) {
    if (!_fadeStart && !_fadeEnd) return child;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final left = rtl ? _fadeEnd : _fadeStart;
    final right = rtl ? _fadeStart : _fadeEnd;
    return ShaderMask(
      key: ValueKey('${widget.id}-tabs-edge-fade'),
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) {
        final width = bounds.width;
        final fadePx = math.min(22.0, width * 0.25);
        final startStop = width <= 0 ? 0.0 : (fadePx / width).clamp(0.0, 0.25);
        return LinearGradient(
          colors: [
            left ? Colors.transparent : Colors.white,
            Colors.white,
            Colors.white,
            right ? Colors.transparent : Colors.white,
          ],
          stops: [0, startStop, 1.0 - startStop, 1],
        ).createShader(bounds);
      },
      child: child,
    );
  }

  double? _slidingCenter(List<MapEntry<T, String>> entries, double page) {
    final floor = page.floor();
    final ceil = page.ceil();
    if (floor < 0 || ceil >= entries.length) return null;
    final rowBox = _rowKey.currentContext?.findRenderObject() as RenderBox?;
    final leftBox = _tabKeys[entries[floor].key]
        ?.currentContext
        ?.findRenderObject() as RenderBox?;
    final rightBox = _tabKeys[entries[ceil].key]
        ?.currentContext
        ?.findRenderObject() as RenderBox?;
    if (rowBox == null ||
        leftBox == null ||
        rightBox == null ||
        !rowBox.hasSize ||
        !leftBox.hasSize ||
        !rightBox.hasSize) {
      return null;
    }
    final leftCenter = leftBox
        .localToGlobal(Offset(leftBox.size.width / 2, 0), ancestor: rowBox)
        .dx;
    final rightCenter = rightBox
        .localToGlobal(Offset(rightBox.size.width / 2, 0), ancestor: rowBox)
        .dx;
    return lerpDouble(leftCenter, rightCenter, page - floor);
  }

  Widget _buildTab({
    required ThemeData theme,
    required ColorScheme colors,
    required T tab,
    required String label,
    required double activation,
    required bool showStaticIndicator,
  }) {
    return Semantics(
      key: ValueKey('${widget.id}-tab-$tab'),
      button: true,
      selected: tab == widget.selected,
      child: AppPressable(
        key: tab == widget.selected ? widget.selectedTabKey : null,
        onPressed: () => _handleTabTap(tab),
        child: ConstrainedBox(
          key: _tabKeyFor(tab),
          constraints:
              widget.compact ? _compactConstraints : _regularConstraints,
          child: Padding(
            padding: widget.compact ? _compactPadding : _regularPadding,
            child: Stack(
              alignment: Alignment.center,
              children: [
                _label(theme, tab, label, activation),
                if (showStaticIndicator)
                  Positioned(
                    bottom: 1,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: _ActiveTabIndicator(
                        indicatorKey: ValueKey('${widget.id}-active-$tab'),
                        color: colors.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(ThemeData theme, T tab, String label, double activation) {
    final colors = theme.colorScheme;
    final color = activation >= 0.999
        ? colors.onSurface
        : activation <= 0.001
            ? colors.onSurfaceVariant
            : Color.lerp(colors.onSurfaceVariant, colors.onSurface, activation);
    final weight = activation >= 0.999
        ? FontWeight.w700
        : activation <= 0.001
            ? FontWeight.w500
            : FontWeight.lerp(FontWeight.w500, FontWeight.w700, activation);
    final text = SafeEmojiText(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(
        fontWeight: weight,
        color: color,
      ),
    );
    return Padding(
      padding: EdgeInsets.only(
        bottom: TopBarMetrics.of(context).tabLabelBottomInset,
      ),
      child: widget.labelBuilder?.call(tab, text) ?? text,
    );
  }
}

class _ActiveTabIndicator extends StatelessWidget {
  const _ActiveTabIndicator({
    required this.indicatorKey,
    required this.color,
  });

  final ValueKey<String> indicatorKey;
  final Color color;

  static const _radius = BorderRadius.all(Radius.circular(2));

  @override
  Widget build(BuildContext context) => Container(
        key: indicatorKey,
        width: 24,
        height: 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: _radius,
        ),
      );
}
