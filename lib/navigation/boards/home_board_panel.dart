import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/emoji/safe_emoji_text.dart';
import 'package:flutterweibo/feed/feed_refresh_settings.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/navigation/boards/home_style_tabs.dart'
    show homeBoardLabel;
import 'package:flutterweibo/ui/app_theme_data.dart' show appInputRadius;
import 'package:flutterweibo/ui/app_ui.dart';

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
  static const _headerPadding = EdgeInsets.fromLTRB(20, 0, 20, 12);
  static const _scrollPadding = EdgeInsets.fromLTRB(20, 0, 20, 12);
  static const _editButtonMinSize = Size(0, 32);
  static const _editButtonPadding = EdgeInsets.symmetric(horizontal: 14);
  static const _tileConstraints = BoxConstraints(minHeight: 42);
  static const _tilePadding = EdgeInsets.symmetric(horizontal: 6, vertical: 7);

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
            padding: _headerPadding,
            child: Row(children: [
              Expanded(
                child: Text(strings.homeBoardsTitle,
                    style: theme.textTheme.titleLarge),
              ),
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(
                  shape: const StadiumBorder(),
                  minimumSize: _editButtonMinSize,
                  padding: _editButtonPadding,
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
              padding: _scrollPadding,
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
                              minimumSize: _editButtonMinSize,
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
          constraints: _tileConstraints,
          padding: _tilePadding,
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
