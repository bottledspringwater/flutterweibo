import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../feed/home_boards.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../messages/messages_api.dart';
import '../messages/notifications/notification_settings.dart';
import '../messages/notifications/weibo_notification_preferences.dart';
import '../messages/unread_counts.dart';
import '../profile/profile_api.dart';
import '../profile/subscription_store.dart';
import '../reading/reading_position.dart';
import '../reading/reading_store.dart';
import '../settings/official_blocking.dart';
import '../ui/app_ui.dart';
import '../ui/responsive_reading_layout.dart';
import '../update/app_updater.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import 'glass_bottom_navigation.dart';
import 'home_board_navigation.dart';
import 'scroll_chrome_scaffold.dart';
import 'shell/adaptive_shell_rail.dart';
import 'shell/client_shell_controller.dart';
import 'shell/client_shell_preferences.dart';
import 'shell/shell_home_tab.dart';
import 'shell/shell_me_tab.dart';
import 'shell/shell_messages_tab.dart';
import 'shell/shell_settings_page.dart';
import 'shell/shell_support_widgets.dart';
import 'tab_page_controller.dart';

export 'shell/client_shell_preferences.dart';
export 'shell/shell_support_widgets.dart' show PlannedPage;

class ClientShell extends StatefulWidget {
  static double homeFeedTopInsetOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeFeedTopInset>()?.value ??
      0;

  static double homeFeedBottomInsetOf(BuildContext context) {
    final paddingBottom = MediaQuery.paddingOf(context).bottom;
    if (!AdaptiveShellLayoutScope.hasBottomBarOf(context)) {
      return paddingBottom;
    }
    return math.max(
      paddingBottom,
      GlassBottomNavigation.effectiveHeightOf(
        context,
        useViewPadding: true,
        nativeCornerRadiusDp:
            AdaptiveShellLayoutScope.displayCornerRadiusDpOf(context),
      ),
    );
  }

  const ClientShell(
      {super.key,
      this.appUpdater,
      required this.feedBuilder,
      required this.onFeedSelected,
      required this.accountStatus,
      this.accountRestoring = false,
      this.accountUnavailable = false,
      this.onRetryVerify,
      required this.authenticated,
      required this.onLogin,
      required this.onSearch,
      required this.onProfile,
      required this.onClearSession,
      this.accountName,
      this.accountProfile,
      this.defaultHomeFeed,
      this.boards = homeBoards,
      this.homeFeedOwner,
      this.homeBoardCatalogPending = false,
      this.homeNavigationRequest = 0,
      this.navigationRequest,
      this.homeFeedSessionRevision = 0,
      this.themeMode = ThemeMode.system,
      this.onThemeChanged,
      this.pureBlackDark = false,
      this.onPureBlackChanged,
      this.onMessages,
      this.onMarkNotificationsRead,
      this.onNotificationSettings,
      this.onOpenSetupWizard,
      this.onOfficialSettings,
      this.onEditProfile,
      this.officialBlocking,
      this.backgroundNotifications,
      this.onClearSearchHistory,
      this.onMentions,
      this.chatsBuilder,
      this.notificationFeedBuilder,
      this.unread = const UnreadCounts(),
      this.notificationPreferences,
      this.preferences,
      this.onAccountLibrary,
      this.onOfflineLibrary,
      this.timelinePageLimit,
      this.onRestoreTimelinePageLimit,
      this.backupSubscriptions,
      this.backupSessionGeneration,
      this.readingStore,
      this.onPeople,
      this.onFollowGroups,
      this.onBoardPanelOpened,
      this.onSubscriptions,
      this.onCompose,
      this.onNewPost,
      this.onSwitchAccount,
      this.onRefreshPage,
      this.onExitApp,
      this.accountPageBuilder,
      this.searchBuilder});

