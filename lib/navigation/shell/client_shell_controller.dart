import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/navigation/client_shell.dart' show ClientShell;
import 'package:flutterweibo/navigation/home_top_bar_glass_settings.dart';
import 'package:flutterweibo/navigation/shell/client_shell_helpers.dart';
import 'package:flutterweibo/navigation/shell/client_shell_preferences.dart';
import 'package:flutterweibo/navigation/shell/shell_board_controller.dart';
import 'package:flutterweibo/navigation/shell/shell_home_tab.dart';
import 'package:flutterweibo/navigation/shell/shell_messages_tab.dart';
import 'package:flutterweibo/navigation/tab_page_controller.dart';
import 'package:flutterweibo/ui/app_ui.dart';

export 'package:flutterweibo/navigation/shell/client_shell_helpers.dart';
export 'package:flutterweibo/navigation/shell/client_shell_lifecycle.dart';

/// Coordinates one mounted shell. The State owns restoration registration
/// and supplies the latest widget and context across parent rebuilds.
class ClientShellController {
  ClientShellController(this._host, this.setState);

  final State<ClientShell> _host;
  final StateSetter setState;

  ClientShell get widget => _host.widget;
  BuildContext get context => _host.context;
  bool get mounted => _host.mounted;

  late ClientShellPreferences? shellPreferences = widget.preferences;
  late Set<String>? storedPins = shellPreferences?.pinnedBoardKeys;
  late List<String> boardOrder = shellPreferences?.boardOrder ?? const [];
  late Map<String, String> defaultHomeBoards =
      shellPreferences?.defaultHomeBoards ?? {};
  late Map<String, String> lastHomeBoards =
      shellPreferences?.lastHomeBoards ?? {};
  bool awaitingDefaultBoard = false;

  String get boardOwner => widget.homeFeedOwner ?? 'guest';
  String? get savedDefaultBoard => defaultHomeBoards[boardOwner];
  String? get savedLastBoard => lastHomeBoards[boardOwner];
  String? get landingBoardKey => savedLastBoard ?? savedDefaultBoard;

  bool showBoardPanel = false;
  bool editingBoards = false;
  final boardSheetRevision = ValueNotifier<int>(0);
  BuildContext? boardSheetContext;
  final visitedFeeds = <int>{};
  final selectedTabKey = GlobalKey();
  late final homePages = PageController(
      initialPage: homeFeedIds.indexOf(currentFeed), keepPage: false);
  final homePageProgress = ValueNotifier<double?>(null);
  final selectedMessageTabKey = GlobalKey();
  final messagePageProgress = ValueNotifier<double?>(null);
  bool syncingHomePage = false;
  int homeSyncRevision = 0;
  bool animatingHomePage = false;
  int? handledNavigationRequestId;
  int? temporaryFeed;
  final visitedPages = <ShellPage>{};
  final searchTab = TabPageController();

  TabPageController? get activeTab =>
      currentDestination == ShellPage.search ? searchTab : null;

  bool isDestinationAvailable(ShellPage page) =>
      page != ShellPage.search || widget.searchBuilder != null;

  late final navigationOptions =
      ValueNotifier(widget.preferences?.savedNavigation ?? defaultNavigation);
  final editedOptions = <NavigationOption>{};
  bool navigationRestored = false;
  late final composeGuard =
      ValueNotifier(widget.preferences?.longPressToCompose ?? false);
  bool editedComposeGuard = false;
  bool showedComposeHint = false;
  bool showedBottomTapGuardHint = false;
  DateTime? lastSingleTapTopAt;
  (ShellPage, int?)? lastSingleTapTopPage;
  late final appearance = Listenable.merge([
    navigationOptions,
    composeGuard,
    HomeTopBarGlassSettings.enabled,
  ]);

  bool editedMessagesTab = false;

