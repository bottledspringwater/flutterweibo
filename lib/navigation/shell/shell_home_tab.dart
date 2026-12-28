import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../home_board_navigation.dart';
import '../tab_swipe_settings.dart';
import 'client_shell_controller.dart';
import 'client_shell_preferences.dart';
import 'shell_board_controller.dart';
import 'shell_support_widgets.dart';

// Nested destinations can forward a shell gesture to their visible indicator.
class NestedPageRefreshController extends AppRefreshController {
  Future<void> Function()? nestedRefresh;

  @override
  void setFallback(Future<void> Function()? fallback) {
    nestedRefresh = fallback;
    super.setFallback(fallback);
  }
}

extension ShellHomeTab on ClientShellController {
  Future<void> pickDefaultHomeBoard(BuildContext context) async {
    final owner = boardOwner;
    final defaultBoard = widget.boards[defaultPinnedFeed]!.key;
    final key = await showAppActionSheet<String>(
      context,
      title: shellStrings(context).homeDefaultBoard,
      selectionFeedback: false,
      actions: [
        for (final id in pinnedFeeds)
          AppSheetAction(
            value: widget.boards[id]!.key,
            label: homeBoardLabel(context, widget.boards[id]!),
            selected: widget.boards[id]!.key == defaultBoard,
            hapticOnSelect: false,
          ),
      ],
    );
    if (mounted && boardOwner == owner && key != null) {
      setDefaultHomeBoard(key);
    }
  }