  /// Builds the signed-in user's unified profile for the 「我的」 destination.
  /// It owns its top bar and receives the shell's scroll controller and
  /// settings action.
  final Widget Function(BuildContext context, ScrollController scroll,
      VoidCallback openSettings)? accountPageBuilder;
  final Widget Function(BuildContext, TabPageController, bool showHotSearch)?
      searchBuilder;
  final ValueChanged<MessageKind>? onMessages;
  final Future<bool?> Function()? onMarkNotificationsRead;
  final VoidCallback? onMentions,
      onNotificationSettings,
      onOpenSetupWizard,
      onOfficialSettings,
      onEditProfile;
  final OfficialBlockingSettings? officialBlocking;
  final NotificationSettings? backgroundNotifications;
  final Future<void> Function()? onClearSearchHistory;
  final VoidCallback? onFollowGroups;
  final VoidCallback? onBoardPanelOpened;
  final Widget Function(
    BuildContext context,
    ScrollController? scroll,
    List<Widget> leadingItems,
  )? chatsBuilder;
  final Widget Function(
    BuildContext context,
    MessageKind kind,
    ScrollController scroll,
    int category,
  )? notificationFeedBuilder;
  final UnreadCounts unread;
  final WeiboNotificationPreferences? notificationPreferences;
  final ClientShellPreferences? preferences;
  final VoidCallback? onOfflineLibrary;
  final ValueNotifier<int>? timelinePageLimit;
  final Future<void> Function(int)? onRestoreTimelinePageLimit;
  final SubscriptionStore? backupSubscriptions;
  final int Function()? backupSessionGeneration;
  final ReadingStore? readingStore;
  final VoidCallback? onAccountLibrary, onPeople, onCompose;

  /// Opens the composer and reports whether it closed empty without sending.
  final Future<bool> Function()? onNewPost;
  final VoidCallback? onSwitchAccount;
  final VoidCallback? onSubscriptions;
  final Widget Function(int index, ScrollController scroll) feedBuilder;
  final Future<void> Function(int? activeFeed)? onRefreshPage;
  final Future<void> Function()? onExitApp;
  final ValueChanged<int?> onFeedSelected;
  final Object accountStatus;
  final bool accountRestoring, accountUnavailable;
  final VoidCallback? onRetryVerify;
  final String? accountName;
  final UserProfile? accountProfile;
  final int? defaultHomeFeed;
  final Map<int, HomeBoard> boards;
  final String? homeFeedOwner;
  final bool homeBoardCatalogPending;
  final int homeNavigationRequest, homeFeedSessionRevision;
  final ShellNavigationRequest? navigationRequest;
  final bool authenticated;
  final AppUpdateController? appUpdater;
  final VoidCallback onLogin, onProfile;
  final void Function(String query, bool showHotSearch) onSearch;
  final Future<void> Function() onClearSession;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode)? onThemeChanged;
  final bool pureBlackDark;
  final Future<void> Function(bool)? onPureBlackChanged;
  @override
  State<ClientShell> createState() => _ClientShellState();
}

class _ClientShellState extends State<ClientShell> with RestorationMixin {
  late final ClientShellController controller;

  @override
  void initState() {
    super.initState();
    controller = ClientShellController(this, setState)..initialize();
  }

  @override
  String get restorationId => 'client_shell';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    controller.resetExitBack();
    registerForRestoration(controller.restoredDestination, 'destination');
    controller.restore(initialRestore);
  }

  @override
  void didUpdateWidget(ClientShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    controller.update(oldWidget);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => controller.buildShell(context);
}

extension _ShellView on ClientShellController {
  bool _usesOuterBar(ShellPage page) => switch (page) {
        ShellPage.search => widget.searchBuilder == null,
        ShellPage.account => !embeddedAccount,
        _ => true,
      };

  Widget _searchBody() => TickerMode(
        enabled: currentDestination == ShellPage.search,
        child: !visitedPages.contains(ShellPage.search)
            ? const SizedBox.shrink()
            : AppRefreshSlot(
                controller: searchRefreshController,
                child: Builder(
                  builder: (context) =>
                      widget.searchBuilder?.call(
                        context,
                        searchTab,
                        optionEnabled(NavigationOption.searchHotFeed),
                      ) ??
                      const SizedBox.shrink(),
                ),
              ),
      );

  bool get _showMessagesBadge =>
      widget.unread.hasInteractions || widget.unread.hasChatsUnread;

  Widget _unreadIcon(IconData icon, bool show) =>
      AppUnreadBadge(isLabelVisible: show, child: Icon(icon));

