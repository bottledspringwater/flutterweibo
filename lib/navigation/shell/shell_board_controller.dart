import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../feed/home_boards.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../settings/backup/backup_payload.dart';
import '../../ui/app_ui.dart';
import '../home_board_navigation.dart';
import 'client_shell_controller.dart';
import 'client_shell_preferences.dart';
import 'shell_home_tab.dart';

extension ShellBoardController on ClientShellController {
  List<int> get pinnedFeeds {
    final byKey = {
      for (final entry in widget.boards.entries) entry.value.key: entry.key
    };
    final saved = storedPins ?? defaultBoardKeys;
    final pins = [
      for (final key in {...boardOrder, ...saved})
        if (byKey[key] case final id? when saved.contains(key)) id,
    ];
    if (pins.isNotEmpty) return pins;
    // Restore saved custom keys when their account groups are discovered.
    return [
      for (final key in defaultBoardKeys)
        if (byKey[key] case final id?) id,
    ];
  }

  List<int> get homeFeedIds {
    final pins = pinnedFeeds;
    final temporary = temporaryFeed;
    return [
      ...pins,
      if (temporary != null &&
          !pins.contains(temporary) &&
          widget.boards.containsKey(temporary))
        temporary,
    ];
  }

  int get defaultPinnedFeed {
    final pins = pinnedFeeds;
    final saved = savedDefaultBoard;
    if (saved != null) {
      return pins.where((id) => widget.boards[id]?.key == saved).firstOrNull ??
          pins.first;
    }
    final landing = ClientShellController.landingFeed(widget);
    return pins.contains(landing) ? landing : pins.first;
  }

  void resetHomeLanding() {
    final landing = ClientShellController.landingFeed(widget);
    final desiredKey = landingBoardKey;
    final desiredId = desiredKey == null
        ? null
        : widget.boards.entries
            .where((entry) => entry.value.key == desiredKey)
            .firstOrNull
            ?.key;
    awaitingDefaultBoard = widget.homeBoardCatalogPending &&
        widget.homeFeedOwner != null &&
        desiredKey != null &&
        !builtInBoardKeys.contains(desiredKey) &&
        desiredId == null &&
        (savedLastBoard != null ||
            shellPreferences?.needsHomeBoardCatalog(widget.homeFeedOwner!) ==
                true);
    if (desiredId != null) {
      temporaryFeed = pinnedFeeds.contains(desiredId) ? null : desiredId;
      _setCurrentFeed(desiredId, visited: !awaitingDefaultBoard);
      return;
    }
    // Hot remains the legacy guest landing until a board is explicitly chosen.
    temporaryFeed = storedPins == null && desiredKey == null && landing == 1
        ? landing
        : null;
    _setCurrentFeed(temporaryFeed ?? defaultPinnedFeed,
        visited: !awaitingDefaultBoard);
  }

  void _rememberLastHomeBoard(String key) {
    if (!isPersistableHomeBoardKey(key)) return;
    final owner = boardOwner;
    if (lastHomeBoards[owner] == key) return;
    final next = {...lastHomeBoards, owner: key};
    lastHomeBoards = next;
    final encoded = jsonEncode(next);
    widget.preferences
        ?.remember(ClientShellPreferences.lastBoardPreference, encoded);
    pendingPreferenceWrite = pendingPreferenceWrite.then((_) async {
      try {
        await ClientShellPreferences.persist(
            ClientShellPreferences.lastBoardPreference, encoded);
      } catch (_) {
        // Non-critical persistence failure should not disrupt reading.
      }
    });
  }

  void _setCurrentFeed(int id, {bool visited = true}) {
    currentFeed = id;
    if (visited) visitedFeeds.add(id);
    barsHidden = false;
    scrollTravel = 0;
  }

