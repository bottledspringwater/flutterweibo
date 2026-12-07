import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassAccessibilityData;
import 'package:material_ui/material_ui.dart';

import '../feed/home_boards.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';

import '../ui/app_ui.dart';
import '../ui/app_glass.dart';
import 'home_top_bar_glass_settings.dart';
import '../ui/app_theme_data.dart' show appDividerThickness;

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
  });

  final List<HomeBoard> boards;
  final String selected;
  final GlobalKey selectedTabKey;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => HomeStyleTabs<String>(
        id: 'home',
        labels: {
          for (final board in boards) board.key: homeBoardLabel(context, board)
        },
        selected: selected,
        selectedTabKey: selectedTabKey,
        onSelected: onSelected,
      );
}

class HomeStyleTabs<T> extends StatelessWidget {
  const HomeStyleTabs({
    super.key,
    required this.id,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.selectedTabKey,
    this.labelBuilder,
    this.compact = false,
  });

  final String id;
  final Map<T, String> labels;
  final T selected;
  final ValueChanged<T> onSelected;
  final GlobalKey? selectedTabKey;
  final Widget Function(T tab, Widget label)? labelBuilder;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SizedBox(
      height: kToolbarHeight,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(key: tab, value: label) in labels.entries)
              Semantics(
                key: ValueKey('$id-tab-$tab'),
                button: true,
                selected: tab == selected,
                child: AppPressable(
                  key: tab == selected ? selectedTabKey : null,
                  onPressed: () => onSelected(tab),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                        minWidth: compact ? 60 : 64, maxWidth: 168),
                    child: Padding(
                      padding:
                          EdgeInsets.symmetric(horizontal: compact ? 9 : 13),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          _label(theme, tab, label),
                          if (tab == selected)
                            Positioned(
                              bottom: 1,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  key: ValueKey('$id-active-$tab'),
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
              ),
          ],
        ),
      ),
    );
  }

  Widget _label(ThemeData theme, T tab, String label) {
    final active = tab == selected;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(
        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        color: active
            ? theme.colorScheme.onSurface
            : theme.colorScheme.onSurfaceVariant,
      ),
    );
    return labelBuilder?.call(tab, text) ?? text;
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
      !GlassAccessibilityData.of(context).reduceTransparency &&
      !appGlassReduceMotion(context);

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

  static const _tileRadius = BorderRadius.all(Radius.circular(12));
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
      color: colors.surface,
      elevation: 5,
      shadowColor: colors.shadow.withValues(alpha: .24),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
        side: BorderSide(
            color: colors.outlineVariant, width: appDividerThickness),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(
                child: Text(strings.homeBoardsTitle,
                    style: theme.textTheme.titleMedium),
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
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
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
          child: Text(title,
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
                  child: Text(homeBoardLabel(context, board),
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
        Row(children: [
          for (var column = 0; column < columns; column++) ...[
            if (column > 0) const SizedBox(width: _tileGap),
            Expanded(
              child: start + column < boards.length
                  ? _tile(context, boards[start + column])
                  : const SizedBox.shrink(),
            ),
          ],
        ]),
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
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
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
                child: Text(
                  homeBoardLabel(context, board),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: foreground,
                    fontWeight: isSelected ? FontWeight.w600 : null,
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