  late final _initialMessagesTab = ClientShellPreferences.decodeMessagesTab(
    widget.preferences?.lastMessagesTab,
    hasChats: widget.chatsBuilder != null,
  );
  late MessageKind notificationKind = _initialMessagesTab.kind;
  final feedScrolls = <int, ScrollController>{};
  ScrollController feedScroll(int id) =>
      feedScrolls.putIfAbsent(id, ScrollController.new);

  final homeRefreshControllers = <int, AppRefreshController>{};
  AppRefreshController homeRefresh(int id) =>
      homeRefreshControllers.putIfAbsent(id, AppRefreshController.new);

  final chatsRefreshController = AppRefreshController();
  final notificationRefreshControllers = {
    for (final kind in MessageKind.values) kind: AppRefreshController(),
  };
  final accountRefreshController = NestedPageRefreshController();
  final searchRefreshController = NestedPageRefreshController();
  final notificationScrolls = {
    for (final kind in MessageKind.values) kind: ScrollController(),
  };
  final chatsScroll = ScrollController();
  late bool showChats = _initialMessagesTab.showChats;
  bool openedMessages = false;
  final accountScroll = ScrollController();
  Timer? pendingBottomTap;
  (ShellPage, int?)? refreshingPage;
  Future<void> pendingPreferenceWrite = Future.value();

  static int landingFeed(ClientShell shell) =>
      shell.defaultHomeFeed ?? (shell.authenticated ? 3 : 1);

  late int currentFeed;

  bool barsHidden = false;
  double scrollTravel = 0;
  bool wheelInput = false;
  final restoredDestination = RestorableInt(ShellPage.home.index);
  DateTime? lastExitBackPressAt;
  Timer? exitBackTimer;
  bool autoRetriedAccountVerify = false;

  late final Map<MessageKind, int> notificationCategories = {
    ...?shellPreferences?.notificationCategories,
  };
  final editedNotificationCategories = <MessageKind>{};
  bool markingNotificationsRead = false;

  ShellPage get currentDestination =>
      ShellPage.values[restoredDestination.value];

  bool optionEnabled(NavigationOption option) =>
      navigationOptions.value.contains(option);

  (ShellPage, int?) get currentPageId => (
        currentDestination,
        currentDestination == ShellPage.home ? currentFeed : null,
      );

  ScrollController? get activeDestinationScroll => switch (currentDestination) {
        ShellPage.home => feedScroll(currentFeed),
        ShellPage.messages => selectedMessageTab == null
            ? chatsScroll
            : notificationScrolls[selectedMessageTab],
        ShellPage.account => accountScroll,
        ShellPage.search => searchTab.scroll,
      };

  AppRefreshController get activeRefreshController =>
      switch (currentDestination) {
        ShellPage.home => homeRefresh(currentFeed),
        ShellPage.messages => selectedMessageTab == null
            ? chatsRefreshController
            : notificationRefreshControllers[selectedMessageTab]!,
        ShellPage.account => accountRefreshController,
        ShellPage.search => searchRefreshController,
      };

  void reportFeed() {
    if (currentDestination != ShellPage.home || navigationRestored) {
      widget.onFeedSelected(
          currentDestination == ShellPage.home && !awaitingDefaultBoard
              ? currentFeed
              : null);
    }
  }

  void dispose() {
    homePages.removeListener(onHomePageScroll);
    homePageProgress.dispose();
    messagePageProgress.dispose();
    boardSheetRevision.dispose();
    boardSheetContext = null;
    resetExitBack();
    restoredDestination.dispose();
    searchTab.dispose();
    cancelBottomTap();
    navigationOptions.dispose();
    composeGuard.dispose();
    for (final scroll in feedScrolls.values) {
      scroll.dispose();
    }
    feedScrolls.clear();
    homeRefreshControllers.clear();
    for (final scroll in notificationScrolls.values) {
      scroll.dispose();
    }
    chatsScroll.dispose();
    accountScroll.dispose();
    homePages.dispose();
  }
}
