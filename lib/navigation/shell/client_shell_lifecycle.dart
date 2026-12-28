import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/l10n/ui_text.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/navigation/client_shell.dart' show ClientShell;
import 'package:flutterweibo/navigation/shell/client_shell_controller.dart';
import 'package:flutterweibo/navigation/shell/client_shell_preferences.dart';
import 'package:flutterweibo/navigation/shell/shell_board_controller.dart';
import 'package:flutterweibo/navigation/shell/shell_messages_tab.dart';
import 'package:flutterweibo/settings/backup/backup_settings.dart';
import 'package:flutterweibo/ui/app_ui.dart';
import 'package:flutterweibo/widgets/status_bar_scroll_to_top.dart';

extension ClientShellLifecycle on ClientShellController {
  void maybeRetryAccountVerify() {
    if (currentDestination != ShellPage.account ||
        widget.authenticated ||
        !widget.accountUnavailable ||
        widget.accountRestoring ||
        widget.onRetryVerify == null ||
        autoRetriedAccountVerify) {
      return;
    }
    autoRetriedAccountVerify = true;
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

  void _scheduleReportFeed() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) reportFeed();
    });
  }

  void restore(bool initialRestore) {
    if (restoredDestination.value < 0 ||
        restoredDestination.value >= ShellPage.values.length ||
        (navigationRestored && !isDestinationAvailable(currentDestination))) {
      restoredDestination.value = ShellPage.home.index;
    }
    final appliedRequest = _applyNavigationRequest(fromDidUpdateWidget: false);
    if (currentDestination == ShellPage.messages) openedMessages = true;
    visitedPages.add(currentDestination);
    maybeRetryAccountVerify();
    if (appliedRequest) {
      _postNavigationRequest(widget.navigationRequest!.destination);
    } else if (!initialRestore) {
      _scheduleReportFeed();
    }
  }

  void initialize() {
    resetHomeLanding();
    homePages.addListener(onHomePageScroll);
    navigationRestored = widget.preferences != null;
    if (navigationRestored) {
      syncHomePage();
      _scheduleReportFeed();
    } else {
      unawaited(_restorePreferences());
    }
  }

  void update(ClientShell oldWidget) {
    final needsHome =
        navigationRestored && !isDestinationAvailable(currentDestination);
    final goHome =
        widget.homeNavigationRequest != oldWidget.homeNavigationRequest;
    final ownerChanged = widget.homeFeedOwner != oldWidget.homeFeedOwner;
    final sessionChanged =
        widget.homeFeedSessionRevision != oldWidget.homeFeedSessionRevision;
    final landingChanged =
        ClientShellController.landingFeed(widget) !=
            ClientShellController.landingFeed(oldWidget);
    final catalogChanged = oldWidget.boards != widget.boards;
    final oldFeed = currentFeed;
    final wasAwaiting = awaitingDefaultBoard;
    final catalogResolved = wasAwaiting &&
        (!widget.homeBoardCatalogPending ||
            widget.boards.values.any((board) => board.key == landingBoardKey));
    if (goHome || needsHome) {
      resetExitBack();
      switchDestination(ShellPage.home);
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
      autoRetriedAccountVerify = false;
    }
    maybeRetryAccountVerify();
    if (ownerChanged) {
      visitedFeeds.clear();
      homeRefreshControllers.clear();
      chatsRefreshController.reset();
      for (final controller in notificationRefreshControllers.values) {
        controller.reset();
      }
      accountRefreshController.reset();
      searchRefreshController.reset();
    }
    if (catalogChanged) {
      visitedFeeds.removeWhere((id) => !widget.boards.containsKey(id));
      homeRefreshControllers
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
      _scheduleReportFeed();
    }
  }

  Future<void> _restorePreferences() async {
    final preferences = await ClientShellPreferences.load();
    if (!mounted) return;
    final savedOptions = preferences.savedNavigation;
    final next = {
      for (final option in NavigationOption.values)
        if (editedOptions.contains(option)
            ? optionEnabled(option)
            : savedOptions.contains(option))
          option,
    };
    _applyOptions(next);
    if (!editedComposeGuard) {
      composeGuard.value = preferences.longPressToCompose;
    }
    final restoredMessagesTab =
        !editedMessagesTab && handledNavigationRequestId == null
            ? ClientShellPreferences.decodeMessagesTab(
                preferences.lastMessagesTab,
                hasChats: widget.chatsBuilder != null,
              )
            : null;
    setState(() {
      navigationRestored = true;
      shellPreferences = preferences;
      boardOrder = preferences.boardOrder;
      storedPins = preferences.pinnedBoardKeys;
      defaultHomeBoards = preferences.defaultHomeBoards;
      lastHomeBoards = preferences.lastHomeBoards;
      if (restoredMessagesTab case final tab?) {
        showChats = tab.showChats;
        notificationKind = tab.kind;
      }
      for (final entry in preferences.notificationCategories.entries) {
        if (!editedNotificationCategories.contains(entry.key)) {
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
    editedOptions.add(option);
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

  void _enqueuePreferenceWrite(
    String key,
    String value, {
    void Function()? onError,
  }) {
    widget.preferences?.remember(key, value);
    if (!identical(shellPreferences, widget.preferences)) {
      shellPreferences?.remember(key, value);
    }
    pendingPreferenceWrite = pendingPreferenceWrite.then((_) async {
      try {
        await ClientShellPreferences.persist(key, value);
      } catch (_) {
        onError?.call();
      }
    });
  }

  void _savePreference(
    String key,
    String value, {
    required bool Function() isCurrent,
  }) {
    _enqueuePreferenceWrite(
      key,
      value,
      onError: () {
        if (mounted && isCurrent()) {
          showAppToast(
            context,
            ui(context, Copy.couldNotSaveSettingsChangesApplyUntil),
            tone: AppToastTone.error,
          );
        }
      },
    );
  }

  void _applyOptions(Set<NavigationOption> options) {
    navigationOptions.value = options;
    if (!isDestinationAvailable(currentDestination)) {
      selectDestination(ShellPage.home);
    }
  }

  bool _applyNavigationRequest({required bool fromDidUpdateWidget}) {
    final request = widget.navigationRequest;
    if (request == null || request.id == handledNavigationRequestId) {
      return false;
    }
    handledNavigationRequestId = request.id;
    cancelBottomTap();
    resetExitBack();
    closeBoardPanel(deferSheet: fromDidUpdateWidget);
    switch (request.destination) {
      case ShellNavigationDestination.messages:
        switchDestination(ShellPage.messages, resetBars: true);
        showChats = request.messageKind == null && widget.chatsBuilder != null;
        if (request.messageKind case final kind?) notificationKind = kind;
      case ShellNavigationDestination.account:
        switchDestination(ShellPage.account, resetBars: true);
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

  void setNotificationCategory(MessageKind kind, int value) {
    if (ClientShellPreferences.validNotificationCategory(kind, value) == null) {
      return;
    }
    editedNotificationCategories.add(kind);
    setState(() => notificationCategories[kind] = value);
    final encoded = jsonEncode({
      for (final entry in notificationCategories.entries)
        entry.key.name: entry.value,
    });
    // Non-critical persistence failure should not disrupt reading.
    _enqueuePreferenceWrite(
        ClientShellPreferences.notificationCategoriesPreference, encoded);
  }

  void saveLastMessagesTab(MessageKind? kind) => _enqueuePreferenceWrite(
        ClientShellPreferences.lastMessagesTabPreference,
        ClientShellPreferences.encodeMessagesTab(kind),
      );

  Future<void> _persistShellValues(Map<String, String> values) async {
    final provided = mounted ? widget.preferences : null;
    final op = pendingPreferenceWrite.then((_) async {
      for (final entry in values.entries) {
        await ClientShellPreferences.persist(entry.key, entry.value);
      }
      provided?.rememberAll(values);
      shellPreferences?.rememberAll(values);
    });
    pendingPreferenceWrite = op.catchError((Object _) {});
    await op;
  }

  BackupShellBridge buildBackupShellBridge() => BackupShellBridge(
        readNavigationOptions: () => Set<NavigationOption>.of(navigationOptions.value),
        writeNavigationOptions: (next) async {
          final values = {
            for (final option in NavigationOption.values)
              option.storageKey: '${next.contains(option)}',
          };
          await _persistShellValues(values);
          if (!mounted) return;
          for (final option in NavigationOption.values) {
            _updateNavigationOption(option, next.contains(option));
          }
        },
        readLongPressToCompose: () => composeGuard.value,
        writeLongPressToCompose: (enabled) async {
          await _persistShellValues({
            ClientShellPreferences.longPressToComposeKey: '$enabled',
          });
          editedComposeGuard = true;
          composeGuard.value = enabled;
        },
        readNotificationCategories: () => {
          for (final entry in notificationCategories.entries)
            entry.key.name: entry.value,
        },
        writeNotificationCategories: (next) async {
          final normalized = <MessageKind, int>{};
          for (final kind in const [
            MessageKind.reposts,
            MessageKind.comments,
          ]) {
            if (next[kind.name] case final raw?) {
              if (ClientShellPreferences.validNotificationCategory(kind, raw)
                  case final valid?) {
                normalized[kind] = valid;
              }
            }
          }
          final encoded = jsonEncode({
            for (final entry in normalized.entries)
              entry.key.name: entry.value,
          });
          await _persistShellValues({
            ClientShellPreferences.notificationCategoriesPreference: encoded,
          });
          editedNotificationCategories
            ..clear()
            ..addAll(normalized.keys);
          if (!mounted) return;
          setState(() {
            notificationCategories
              ..clear()
              ..addAll(normalized);
          });
        },
        readLastMessagesTab: () =>
            ClientShellPreferences.encodeMessagesTab(selectedMessageTab),
        writeLastMessagesTab: (tab) async {
          if (tab == null ||
              !ClientShellPreferences.validMessagesTabs.contains(tab)) {
            return;
          }
          await _persistShellValues({
            ClientShellPreferences.lastMessagesTabPreference: tab,
          });
          editedMessagesTab = true;
          final decoded = ClientShellPreferences.decodeMessagesTab(
            tab,
            hasChats: widget.chatsBuilder != null,
          );
          if (!mounted) return;
          setState(() {
            showChats = decoded.showChats;
            notificationKind = decoded.kind;
          });
        },
      );

  Future<void> setLongPressToCompose(bool enabled) async {
    editedComposeGuard = true;
    composeGuard.value = enabled;
    _savePreference(ClientShellPreferences.longPressToComposeKey, '$enabled',
        isCurrent: () => composeGuard.value == enabled);
    await pendingPreferenceWrite;
  }
}
