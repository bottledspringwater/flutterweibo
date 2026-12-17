import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassQuality;
import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../feed/feed_refresh_settings.dart';
import '../feed/home_boards.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';

import '../ui/app_theme_data.dart' show appInputRadius;
import '../ui/app_ui.dart';
import '../ui/app_glass.dart';
import 'home_top_bar_glass_settings.dart';
import 'top_tab_double_tap_settings.dart';

class SnappyPageScrollPhysics extends PageScrollPhysics {
  const SnappyPageScrollPhysics({super.parent});

  static final SpringDescription defaultSpring =
      SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 620.0,
    ratio: 1.0,
  );

  @override
  SnappyPageScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      SnappyPageScrollPhysics(parent: buildParent(ancestor));

  @override
  SpringDescription get spring => defaultSpring;
}

const snappySpringDuration = Duration(milliseconds: 260);
const snappySpringCurve = SnappySpringCurve();

class SnappySpringCurve extends Curve {
  const SnappySpringCurve();

  static final _simulation =
      SpringSimulation(SnappyPageScrollPhysics.defaultSpring, 0.0, 1.0, 0.0);

  @override
  double transformInternal(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    return _simulation
        .x(t * (snappySpringDuration.inMilliseconds / 1000.0))
        .clamp(0.0, 1.0);
  }
}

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
  final _rowKey = GlobalKey();
  final _tabKeys = <T, GlobalKey>{};
  T? _lastTappedTab;
  DateTime? _lastTapAt;

  GlobalKey _tabKeyFor(T tab) => _tabKeys.putIfAbsent(tab, GlobalKey.new);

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
  void didUpdateWidget(covariant HomeStyleTabs<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _tabKeys.removeWhere((tab, _) => !widget.labels.containsKey(tab));
    if (widget.selected != oldWidget.selected) {
      _clearLastTap();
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
    final entries = widget.labels.entries.toList(growable: false);
    final selectedIndex =
        entries.indexWhere((entry) => entry.key == widget.selected);
    final double? rawPage =
        livePage ?? (selectedIndex >= 0 ? selectedIndex.toDouble() : null);
    final double? currentPage = rawPage == null || entries.isEmpty
        ? null
        : rawPage.clamp(0.0, (entries.length - 1).toDouble());
    final isSettled = currentPage == null ||
        (currentPage - currentPage.round()).abs() < 0.001;
    final slidingCenterX = isSettled || entries.length < 2
        ? null
        : _slidingCenter(entries, currentPage);

    return SizedBox(
      height: kToolbarHeight,
      child: SingleChildScrollView(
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
                        : (1.0 - (currentPage - i).abs()).clamp(0.0, 1.0),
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
                  child: Container(
                    key: ValueKey('${widget.id}-active-sliding'),
                    width: 24,
                    height: 3,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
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
              BoxConstraints(minWidth: widget.compact ? 60 : 64, maxWidth: 168),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 9 : 13),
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
                      child: Container(
                        key: ValueKey('${widget.id}-active-$tab'),
                        width: 24,
                        height: 3,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(2),
                        ),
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
    return widget.labelBuilder?.call(tab, text) ?? text;
  }
}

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

class HomeBoardPanel extends StatelessWidget {
  const HomeBoardPanel({
    super.key,
    required this.boards,
    required this.pinned,
    required this.selected,
    required this.editing,
    required this.onToggleEditing,
    required this.onBoardPressed,
    required this.onReorder,
    this.onFollowGroups,
    this.defaultBoard,
    this.onDefaultBoard,
  });

  final List<HomeBoard> boards, pinned;
  final String selected;
  final bool editing;
  final VoidCallback onToggleEditing;
  final ValueChanged<String> onBoardPressed;
  final void Function(int, int) onReorder;
  final VoidCallback? onFollowGroups;
  final String? defaultBoard;
  final ValueChanged<String>? onDefaultBoard;

  static const _tileRadius = BorderRadius.all(Radius.circular(appInputRadius));
  static const _tileGap = 8.0;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pinnedKeys = {for (final board in pinned) board.key};
    final defaults = <HomeBoard>[];
    final groups = <HomeBoard>[];
    for (final board in boards) {
      if (pinnedKeys.contains(board.key)) continue;
      (board.isFollowingGroup ? groups : defaults).add(board);
    }

    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(children: [
              Expanded(
                child: Text(strings.homeBoardsTitle,
                    style: theme.textTheme.titleLarge),
              ),
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  backgroundColor: editing
                      ? colors.primary
                      : colors.primary.withValues(alpha: .14),
                  foregroundColor: editing ? colors.onPrimary : colors.primary,
                ),
                onPressed: onToggleEditing,
                child: Text(
                    editing ? strings.homeBoardsDone : strings.homeBoardsEdit),
              ),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (pinned.isNotEmpty) ...[
                    _section(
                      context,
                      strings.homeBoardsPinned,
                      editing
                          ? _pinnedList(context, strings)
                          : _grid(context, pinned),
                    ),
                    const SizedBox(height: 10),
                  ],
                  _section(
                    context,
                    strings.settingsFeedRefreshOrder,
                    ValueListenableBuilder<FeedRefreshOrder>(
                      valueListenable: FeedRefreshSettings.refreshOrder,
                      builder: (context, order, _) =>
                          AppSegmentedControl<FeedRefreshOrder>(
                        compact: true,
                        value: order,
                        segments: {
                          FeedRefreshOrder.newestFirst:
                              strings.feedRefreshOrderNewestFirst,
                          FeedRefreshOrder.oldestFirst:
                              strings.feedRefreshOrderOldestFirst,
                        },
                        onChanged: (picked) {
                          unawaited(
                            FeedRefreshSettings.setRefreshOrder(picked)
                                .catchError((Object _) {
                              if (context.mounted) {
                                showAppToast(
                                  context,
                                  strings.settingsSaveFailed,
                                  tone: AppToastTone.error,
                                );
                              }
                            }),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _section(context, strings.homeBoardsDefault,
                      defaults.isEmpty ? null : _grid(context, defaults)),
                  const SizedBox(height: 4),
                  _section(
                    context,
                    strings.myGroups,
                    groups.isEmpty ? null : _grid(context, groups),
                    action: !editing && onFollowGroups != null
                        ? TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: onFollowGroups,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                    child: Text(strings.followGroupsTitle)),
                                const Icon(Icons.chevron_right_rounded,
                                    size: 16),
                              ],
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title, Widget? content,
      {Widget? action}) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: SafeEmojiText(title,
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
        if (action != null)
          Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: action,
            ),
          ),
      ]),
      if (content != null) ...[
        SizedBox(height: action == null ? 6 : 2),
        content,
      ],
    ]);
  }

  Widget _pinnedList(BuildContext context, AppLocalizations strings) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ReorderableListView(
      padding: EdgeInsets.zero,
      primary: false,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorderStart: (_) => unawaited(AppHaptics.medium(context)),
      onReorderItem: (from, to) {
        if (from != to) unawaited(AppHaptics.medium(context));
        onReorder(from, to);
      },
      children: [
        for (final (index, board) in pinned.indexed)
          Padding(
            key: ValueKey('home-pin-${board.key}'),
            padding:
                EdgeInsets.only(bottom: index == pinned.length - 1 ? 0 : 4),
            child: Material(
              color: colors.surfaceContainer,
              borderRadius: _tileRadius,
              child: Row(children: [
                ReorderableDragStartListener(
                  index: index,
                  enabled: pinned.length > 1,
                  child: SizedBox(
                    width: 44,
                    height: 48,
                    child: Icon(Icons.drag_handle_rounded,
                        color: colors.onSurfaceVariant),
                  ),
                ),
                Expanded(
                  child: SafeEmojiText(homeBoardLabel(context, board),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge),
                ),
                if (onDefaultBoard != null)
                  IconButton(
                    key: ValueKey('home-default-${board.key}'),
                    tooltip: board.key == defaultBoard
                        ? strings.homeDefaultBoard
                        : strings.homeDefaultBoardSet,
                    isSelected: board.key == defaultBoard,
                    onPressed: () => onDefaultBoard!(board.key),
                    icon: const Icon(Icons.star_outline_rounded, size: 20),
                    selectedIcon: Icon(Icons.star_rounded,
                        size: 20, color: colors.primary),
                  ),
                if (pinned.length > 1)
                  IconButton(
                    tooltip: strings.homeBoardsUnpin,
                    onPressed: () => onBoardPressed(board.key),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
              ]),
            ),
          ),
      ],
    );
  }

  Widget _grid(BuildContext context, List<HomeBoard> boards) {
    const columns = 3;
    return Column(children: [
      for (var start = 0; start < boards.length; start += columns) ...[
        if (start > 0) const SizedBox(height: _tileGap),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var column = 0; column < columns; column++) ...[
                if (column > 0) const SizedBox(width: _tileGap),
                Expanded(
                  child: start + column < boards.length
                      ? _tile(context, boards[start + column])
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      ],
    ]);
  }

  Widget _tile(BuildContext context, HomeBoard board) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isSelected = !editing && board.key == selected;
    final foreground = isSelected ? colors.primary : colors.onSurface;
    return Semantics(
      key: ValueKey('home-board-${board.key}'),
      button: true,
      selected: isSelected,
      child: AppPressable(
        borderRadius: _tileRadius,
        onPressed: () => onBoardPressed(board.key),
        child: Container(
          constraints: const BoxConstraints(minHeight: 42),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: BoxDecoration(
            color: isSelected
                ? colors.primary.withValues(alpha: .14)
                : colors.surfaceContainerHighest,
            borderRadius: _tileRadius,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (editing) ...[
                Icon(Icons.add_rounded,
                    size: 14, color: colors.onSurfaceVariant),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: SafeEmojiText(
                  homeBoardLabel(context, board),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    height: 1.18,
                    color: foreground,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (!editing && board.key == defaultBoard) ...[
                const SizedBox(width: 4),
                Icon(Icons.star_rounded,
                    size: 13,
                    color: isSelected ? foreground : colors.onSurfaceVariant),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