  Future<void> presentBoardSheet() async {
    try {
      await showAppBottomSheet<void>(
        context,
        builder: (sheetContext) {
          boardSheetContext = sheetContext;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * .82,
            ),
            child: ValueListenableBuilder<int>(
              valueListenable: boardSheetRevision,
              builder: (context, _, __) => HomeBoardPanel(
                key: const ValueKey('home-board-panel'),
                boards: widget.boards.values.toList(),
                pinned: [for (final id in pinnedFeeds) widget.boards[id]!],
                selected: widget.boards[currentFeed]!.key,
                editing: editingBoards,
                defaultBoard: widget.boards[defaultPinnedFeed]!.key,
                onDefaultBoard: setDefaultHomeBoard,
                onToggleEditing: () {
                  setState(() => editingBoards = !editingBoards);
                  notifyBoardSheet();
                },
                onBoardPressed: (key) =>
                    editingBoards ? toggleBoard(key) : selectHomeBoard(key),
                onReorder: reorderBoards,
                onFollowGroups:
                    widget.authenticated && widget.onFollowGroups != null
                        ? () {
                            setState(closeBoardPanel);
                            widget.onFollowGroups!();
                          }
                        : null,
              ),
            ),
          );
        },
      );
    } finally {
      boardSheetContext = null;
      if (mounted && (showBoardPanel || editingBoards)) {
        setState(() {
          showBoardPanel = false;
          editingBoards = false;
        });
      }
    }
  }

  bool _onFeedScroll(int feed, ScrollNotification notification) {
    if (currentDestination != ShellPage.home ||
        feed != currentFeed ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        ModalRoute.of(context)?.isCurrent == false ||
        !optionEnabled(NavigationOption.hideBarsOnScroll)) return false;
    if (notification is ScrollStartNotification ||
        notification is ScrollEndNotification) {
      if (!wheelInput) scrollTravel = 0;
      return false;
    }
    if (notification is! ScrollUpdateNotification) return false;
    final metrics = notification.metrics;
    if (metrics.pixels <= metrics.minScrollExtent + 1) {
      scrollTravel = 0;
      if (barsHidden) setState(() => barsHidden = false);
      return false;
    }
    // Inertial reversals and edge bounce are not a request to reveal chrome.
    if ((notification.dragDetails == null && !wheelInput) ||
        metrics.outOfRange) {
      return false;
    }
    final delta = notification.scrollDelta ?? 0;
    if (delta == 0) return false;
    scrollTravel = scrollTravel * delta < 0 ? delta : scrollTravel + delta;
    final hide = !barsHidden &&
        scrollTravel >= 32 &&
        metrics.pixels - metrics.minScrollExtent >
            TopBarMetrics.of(context).outerToolbarHeight;
    final show = barsHidden && scrollTravel <= -16;
    if (hide || show) {
      scrollTravel = 0;
      cancelBottomTap();
      setState(() => barsHidden = hide);
    }
    return false;
  }

  Widget homeBody() {
    if (!navigationRestored || awaitingDefaultBoard) {
      return const SizedBox.expand();
    }
    final ids = homeFeedIds;
    return ValueListenableBuilder<bool>(
      valueListenable: TabSwipeSettings.enabled,
      builder: (context, enabled, _) =>
          NotificationListener<ScrollEndNotification>(
        onNotification: (event) {
          if (event.metrics case PageMetrics(:final page?)
              when !syncingHomePage && event.depth == 0 && enabled) {
            final index = page.round();
            if ((page - index).abs() < .01 &&
                index >= 0 &&
                index < ids.length) {
              homePageProgress.value = index.toDouble();
              homePageChanged(index, ids);
            }
          }
          return false;
        },
        child: PageView.builder(
          key: const ValueKey('home-board-pages'),
          controller: homePages,
          physics: enabled
              ? const SnappyPageScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          itemCount: ids.length,
          findChildIndexCallback: (key) {
            final (owner, id) = (key as ValueKey<(String?, int)>).value;
            if (owner != widget.homeFeedOwner) return null;
            final index = ids.indexOf(id);
            return index < 0 ? null : index;
          },
          itemBuilder: (context, index) {
            final id = ids[index];
            final active =
                currentDestination == ShellPage.home && id == currentFeed;
            return HomeFeedPage(
              key: ValueKey((widget.homeFeedOwner, id)),
              visited: visitedFeeds.contains(id),
              child: () => TickerMode(
                enabled: active,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) =>
                      _onFeedScroll(id, notification),
                  child: Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        wheelInput = true;
                        // Scrollable resolves the signal after hit-test dispatch.
                        scheduleMicrotask(() => wheelInput = false);
                      }
                    },
                    child: AppRefreshSlot(
                      controller: homeRefresh(id),
                      child: widget.feedBuilder(id, feedScroll(id)),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _homeTabs() => HomeBoardTabs(
        boards: [for (final id in homeFeedIds) widget.boards[id]!],
        selected: widget.boards[currentFeed]!.key,
        selectedTabKey: selectedTabKey,
        onSelected: selectHomeBoard,
        onDoubleTapSelected:
            showBoardPanel ? null : () => unawaited(handleTopTabDoubleTap()),
        page: homePageProgress,
      );

  Widget homeTopBar(BuildContext context) => HomeStyleTopBar(
        topPullUp: TopBarMetrics.of(context).topPullUp,
        tabs: _homeTabs(),
        actions: [
          IconButton(
            key: const ValueKey('home-feed-menu'),
            tooltip: ui(context, Copy.switchFeed),
            onPressed: toggleBoardPanel,
            icon: Icon(showBoardPanel
                ? Icons.keyboard_arrow_up_rounded
                : Icons.keyboard_arrow_down_rounded),
          ),
        ],
      );
  Widget statusBarScrim(MediaQueryData deviceInsets) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: MediaQuery(
          data: deviceInsets,
          child: const StatusBarScrim(),
        ),
      );
}

class HomeFeedTopInset extends InheritedWidget {
  const HomeFeedTopInset({required this.value, required super.child});

  final double value;

  @override
  bool updateShouldNotify(HomeFeedTopInset previous) => previous.value != value;
}

class HomeFeedPage extends StatefulWidget {
  const HomeFeedPage({super.key, required this.visited, required this.child});

  final bool visited;
  final Widget Function() child;

  @override
  State<HomeFeedPage> createState() => _HomeFeedPageState();
}

class _HomeFeedPageState extends State<HomeFeedPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.visited;

  @override
  void didUpdateWidget(covariant HomeFeedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visited != widget.visited) updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.visited ? widget.child() : const SizedBox.expand();
  }
}
