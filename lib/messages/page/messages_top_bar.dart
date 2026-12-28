import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import '../../l10n/app_localizations.dart';
import '../../navigation/home_board_navigation.dart';
import '../../navigation/tab_swipe_pages.dart';
import '../../l10n/ui_text.dart';
import 'package:material_ui/material_ui.dart';
import '../../ui/top_bar_metrics.dart';
import '../messages_api.dart';
import '../notification_category_selector.dart';

/// The shell owns the selected inbox, keeping its state across destinations.
class MessagesTopBar extends StatelessWidget implements PreferredSizeWidget {
  const MessagesTopBar({
    super.key,
    required this.selected,
    required this.hasChats,
    required this.category,
    required this.onSelected,
    this.onDoubleTapSelected,
    required this.onCategoryChanged,
    required this.labelBuilder,
    this.selectedTabKey,
    this.markAllReadAction,
    this.markingAllRead = false,
    this.page,
    this.toolbarHeight,
  });

  final double? toolbarHeight;
  final MessageKind? selected;
  final bool hasChats;
  final int category;
  final ValueChanged<MessageKind?> onSelected;
  final VoidCallback? onDoubleTapSelected;
  final ValueChanged<int> onCategoryChanged;
  final Widget Function(MessageKind?, Widget) labelBuilder;
  final GlobalKey? selectedTabKey;
  final Widget? markAllReadAction;
  final bool markingAllRead;
  final ValueListenable<double?>? page;

  static const _noActionNarrowPad = EdgeInsetsDirectional.only(end: 4);
  static const _noActionWidePad = EdgeInsetsDirectional.only(end: 8);
  static const _markActionNarrowPad = EdgeInsetsDirectional.only(end: 2);
  static const _markActionWidePad = EdgeInsetsDirectional.only(end: 4);

  @override
  Size get preferredSize =>
      Size.fromHeight(toolbarHeight ?? TopBarMetrics.fromDispatcher().outerToolbarHeight);

  Widget _categorySelector(
    MessageKind kind, {
    required double width,
    required bool narrow,
    required bool hasMarkAction,
  }) {
    final selector = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: narrow
            ? (hasMarkAction ? 96 : 112)
            : (width * .28).clamp(88.0, 128.0),
      ),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: NotificationCategorySelector(
          key: ValueKey(kind),
          kind: kind,
          selected: category,
          onChanged: onCategoryChanged,
        ),
      ),
    );
    return hasMarkAction
        ? selector
        : Padding(
            padding: narrow ? _noActionNarrowPad : _noActionWidePad,
            child: selector,
          );
  }

  @override
  Widget build(BuildContext context) {
    final metrics = TopBarMetrics.of(context);
    final effectiveHeight = toolbarHeight ?? metrics.outerToolbarHeight;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    return LayoutBuilder(builder: (context, constraints) {
      final kind = selected;
      final width = constraints.maxWidth;
      final narrow = width <= 400;
      final hasMarkAction = markAllReadAction != null || markingAllRead;
      return HomeStyleTopBar(
        toolbarHeight: effectiveHeight,
        topPullUp: metrics.topPullUp,
        tabs: HomeStyleTabs<MessageKind?>(
          id: 'messages',
          compact: narrow,
          selected: kind,
          selectedTabKey: selectedTabKey,
          page: page,
          labels: {
            if (hasChats) null: strings.chatTab,
            MessageKind.reposts: ui(context, Copy.mentions),
            MessageKind.comments: ui(context, Copy.comment),
            MessageKind.likes: ui(context, Copy.likes),
          },
          labelBuilder: labelBuilder,
          onSelected: onSelected,
          onDoubleTapSelected: onDoubleTapSelected,
        ),
        actions: [
          if (kind != null && kind != MessageKind.likes)
            _categorySelector(
              kind,
              width: width,
              narrow: narrow,
              hasMarkAction: hasMarkAction,
            ),
          if (hasMarkAction)
            Padding(
              padding: narrow ? _markActionNarrowPad : _markActionWidePad,
              child: _MarkAllReadActionHost(
                action: markAllReadAction,
                busy: markingAllRead,
                compact: narrow,
              ),
            ),
        ],
      );
    });
  }
}

class _MarkAllReadActionHost extends StatefulWidget {
  const _MarkAllReadActionHost({
    required this.action,
    required this.busy,
    required this.compact,
  });

  final Widget? action;
  final bool busy;
  final bool compact;

  @override
  State<_MarkAllReadActionHost> createState() => _MarkAllReadActionHostState();
}

class _MarkAllReadActionHostState extends State<_MarkAllReadActionHost> {
  static final _compactActionTheme = IconButtonThemeData(
    style: IconButton.styleFrom(
      padding: const EdgeInsets.all(6),
      minimumSize: const Size(34, 34),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    ),
  );

  bool _inFlight = false;

  void _invoke(VoidCallback callback) {
    if (_inFlight) return;
    final Object? result = (callback as dynamic)();
    if (result is Future) {
      setState(() => _inFlight = true);
      unawaited(result.whenComplete(() {
        if (mounted) setState(() => _inFlight = false);
      }));
    }
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final iconButton = action is IconButton ? action : null;
    final clearing = widget.busy ||
        _inFlight ||
        (iconButton != null && iconButton.onPressed == null);
    const spinner = SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
    Widget built;
    if (iconButton != null) {
      final originalOnPressed = iconButton.onPressed;
      built = IconButton(
        key: iconButton.key,
        tooltip: iconButton.tooltip,
        style: iconButton.style,
        onPressed: clearing || originalOnPressed == null
            ? null
            : () => _invoke(originalOnPressed),
        icon: clearing ? spinner : iconButton.icon,
      );
    } else if (clearing) {
      built = const IconButton(
        onPressed: null,
        icon: spinner,
      );
    } else {
      built = action!;
    }
    if (!widget.compact) return built;
    return IconButtonTheme(
      data: _compactActionTheme,
      child: built,
    );
  }
}

class MessagesTabPages extends StatelessWidget {
  const MessagesTabPages({
    super.key,
    required this.selected,
    required this.hasChats,
    required this.swipeEnabled,
    required this.onSelected,
    required this.pageBuilder,
    this.pageProgress,
  });

  static const _allTabs = <MessageKind?>[null, ...MessageKind.values];
  static const _kindTabs = <MessageKind?>[...MessageKind.values];

  final MessageKind? selected;
  final bool hasChats, swipeEnabled;
  final ValueChanged<MessageKind?> onSelected;
  final Widget Function(BuildContext, MessageKind?) pageBuilder;
  final ValueNotifier<double?>? pageProgress;

  @override
  Widget build(BuildContext context) => SwipeableTabPages<MessageKind?>(
        key: const ValueKey('messages-tab-pages'),
        tabs: hasChats ? _allTabs : _kindTabs,
        selected: selected,
        swipeEnabled: swipeEnabled,
        onSelected: onSelected,
        pageBuilder: pageBuilder,
        pageProgress: pageProgress,
      );
}
