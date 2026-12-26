import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/navigation/shell/client_shell_controller.dart';
import 'package:flutterweibo/navigation/shell/client_shell_preferences.dart';
import 'package:flutterweibo/navigation/shell/shell_board_controller.dart';
import 'package:flutterweibo/navigation/shell/shell_home_tab.dart';
import 'package:flutterweibo/navigation/shell/shell_support_widgets.dart';
import 'package:flutterweibo/navigation/top_tab_double_tap_settings.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';

extension ClientShellHelpers on ClientShellController {
  void switchDestination(ShellPage page, {bool resetBars = false}) {
    restoredDestination.value = page.index;
    visitedPages.add(page);
    if (page == ShellPage.messages) openedMessages = true;
    if (resetBars) {
      barsHidden = false;
      scrollTravel = 0;
    }
  }

  Future<void> handleTopTabDoubleTap() => performTopTabDoubleTap(
        scroll: activeDestinationScroll,
        scrollToTop: _scrollToTopAsync,
        onRefresh: _refreshPage,
      );

  void scrollToTop() => scrollControllerToTop(activeDestinationScroll);

  Future<void> _scrollToTopAsync() =>
      scrollControllerToTopAsync(activeDestinationScroll);

  void cancelBottomTap() {
    pendingBottomTap?.cancel();
    pendingBottomTap = null;
  }

  void _recordSingleTapScrollToTop() {
    if (optionEnabled(NavigationOption.bottomDoubleTapTopOnly)) return;
    lastSingleTapTopAt = clock.now();
    lastSingleTapTopPage = currentPageId;
  }

  void onReturnToReadingTapped() {
    final tappedAt = lastSingleTapTopAt;
    final tappedPage = lastSingleTapTopPage;
    lastSingleTapTopAt = null;
    lastSingleTapTopPage = null;
    if (tappedAt == null ||
        tappedPage != currentPageId ||
        optionEnabled(NavigationOption.bottomDoubleTapTopOnly) ||
        showedBottomTapGuardHint ||
        clock.now().difference(tappedAt) > const Duration(seconds: 3) ||
        !mounted) {
      return;
    }
    showedBottomTapGuardHint = true;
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
      selectDestination(destination);
      return;
    }
    if (optionEnabled(NavigationOption.bottomDoubleTapTopOnly)) {
      if (pendingBottomTap != null) {
        cancelBottomTap();
        scrollToTop();
        return;
      }
      pendingBottomTap = Timer(kDoubleTapTimeout, () {
        pendingBottomTap = null;
      });
      return;
    }
    final canRefresh = optionEnabled(NavigationOption.bottomRefresh) &&
        (widget.onRefreshPage != null ||
            activeTab != null ||
            activeRefreshController.hasIndicator ||
            (currentDestination == ShellPage.account &&
                accountRefreshController.nestedRefresh != null));
    if (!canRefresh) {
      if (optionEnabled(NavigationOption.bottomTop)) {
        _recordSingleTapScrollToTop();
        scrollToTop();
      }
      return;
    }
    if (pendingBottomTap != null) {
      cancelBottomTap();
      unawaited(_handleBottomDoubleTap());
      return;
    }
    final page = currentPageId;
    pendingBottomTap = Timer(kDoubleTapTimeout, () {
      pendingBottomTap = null;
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
    final tab = activeTab;
    final refresh = widget.onRefreshPage;
    final activeController = activeRefreshController;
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

  void selectDestination(ShellPage page) {
    cancelBottomTap();
    resetExitBack();
    FocusScope.of(context).unfocus();
    setState(() {
      switchDestination(page, resetBars: true);
      closeBoardPanel();
    });
    maybeRetryAccountVerify();
    reportFeed();
  }

  void resetExitBack() {
    exitBackTimer?.cancel();
    exitBackTimer = null;
    lastExitBackPressAt = null;
  }

  void handleRootBack() {
    if (showBoardPanel) {
      resetExitBack();
      setState(closeBoardPanel);
      return;
    }
    if (currentDestination != ShellPage.home) {
      selectDestination(ShellPage.home);
      return;
    }
    const window = Duration(seconds: 2);
    final now = DateTime.now();
    final last = lastExitBackPressAt;
    resetExitBack();
    if (last != null && now.difference(last) <= window) {
      unawaited((widget.onExitApp ?? SystemNavigator.pop)());
      return;
    }
    lastExitBackPressAt = now;
    exitBackTimer = Timer(window, resetExitBack);
    unawaited(AppHaptics.selection(context));
    showAppToast(context, shellStrings(context).pressBackAgainToExit);
  }

  void openSearch() {
    if (widget.searchBuilder != null) {
      onBottomTap(ShellPage.search);
    } else {
      unawaited(AppHaptics.selection(context));
      widget.onSearch('', optionEnabled(NavigationOption.searchHotFeed));
    }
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
        showedComposeHint ||
        clock.now().difference(openedAt) > const Duration(seconds: 3)) {
      return;
    }
    showedComposeHint = true;
    final strings = shellStrings(context);
    showAppToast(
      context,
      strings.composeAccidentalTap,
      actionLabel: strings.composeGuardEnable,
      persist: false,
      onAction: () {
        if (!mounted) return;
        unawaited(setLongPressToCompose(true));
        showAppToast(context, strings.settingsEnabled,
            tone: AppToastTone.success);
      },
    );
  }
}
