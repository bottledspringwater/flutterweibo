import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../messages/messages_api.dart';
import '../../ui/app_ui.dart';
import '../../widgets/status_bar_scroll_to_top.dart';
import '../client_shell.dart' show ClientShell;
import '../home_top_bar_glass_settings.dart';
import '../tab_page_controller.dart';
import '../top_tab_double_tap_settings.dart';
import 'client_shell_preferences.dart';
import 'shell_board_controller.dart';
import 'shell_home_tab.dart';
import 'shell_messages_tab.dart';
import 'shell_support_widgets.dart';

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
  int? _handledNavigationRequestId;
  int? temporaryFeed;
  final visitedPages = <ShellPage>{};
  final searchTab = TabPageController();
  TabPageController? get _activeTab =>
      currentDestination == ShellPage.search ? searchTab : null;

  bool _available(ShellPage page) =>
      page != ShellPage.search || widget.searchBuilder != null;
  late final navigationOptions =
      ValueNotifier(widget.preferences?.savedNavigation ?? defaultNavigation);
  final _editedOptions = <NavigationOption>{};
  bool navigationRestored = false;
  late final composeGuard =
      ValueNotifier(widget.preferences?.longPressToCompose ?? false);
  bool _editedComposeGuard = false;
  bool _showedComposeHint = false;
  bool _showedBottomTapGuardHint = false;
  DateTime? _lastSingleTapTopAt;
  (ShellPage, int?)? _lastSingleTapTopPage;
  late final appearance = Listenable.merge([
    navigationOptions,
    composeGuard,
    HomeTopBarGlassSettings.enabled,
  ]);
  MessageKind notificationKind = MessageKind.reposts;
  final _feedScrolls = <int, ScrollController>{};
  ScrollController feedScroll(int id) =>
      _feedScrolls.putIfAbsent(id, ScrollController.new);
  final _homeRefreshControllers = <int, AppRefreshController>{};
  AppRefreshController homeRefresh(int id) =>
      _homeRefreshControllers.putIfAbsent(id, AppRefreshController.new);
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
  bool showChats = false;
  bool openedMessages = false;
  final accountScroll = ScrollController();
  Timer? _pendingBottomTap;
  (ShellPage, int?)? refreshingPage;
  Future<void> pendingPreferenceWrite = Future.value();
  static int landingFeed(ClientShell shell) =>
      shell.defaultHomeFeed ?? (shell.authenticated ? 3 : 1);
  late int currentFeed;

  bool barsHidden = false;
  double scrollTravel = 0;
  bool wheelInput = false;
  final restoredDestination = RestorableInt(ShellPage.home.index);
  DateTime? _lastExitBackPressAt;
  Timer? _exitBackTimer;
  bool _autoRetriedAccountVerify = false;

  void _maybeRetryAccountVerify() {
    if (currentDestination != ShellPage.account ||
        widget.authenticated ||
        !widget.accountUnavailable ||
        widget.accountRestoring ||
        widget.onRetryVerify == null ||
        _autoRetriedAccountVerify) return;
    _autoRetriedAccountVerify = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          currentDestination == ShellPage.account &&
          !widget.authenticated &&
          widget.accountUnavailable &&
          !widget.accountRestoring) {
        widget.onRetryVerify?.call();
      }
    });
  }

  ShellPage get currentDestination =>
      ShellPage.values[restoredDestination.value];

  void restore(bool initialRestore) {
    if (restoredDestination.value < 0 ||
        restoredDestination.value >= ShellPage.values.length ||
        (navigationRestored && !_available(currentDestination))) {
      restoredDestination.value = ShellPage.home.index;
    }
    final appliedRequest = _applyNavigationRequest(fromDidUpdateWidget: false);
    if (currentDestination == ShellPage.messages) openedMessages = true;
    visitedPages.add(currentDestination);
    _maybeRetryAccountVerify();
    if (appliedRequest) {
      _postNavigationRequest(widget.navigationRequest!.destination);
    } else if (!initialRestore) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) reportFeed();
      });
    }
  }

  void initialize() {
    resetHomeLanding();
    homePages.addListener(onHomePageScroll);
    navigationRestored = widget.preferences != null;
    if (navigationRestored) {
      syncHomePage();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) reportFeed();
      });
    } else {
      unawaited(_restorePreferences());
    }
  }

  void update(ClientShell oldWidget) {
    final needsHome = navigationRestored && !_available(currentDestination);
    final goHome =
        widget.homeNavigationRequest != oldWidget.homeNavigationRequest;
    final ownerChanged = widget.homeFeedOwner != oldWidget.homeFeedOwner;
    final sessionChanged =
        widget.homeFeedSessionRevision != oldWidget.homeFeedSessionRevision;
    final landingChanged = landingFeed(widget) != landingFeed(oldWidget);
    final catalogChanged = oldWidget.boards != widget.boards;
    final oldFeed = currentFeed;
    final wasAwaiting = awaitingDefaultBoard;
    final catalogResolved = wasAwaiting &&
        (!widget.homeBoardCatalogPending ||
            widget.boards.values.any((board) => board.key == landingBoardKey));
    if (goHome || needsHome) {
      resetExitBack();
      restoredDestination.value = ShellPage.home.index;
      visitedPages.add(ShellPage.home);
    }
    final appliedRequest = _applyNavigationRequest(fromDidUpdateWidget: true);
    // A failed retry passes through restoring before returning to unavailable.
    if (widget.authenticated ||
        oldWidget.authenticated != widget.authenticated ||
        ownerChanged ||
        (!widget.accountRestoring &&
            (!widget.accountUnavailable ||
                (!oldWidget.accountRestoring &&
                    oldWidget.accountStatus != widget.accountStatus)))) {
      _autoRetriedAccountVerify = false;
    }
    _maybeRetryAccountVerify();
    if (ownerChanged) {
      visitedFeeds.clear();
      _homeRefreshControllers.clear();
      chatsRefreshController.reset();
      for (final controller in notificationRefreshControllers.values) {
        controller.reset();
      }
      accountRefreshController.reset();
      searchRefreshController.reset();
    }
    if (catalogChanged) {
      visitedFeeds.removeWhere((id) => !widget.boards.containsKey(id));
      _homeRefreshControllers
          .removeWhere((id, _) => !widget.boards.containsKey(id));
    }
    if (goHome ||
        ownerChanged ||
        landingChanged ||
        catalogResolved ||
        !homeFeedIds.contains(currentFeed)) {
      cancelBottomTap();
      // didUpdateWidget runs during build: never pop the sheet route here.
      closeBoardPanel(deferSheet: true);
      resetHomeLanding();
    }
    if (catalogChanged || oldFeed != currentFeed || ownerChanged || goHome) {
      syncHomePage();
    }
    if (catalogChanged ||
        ownerChanged ||
        widget.authenticated != oldWidget.authenticated) {
      // Sibling-route ValueListenableBuilders must not rebuild mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && boardSheetContext != null) notifyBoardSheet();
      });
    }
    if (appliedRequest) {
      _postNavigationRequest(widget.navigationRequest!.destination);
    } else if (oldFeed != currentFeed ||
        needsHome ||
        goHome ||
        ownerChanged ||
        wasAwaiting != awaitingDefaultBoard ||
        sessionChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) reportFeed();
      });
    }
  }

  Future<void> _restorePreferences() async {
    final preferences = await ClientShellPreferences.load();
    if (!mounted) return;
    final savedOptions = preferences.savedNavigation;
    final next = {
      for (final option in NavigationOption.values)
        if (_editedOptions.contains(option)
            ? optionEnabled(option)
            : savedOptions.contains(option))
          option,
    };
    _applyOptions(next);
    if (!_editedComposeGuard) {
      composeGuard.value = preferences.longPressToCompose;
    }
    setState(() {
      navigationRestored = true;
      shellPreferences = preferences;
      boardOrder = preferences.boardOrder;
      storedPins = preferences.pinnedBoardKeys;
      defaultHomeBoards = preferences.defaultHomeBoards;
      lastHomeBoards = preferences.lastHomeBoards;
      for (final entry in preferences.notificationCategories.entries) {
        if (!_editedNotificationCategories.contains(entry.key)) {
          notificationCategories[entry.key] = entry.value;
        }
      }
      visitedFeeds.clear();
      resetHomeLanding();
    });
    syncHomePage();
    notifyBoardSheet();
    reportFeed();
  }

  void setNavigationOption(NavigationOption option, bool enabled) {
    _updateNavigationOption(option, enabled);
    _savePreference(option.storageKey, '$enabled',
        isCurrent: () => optionEnabled(option) == enabled);
  }

  void _updateNavigationOption(NavigationOption option, bool enabled) {
    _editedOptions.add(option);
    if (option == NavigationOption.hideBarsOnScroll) {
      barsHidden = false;
      scrollTravel = 0;
    }
    cancelBottomTap();
    final next = {...navigationOptions.value};
    if (enabled) {
      next.add(option);
    } else {
      next.remove(option);
    }
    _applyOptions(next);
  }

  void _savePreference(String key, String value,
      {required bool Function() isCurrent}) {
    widget.preferences?.remember(key, value);
    pendingPreferenceWrite = pendingPreferenceWrite.then((_) async {
      try {
        await ClientShellPreferences.persist(key, value);
      } catch (_) {
        if (mounted && isCurrent()) {
          showAppToast(
              context, ui(context, Copy.couldNotSaveSettingsChangesApplyUntil),
              tone: AppToastTone.error);
        }
      }
    });
  }

  void _applyOptions(Set<NavigationOption> options) {
    navigationOptions.value = options;
    if (!_available(currentDestination)) _select(ShellPage.home);
  }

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

  AppRefreshController get _activeRefreshController =>
      switch (currentDestination) {
        ShellPage.home => homeRefresh(currentFeed),
        ShellPage.messages => selectedMessageTab == null
            ? chatsRefreshController
            : notificationRefreshControllers[selectedMessageTab]!,
        ShellPage.account => accountRefreshController,
        ShellPage.search => searchRefreshController,
      };

  Future<void> handleTopTabDoubleTap() => performTopTabDoubleTap(
        scroll: activeDestinationScroll,
        scrollToTop: _scrollToTopAsync,
        onRefresh: _refreshPage,
      );

  void scrollToTop() => scrollControllerToTop(activeDestinationScroll);

  Future<void> _scrollToTopAsync() =>
      scrollControllerToTopAsync(activeDestinationScroll);

  void cancelBottomTap() {
    _pendingBottomTap?.cancel();
    _pendingBottomTap = null;
  }

  void _recordSingleTapScrollToTop() {
    if (optionEnabled(NavigationOption.bottomDoubleTapTopOnly)) return;
    _lastSingleTapTopAt = clock.now();
    _lastSingleTapTopPage = currentPageId;
  }

  void onReturnToReadingTapped() {
    final tappedAt = _lastSingleTapTopAt;
    final tappedPage = _lastSingleTapTopPage;
    _lastSingleTapTopAt = null;
    _lastSingleTapTopPage = null;
    if (tappedAt == null ||
        tappedPage != currentPageId ||
        optionEnabled(NavigationOption.bottomDoubleTapTopOnly) ||
        _showedBottomTapGuardHint ||
        clock.now().difference(tappedAt) > const Duration(seconds: 3) ||
        !mounted) {
      return;
    }
    _showedBottomTapGuardHint = true;
    final strings = shellStrings(context);
    showAppToast(
      context,
      strings.bottomTabTopAccidentalTap,
      actionLabel: strings.bottomTabTopGuardSwitch,
      persist: false,
      onAction: () {
        if (!mounted) return;
        setNavigationOption(NavigationOption.bottomDoubleTapTopOnly, true);
        showAppToast(
          context,
          strings.settingsEnabled,
          tone: AppToastTone.success,
        );
      },
    );
  }

  void onBottomTap(ShellPage destination) {
    if (destination != currentDestination) {
      unawaited(AppHaptics.selection(context));
      _select(destination);
      return;
    }
    if (optionEnabled(NavigationOption.bottomDoubleTapTopOnly)) {
      if (_pendingBottomTap != null) {
        cancelBottomTap();
        scrollToTop();
        return;
      }
      _pendingBottomTap = Timer(kDoubleTapTimeout, () {
        _pendingBottomTap = null;
      });
      return;
    }
    final canRefresh = optionEnabled(NavigationOption.bottomRefresh) &&
        (widget.onRefreshPage != null ||
            _activeTab != null ||
            _activeRefreshController.hasIndicator ||
            (currentDestination == ShellPage.account &&
                accountRefreshController.nestedRefresh != null));
    if (!canRefresh) {
      if (optionEnabled(NavigationOption.bottomTop)) {
        _recordSingleTapScrollToTop();
        scrollToTop();
      }
      return;
    }
    if (_pendingBottomTap != null) {
      cancelBottomTap();
      unawaited(_handleBottomDoubleTap());
      return;
    }
    final page = currentPageId;
    _pendingBottomTap = Timer(kDoubleTapTimeout, () {
      _pendingBottomTap = null;
      if (mounted &&
          page == currentPageId &&
          ModalRoute.of(context)?.isCurrent != false &&
          optionEnabled(NavigationOption.bottomTop)) {
        _recordSingleTapScrollToTop();
        scrollToTop();
      }
    });
  }

  Future<void> _handleBottomDoubleTap() async {
    final page = currentPageId;
    final scroll = activeDestinationScroll;
    final displaced = scroll != null &&
        scroll.hasClients &&
        scroll.positions.length == 1 &&
        scroll.position.hasContentDimensions &&
        (scroll.position.pixels - scroll.position.minScrollExtent).abs() >= 2.0;
    if (optionEnabled(NavigationOption.bottomTop)) await _scrollToTopAsync();
    if (displaced) await WidgetsBinding.instance.endOfFrame;
    if (mounted && page == currentPageId) await _refreshPage();
  }

  Future<void> _refreshPage() async {
    if (!mounted) return;
    final tab = _activeTab;
    final refresh = widget.onRefreshPage;
    final activeController = _activeRefreshController;
    if (activeController.isRefreshing || refreshingPage != null) return;
    final useNativeIndicator = activeController.hasIndicator;
    final nestedRefresh = activeController is NestedPageRefreshController
        ? activeController.nestedRefresh
        : null;
    final showProgress = !useNativeIndicator && nestedRefresh == null;
    if (showProgress && refresh == null && tab == null) return;
    final page = currentPageId;
    if (showProgress) setState(() => refreshingPage = page);
    try {
      if (useNativeIndicator) {
        await activeController.trigger();
      } else if (nestedRefresh != null) {
        await nestedRefresh();
      } else if (tab != null) {
        await tab.refresh();
      } else if (refresh != null) {
        await refresh(page.$2);
      }
    } catch (_) {
      if (mounted && currentPageId == page) {
        showAppToast(context, ui(context, Copy.unableToRefreshTryAgain),
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted && showProgress) setState(() => refreshingPage = null);
    }
  }

  void reportFeed() {
    if (currentDestination != ShellPage.home || navigationRestored) {
      widget.onFeedSelected(
          currentDestination == ShellPage.home && !awaitingDefaultBoard
              ? currentFeed
              : null);
    }
  }

  void _select(ShellPage page) {
    cancelBottomTap();
    resetExitBack();
    FocusScope.of(context).unfocus();
    setState(() {
      restoredDestination.value = page.index;
      visitedPages.add(page);
      closeBoardPanel();
      if (page == ShellPage.messages) openedMessages = true;
      barsHidden = false;
      scrollTravel = 0;
    });
    _maybeRetryAccountVerify();
    reportFeed();
  }

  void resetExitBack() {
    _exitBackTimer?.cancel();
    _exitBackTimer = null;
    _lastExitBackPressAt = null;
  }

  void handleRootBack() {
    if (showBoardPanel) {
      resetExitBack();
      setState(closeBoardPanel);
      return;
    }
    if (currentDestination != ShellPage.home) {
      _select(ShellPage.home);
      return;
    }
    const window = Duration(seconds: 2);
    final now = DateTime.now();
    final last = _lastExitBackPressAt;
    resetExitBack();
    if (last != null && now.difference(last) <= window) {
      unawaited((widget.onExitApp ?? SystemNavigator.pop)());
      return;
    }
    _lastExitBackPressAt = now;
    _exitBackTimer = Timer(window, resetExitBack);
    unawaited(AppHaptics.selection(context));
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    showAppToast(context, strings.pressBackAgainToExit);
  }

  void openSearch() {
    if (widget.searchBuilder != null) {
      onBottomTap(ShellPage.search);
    } else {
      unawaited(AppHaptics.selection(context));
      widget.onSearch('', optionEnabled(NavigationOption.searchHotFeed));
    }
  }

  void dispose() {
    homePages.removeListener(onHomePageScroll);
    homePageProgress.dispose();
    messagePageProgress.dispose();
    boardSheetRevision.dispose();
    resetExitBack();
    restoredDestination.dispose();
    searchTab.dispose();
    cancelBottomTap();
    navigationOptions.dispose();
    composeGuard.dispose();
    for (final scroll in _feedScrolls.values) {
      scroll.dispose();
    }
    for (final scroll in notificationScrolls.values) {
      scroll.dispose();
    }
    chatsScroll.dispose();
    accountScroll.dispose();
    homePages.dispose();
  }

  bool _applyNavigationRequest({required bool fromDidUpdateWidget}) {
    final request = widget.navigationRequest;
    if (request == null || request.id == _handledNavigationRequestId) {
      return false;
    }
    _handledNavigationRequestId = request.id;
    cancelBottomTap();
    resetExitBack();
    closeBoardPanel(deferSheet: fromDidUpdateWidget);
    barsHidden = false;
    scrollTravel = 0;
    switch (request.destination) {
      case ShellNavigationDestination.messages:
        restoredDestination.value = ShellPage.messages.index;
        visitedPages.add(ShellPage.messages);
        openedMessages = true;
        showChats = request.messageKind == null && widget.chatsBuilder != null;
        if (request.messageKind case final kind?) notificationKind = kind;
      case ShellNavigationDestination.account:
        restoredDestination.value = ShellPage.account.index;
        visitedPages.add(ShellPage.account);
    }
    return true;
  }

  void _postNavigationRequest(ShellNavigationDestination destination) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      reportFeed();
      if (destination == ShellNavigationDestination.messages &&
          currentDestination == ShellPage.messages) {
        ensureSelectedMessageTabVisible();
        scrollControllerToTop(activeDestinationScroll);
      }
    });
  }

  late final Map<MessageKind, int> notificationCategories = {
    ...?shellPreferences?.notificationCategories,
  };
  final _editedNotificationCategories = <MessageKind>{};

  void setNotificationCategory(MessageKind kind, int value) {
    if (ClientShellPreferences.validNotificationCategory(kind, value) == null) {
      return;
    }
    _editedNotificationCategories.add(kind);
    setState(() => notificationCategories[kind] = value);
    final encoded = jsonEncode({
      for (final entry in notificationCategories.entries)
        entry.key.name: entry.value,
    });
    widget.preferences?.remember(
        ClientShellPreferences.notificationCategoriesPreference, encoded);
    shellPreferences?.remember(
        ClientShellPreferences.notificationCategoriesPreference, encoded);
    pendingPreferenceWrite = pendingPreferenceWrite.then((_) async {
      try {
        await ClientShellPreferences.persist(
            ClientShellPreferences.notificationCategoriesPreference, encoded);
      } catch (_) {
        // Non-critical persistence failure should not disrupt reading.
      }
    });
  }

  bool markingNotificationsRead = false;

  Future<void> setLongPressToCompose(bool enabled) async {
    _editedComposeGuard = true;
    composeGuard.value = enabled;
    _savePreference(ClientShellPreferences.longPressToComposeKey, '$enabled',
        isCurrent: () => composeGuard.value == enabled);
    await pendingPreferenceWrite;
  }

  Future<void> openNewPost({required bool longPress}) async {
    final open = widget.onNewPost;
    final compose = widget.onCompose;
    if (longPress != composeGuard.value || (open == null && compose == null)) {
      return;
    }
    final openedAt = clock.now();
    if (showBoardPanel) setState(closeBoardPanel);
    cancelBottomTap();
    unawaited(
        longPress ? AppHaptics.medium(context) : AppHaptics.light(context));
    if (open == null) {
      compose?.call();
      return;
    }
    final emptyExit = await open();
    if (!mounted ||
        !emptyExit ||
        longPress ||
        composeGuard.value ||
        _showedComposeHint ||
        clock.now().difference(openedAt) > const Duration(seconds: 3)) {
      return;
    }
    _showedComposeHint = true;
    final strings = shellStrings(context);
    showAppToast(
      context,
      strings.composeAccidentalTap,
      actionLabel: strings.composeGuardEnable,
      persist: false,
      onAction: () {
        if (!mounted) return;
        unawaited(setLongPressToCompose(true));
        showAppToast(context, shellStrings(context).settingsEnabled,
            tone: AppToastTone.success);
      },
    );
  }
}