  Widget _bottomNavigation(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final showMessagesBadge = _showMessagesBadge;
    final items = <(ShellPage?, NavigationDestination, VoidCallback)>[
      (
        ShellPage.home,
        NavigationDestination(
          icon: const Icon(Icons.home_outlined),
          selectedIcon: const Icon(Icons.home),
          label: ui(context, Copy.home),
        ),
        () => onBottomTap(ShellPage.home),
      ),
      (
        widget.searchBuilder == null ? null : ShellPage.search,
        NavigationDestination(
          icon: const Icon(Icons.search),
          selectedIcon: const Icon(Icons.search_rounded),
          label: ui(context, Copy.search),
        ),
        openSearch,
      ),
      (
        null,
        NavigationDestination(
          icon: const Icon(Icons.add),
          selectedIcon: const Icon(Icons.add_circle),
          label: strings.bottomCompose,
        ),
        () => unawaited(openNewPost(longPress: false)),
      ),
      (
        ShellPage.messages,
        NavigationDestination(
          icon: _unreadIcon(Icons.notifications_outlined, showMessagesBadge),
          selectedIcon: _unreadIcon(Icons.notifications, showMessagesBadge),
          label: strings.bottomNotifications,
        ),
        () => onBottomTap(ShellPage.messages),
      ),
      (
        ShellPage.account,
        NavigationDestination(
          icon: _unreadIcon(
              Icons.person_outline, (widget.unread.followers ?? 0) > 0),
          selectedIcon:
              _unreadIcon(Icons.person, (widget.unread.followers ?? 0) > 0),
          label: ui(context, Copy.me),
        ),
        () => onBottomTap(ShellPage.account),
      ),
    ];
    final selectedIndex = switch (currentDestination) {
      ShellPage.search => 1,
      ShellPage.messages => 3,
      ShellPage.account => 4,
      _ => 0,
    };
    return GlassBottomNavigation(
      destinations: [for (final item in items) item.$2],
      selectedIndex: selectedIndex,
      onLongPress: {
        if (composeGuard.value)
          2: () => unawaited(openNewPost(longPress: true)),
      },
      onLongPressShortTap: {
        if (composeGuard.value)
          2: () => showAppToast(
              context, shellStrings(context).longPressToComposeHint),
      },
      onDestinationSelected: (index) {
        if (items[index].$1 == null) cancelBottomTap();
        items[index].$3();
      },
    );
  }

  Widget _adaptiveRail(BuildContext context) => AdaptiveShellRail(
        selectedDestination: currentDestination,
        showMessagesBadge: _showMessagesBadge,
        showFollowersBadge: (widget.unread.followers ?? 0) > 0,
        composeLongPressOnly: composeGuard.value,
        onSelectDestination: onBottomTap,
        onOpenSearch: () {
          cancelBottomTap();
          openSearch();
        },
        onComposeTap: () {
          cancelBottomTap();
          unawaited(openNewPost(longPress: false));
        },
        onComposeLongPress: composeGuard.value
            ? () {
                cancelBottomTap();
                unawaited(openNewPost(longPress: true));
              }
            : null,
        onComposeShortTapHint: () {
          cancelBottomTap();
          showAppToast(context, shellStrings(context).longPressToComposeHint);
        },
      );