  void syncHomePage({bool animate = false}) {
    final revision = ++homeSyncRevision;
    syncingHomePage = true;
    animatingHomePage = false;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || revision != homeSyncRevision) return;
      final index = homeFeedIds.indexOf(currentFeed);
      try {
        if (!awaitingDefaultBoard &&
            homePages.hasClients &&
            index >= 0 &&
            (homePages.page != index ||
                homePages.position.isScrollingNotifier.value)) {
          final position = homePages.position;
          final targetPixels = position.hasViewportDimension
              ? index * position.viewportDimension
              : null;
          final staleExtent = targetPixels != null &&
              position.hasContentDimensions &&
              targetPixels > position.maxScrollExtent + 0.5;
          if (animate && !appReduceMotion(context) && !staleExtent) {
            animatingHomePage = true;
            await homePages.animateToPage(index,
                duration: snappySpringDuration, curve: snappySpringCurve);
          } else {
            homePages.jumpToPage(index);
          }
        }
      } finally {
        if (mounted && revision == homeSyncRevision) {
          syncingHomePage = false;
          animatingHomePage = false;
          if (!awaitingDefaultBoard && index >= 0) {
            homePageProgress.value = index.toDouble();
          }
          _revealHomeTab();
        }
      }
    });
  }

  void onHomePageScroll() {
    if ((syncingHomePage && !animatingHomePage) || !homePages.hasClients)
      return;
    homePageProgress.value = homePages.page;
  }

  void _revealHomeTab() {
    final tab = selectedTabKey.currentContext;
    if (tab == null) return;
    final duration = appReduceMotion(tab)
        ? Duration.zero
        : const Duration(milliseconds: 140);
    unawaited(Scrollable.ensureVisible(tab,
        alignment: .5, duration: duration, curve: Curves.easeOutCubic));
  }

  void _saveBoardPreference(String key, Object values) {
    final value = jsonEncode(values);
    shellPreferences?.remember(key, value);
    pendingPreferenceWrite = pendingPreferenceWrite.then((_) async {
      try {
        await ClientShellPreferences.persist(key, value);
      } catch (_) {
        if (mounted) {
          showAppToast(
              context, ui(context, Copy.couldNotSaveYourHomeFeedPreferences),
              tone: AppToastTone.error);
        }
      }
    });
  }

  void toggleBoard(String key) {
    final pins = pinnedFeeds.map((id) => widget.boards[id]!.key).toSet();
    if (pins.length == 1 && pins.contains(key)) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(Localizations.localeOf(context));
      showAppToast(context, strings.homeBoardsKeepOne,
          tone: AppToastTone.neutral);
      return;
    }
    final next = {...?storedPins, ...pins};
    final current = currentFeed;
    final removingDefault = pins.contains(key) && key == savedDefaultBoard;
    setState(() {
      if (!next.remove(key)) next.add(key);
      storedPins = next;
      if (removingDefault) {
        defaultHomeBoards[boardOwner] = widget.boards[defaultPinnedFeed]!.key;
      }
      if (widget.boards[temporaryFeed]?.key == key) temporaryFeed = null;
      if (!homeFeedIds.contains(current)) resetHomeLanding();
    });
    syncHomePage();
    if (current != currentFeed) reportFeed();
    notifyBoardSheet();
    _saveBoardPreference(ClientShellPreferences.boardPreference, next.toList());
    if (removingDefault) _saveDefaultHomeBoard();
  }

  void _saveDefaultHomeBoard() => _saveBoardPreference(
      ClientShellPreferences.defaultBoardPreference, defaultHomeBoards);

  void setDefaultHomeBoard(String key) {
    if (savedDefaultBoard == key ||
        !pinnedFeeds.any((id) => widget.boards[id]!.key == key)) return;
    unawaited(AppHaptics.selection(context));
    setState(() => defaultHomeBoards[boardOwner] = key);
    notifyBoardSheet();
    _saveDefaultHomeBoard();
  }

  void reorderBoards(int from, int to) {
    if (from == to) return;
    final pins = pinnedFeeds.map((id) => widget.boards[id]!.key).toList();
    if (from < 0 || from >= pins.length || to < 0 || to >= pins.length) return;
    final moved = pins.removeAt(from);
    pins.insert(to, moved);
    final next = {...pins, ...boardOrder}.toList();
    setState(() => boardOrder = next);
    syncHomePage();
    notifyBoardSheet();
    _saveBoardPreference(ClientShellPreferences.boardOrderPreference, next);
  }

  void notifyBoardSheet() => boardSheetRevision.value++;

  void _popBoardSheet() {
    final sheetContext = boardSheetContext;
    boardSheetContext = null;
    if (sheetContext != null && sheetContext.mounted) {
      final route = ModalRoute.of(sheetContext);
      if (route != null && route.isCurrent) {
        Navigator.of(sheetContext).pop();
      }
    }
  }

  void closeBoardPanel({bool deferSheet = false}) {
    showBoardPanel = false;
    editingBoards = false;
    if (!deferSheet) {
      _popBoardSheet();
      return;
    }
    final sheetContext = boardSheetContext;
    if (sheetContext == null) return;
    boardSheetContext = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !sheetContext.mounted) return;
      final route = ModalRoute.of(sheetContext);
      if (route != null && route.isCurrent) {
        Navigator.of(sheetContext).pop();
      }
    });
  }

  void toggleBoardPanel() {
    if (showBoardPanel) {
      setState(closeBoardPanel);
      return;
    }
    cancelBottomTap();
    resetExitBack();
    unawaited(AppHaptics.tap(context));
    setState(() {
      showBoardPanel = true;
      editingBoards = false;
    });
    widget.onBoardPanelOpened?.call();
    unawaited(presentBoardSheet());
  }

  void selectHomeBoard(String key) {
    final id = widget.boards.entries
        .where((entry) => entry.value.key == key)
        .firstOrNull
        ?.key;
    if (id == null) return;
    final changed = id != currentFeed;
    cancelBottomTap();
    setState(() {
      closeBoardPanel();
      if (!pinnedFeeds.contains(id)) temporaryFeed = id;
      if (changed) _setCurrentFeed(id);
    });
    if (changed) {
      _rememberLastHomeBoard(key);
      syncHomePage(animate: true);
      reportFeed();
      unawaited(AppHaptics.selection(context));
    }
  }

  void homePageChanged(int index, List<int> ids) {
    if (currentDestination != ShellPage.home ||
        syncingHomePage ||
        index >= ids.length ||
        ids[index] == currentFeed) {
      return;
    }
    cancelBottomTap();
    final nextId = ids[index];
    setState(() => _setCurrentFeed(nextId));
    if (widget.boards[nextId]?.key case final key?) {
      _rememberLastHomeBoard(key);
    }
    unawaited(AppHaptics.selection(context));
    reportFeed();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealHomeTab();
    });
  }

  BackupBoards backupBoards(String owner) {
    final pins = storedPins?.toList() ?? defaultBoardKeys.toList();
    final selection = defaultHomeBoards[owner];
    return (
      pins: pins,
      order: List.of(boardOrder),
      defaultBoard: pins.contains(selection) ? selection : null,
    );
  }

  Future<void> restoreBackupBoards(BackupBoards boards, String owner) async {
    final provided = mounted ? widget.preferences : null;
    final operation = pendingPreferenceWrite.then((_) async {
      final defaults = {...defaultHomeBoards};
      final selection = boards.defaultBoard;
      if (selection == null) {
        defaults.remove(owner);
      } else {
        defaults[owner] = selection;
      }
      final values = {
        ClientShellPreferences.boardPreference: jsonEncode(boards.pins),
        ClientShellPreferences.boardOrderPreference: jsonEncode(boards.order),
        ClientShellPreferences.defaultBoardPreference: jsonEncode(defaults),
      };
      for (final setting in values.entries) {
        await ClientShellPreferences.persist(setting.key, setting.value);
      }
      provided?.rememberAll(values);
      shellPreferences?.rememberAll(values);
      if (!mounted) return;
      setState(() {
        storedPins = boards.pins.isEmpty ? null : boards.pins.toSet();
        boardOrder = List.of(boards.order);
        defaultHomeBoards = defaults;
        visitedFeeds.clear();
        resetHomeLanding();
      });
      syncHomePage();
      reportFeed();
    });
    pendingPreferenceWrite = operation.catchError((Object _) {});
    await operation;
  }
}