  PreferredSizeWidget? _shellAppBar(
    BuildContext context, {
    required bool hasOuterBar,
    required bool messages,
    required bool home,
    required Set<NavigationOption> options,
  }) {
    if (!hasOuterBar) return null;
    final metrics = TopBarMetrics.of(context);
    final barHeight = metrics.outerToolbarHeight;
    return PreferredSize(
      preferredSize: Size.fromHeight(barHeight),
      child: Builder(
        builder: (context) => GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          onTap: options.contains(NavigationOption.bannerTop) &&
                  !showBoardPanel
              ? scrollToTop
              : null,
          child: messages
              ? notificationTopBar(context)
              : home
                  ? homeTopBar(context)
                  : AppPageBar(
                      allowGlass: false,
                      showBottomDivider: false,
                      toolbarHeight: barHeight,
                      topPullUp: metrics.topPullUp,
                      automaticallyImplyLeading: false,
                      title: Text(
                        currentDestination == ShellPage.account
                            ? (widget.authenticated
                                    ? accountDisplayName
                                    : null) ??
                                ui(context, Copy.me)
                            : ui(context, Copy.notifications),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        key: ValueKey(currentDestination),
                      ),
                      actions: [
                        if (messages)
                          if (markAllReadAction(context) case final a?)
                            a,
                        if (currentDestination == ShellPage.account)
                          IconButton(
                            tooltip: ui(context, Copy.settings),
                            onPressed: openSettings,
                            icon: const Icon(Icons.settings_outlined),
                          ),
                      ],
                    ),
        ),
      ),
    );
  }

  Widget buildShell(BuildContext context) => ListenableBuilder(
        listenable: appearance,
        builder: (context, _) {
          final options = navigationOptions.value;
          final hideBars = barsHidden &&
              currentDestination == ShellPage.home &&
              options.contains(NavigationOption.hideBarsOnScroll);
          final home = currentDestination == ShellPage.home;
          final glassEnabled = HomeStyleTopBar.usesGlass(context);
          final messages = currentDestination == ShellPage.messages;
          final deviceInsets = MediaQuery.of(context);
          final barHeight = TopBarMetrics.of(context).outerToolbarHeight;
    final width = deviceInsets.size.width;
    final useRail = width >= kAdaptiveRailBreakpoint;
    final useMasterDetail = width >= kMasterDetailBreakpoint;
    final hasOuterBar = _usesOuterBar(currentDestination);
    Widget buildWorkspace(BuildContext innerContext) => PopScope<void>(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !DetailPaneScope.maybeHandleBack(innerContext)) {
              handleRootBack();
            }
          },
          child: StatusBarScrollToTop(
            controller: () => activeDestinationScroll,
            canScroll: () => !showBoardPanel,
            child: ScrollChromeScaffold(
              hidden: hideBars,
              scope: currentPageId,
              extendBody: true,
              extendBodyBehindAppBar: true,
              appBar: _shellAppBar(context,
                  hasOuterBar: hasOuterBar,
                  messages: messages,
                  home: home,
                  options: options),
                    body: SafeArea(
                        top: false,
                        bottom: false,
                        child: Builder(builder: (context) {
                          final insets = MediaQuery.of(context);
                          final top = deviceInsets.padding.top + barHeight;
                          Widget root(ShellPage page, Widget child) {
                            if (page == ShellPage.home) {
                              return Padding(
                                padding: EdgeInsets.only(
                                    top: glassEnabled
                                        ? 0
                                        : deviceInsets.padding.top),
                                child: MediaQuery.removePadding(
                                  context: context,
                                  removeTop: true,
                                  child: HomeFeedTopInset(
                                    value: glassEnabled ? top : barHeight,
                                    child: child,
                                  ),
                                ),
                              );
                            }
                            if (page == ShellPage.messages && glassEnabled) {
                              return MediaQuery(
                                data: insets.copyWith(
                                  padding: insets.padding.copyWith(top: top),
                                  viewPadding: insets.viewPadding.copyWith(
                                      top: deviceInsets.viewPadding.top),
                                ),
                                child: child,
                              );
                            }
                            if (_usesOuterBar(page)) {
                              return Padding(
                                padding: EdgeInsets.only(top: top),
                                child: MediaQuery.removePadding(
                                    context: context,
                                    removeTop: true,
                                    child: child),
                              );
                            }
                            // Embedded bars own their status-bar inset.
                            return MediaQuery(
                              data: insets.copyWith(
                                padding: insets.padding
                                    .copyWith(top: deviceInsets.padding.top),
                                viewPadding: insets.viewPadding.copyWith(
                                    top: deviceInsets.viewPadding.top),
                              ),
                              child: child,
                            );
                          }

                          return BottomTabTapGuardScope(
                              onReturnToReading: onReturnToReadingTapped,
                              child: Stack(fit: StackFit.expand, children: [
                                ExcludeSemantics(
                                  excluding: showBoardPanel,
                                  child: IndexedStack(
                                      sizing: StackFit.expand,
                                      index: currentDestination.index,
                                      children: [
                                        root(ShellPage.home, homeBody()),
                                        root(
                                            ShellPage.messages,
                                            TickerMode(
                                              enabled: messages,
                                              child: notificationBody(),
                                            )),
                                        root(ShellPage.account, meTab()),
                                        root(ShellPage.search, _searchBody()),
                                      ]),
                                ),
                                if ((glassEnabled && (home || messages)) ||
                                    (home &&
                                        options.contains(
                                            NavigationOption.hideBarsOnScroll)))
                                  statusBarScrim(deviceInsets),
                                if (refreshingPage == currentPageId)
                                  Positioned(
                                    top: hasOuterBar ? top : 0,
                                    left: 0,
                                    right: 0,
                                    child: const IgnorePointer(
                                        child: LinearProgressIndicator(
                                            minHeight: 2)),
                                  ),
                              ]));
                        })),
                    bottomNavigationBar:
                        useRail ? null : _bottomNavigation(context),
                  )));
          final workspace = MasterDetailPostWorkspace(
              enabled: useMasterDetail, child: Builder(builder: buildWorkspace));
          final shellChild = !useRail
              ? workspace
              : Row(children: [
                  _adaptiveRail(context),
                  const VerticalDivider(width: 1, thickness: 1),
                  Expanded(
                    child: MediaQuery.removePadding(
                        context: context, removeLeft: true, child: workspace),
                  ),
                ]);
          return ValueListenableBuilder<double?>(
            valueListenable: DisplayCornerRadius.listenable,
            child: shellChild,
            builder: (_, cornerRadiusDp, child) => AdaptiveShellLayoutScope(
              hasBottomBar: !useRail,
              displayCornerRadiusDp: cornerRadiusDp,
              child: child!,
            ),
          );
        },
      );
}
