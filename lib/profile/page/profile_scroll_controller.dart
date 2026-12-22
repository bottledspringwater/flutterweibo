import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:material_ui/material_ui.dart';

import '../../navigation/top_tab_double_tap_settings.dart';
import '../../session/app_mutation_bus.dart';
import '../../ui/app_ui.dart';
import '../profile_page.dart';
import '../profile_sections.dart';
import 'profile_page_controller.dart';
import 'profile_reading_controller.dart';
import 'profile_section_coordinator.dart';

extension ProfileScrollController on ProfilePageController {
  void _jumpInnerTabToTop() {
    final tabId = innerSelfTab;
    final inner = tabId == null ? null : _liveSelfTabPosition(tabId);
    if (inner != null &&
        inner.hasPixels &&
        inner.hasContentDimensions &&
        (inner.pixels - inner.minScrollExtent).abs() >= 1) {
      inner.jumpTo(inner.minScrollExtent);
    }
  }

  Future<void> scrollToTop({bool haptic = true}) async {
    if (!outerScroll.hasClients) return;
    if (haptic) unawaited(AppHaptics.light(context));
    _jumpInnerTabToTop();
    canScrollToTop.value = false;
    final position = outerScroll.position;
    if (position.hasContentDimensions &&
        (position.pixels - position.minScrollExtent).abs() >= 1) {
      outerScroll.jumpTo(position.minScrollExtent);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !outerScroll.hasClients ||
            outerScroll.positions.length != 1) {
          return;
        }
        final current = outerScroll.position;
        if (current.hasContentDimensions &&
            !current.isScrollingNotifier.value &&
            (current.pixels - current.minScrollExtent).abs() >= 1) {
          outerScroll.jumpTo(current.minScrollExtent);
        }
        selfScrollChanged();
      });
    } else {
      selfScrollChanged();
    }
  }

  Future<void> returnToActualTopAndPosts() async {
    unawaited(AppHaptics.light(context));
    final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (selfSelected != ProfileSelfTab.posts) {
      selectSelfTab(ProfileSelfTab.posts, returnToTop: true);
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted ||
        selfSelected != ProfileSelfTab.posts ||
        !outerScroll.hasClients) return;
    final position = outerScroll.position;
    if (!position.hasContentDimensions) return;
    final top = position.minScrollExtent;
    if (reduceMotion) {
      position.jumpTo(top);
    } else {
      await position.animateTo(top,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic);
    }
  }

  Future<void> _scrollTabContentToTop({bool haptic = true}) async {
    if (!outerScroll.hasClients) return;
    final collapse = selfTabsCollapseOffset(context);
    final isPinned = collapse > 0 && outerScroll.offset >= collapse - 1.0;
    if (!isPinned) {
      await scrollToTop(haptic: haptic);
      return;
    }
    if (haptic) unawaited(AppHaptics.light(context));
    _jumpInnerTabToTop();
    final position = outerScroll.position;
    if (position.hasContentDimensions) {
      final target =
          collapse.clamp(position.minScrollExtent, position.maxScrollExtent);
      if ((position.pixels - target).abs() >= 1) {
        outerScroll.jumpTo(target);
      }
    }
    selfScrollChanged();
  }

  /// Returns the tracked inner scroll position for [tabId] only while its
  /// Scrollable is still mounted and still owns that exact position. Stale
  /// entries (disposed/detached positions) are evicted so callers never
  /// `jumpTo` on a disposed ScrollPosition.
  ScrollPosition? _liveSelfTabPosition(String tabId) {
    final entry = selfTabPositions[tabId];
    if (entry == null) return null;
    final scrollable = entry.scrollable;
    if (!scrollable.mounted) {
      selfTabPositions.remove(tabId);
      return null;
    }
    final ScrollPosition current;
    try {
      current = scrollable.position;
    } catch (_) {
      selfTabPositions.remove(tabId);
      return null;
    }
    if (!identical(current, entry.position)) {
      selfTabPositions.remove(tabId);
      return null;
    }
    return current;
  }

  AppRefreshController get profileRefreshController => innerSelfTab == null
      ? shellRefresh ?? outerRefreshController
      : outerRefreshController;

  Future<void> manualRefresh({bool fromAlbumIndicator = false}) async {
    if (!mounted || !isSessionCurrent) return;
    if (fromAlbumIndicator) {
      await load();
      return;
    }
    final inner = selfTabRefreshControllers[innerSelfTab];
    if (inner != null && inner.hasIndicator) {
      await inner.trigger();
    } else if (profileRefreshController.hasIndicator) {
      await profileRefreshController.trigger();
    }
  }

  void handleTopTabDoubleTap() => unawaited(performTopTabDoubleTap(
        scroll: outerScroll,
        scrollToTop: _scrollTabContentToTop,
        onRefresh: manualRefresh,
      ));

  ProfileSection? get albumSection => sections
      .where((s) => s.id == 'album' || s.desktopName == 'album')
      .firstOrNull;

  String get selfSelected =>
      selfTab ??
      (albumSection != null && primarySection == albumSection
          ? ProfileSelfTab.album
          : ProfileSelfTab.posts);

  String? get innerSelfTab =>
      widget.embedded && selfSelected == ProfileSelfTab.album
          ? ProfileSelfTab.album
          : selfTab;

  void selectSelfTab(String id,
      {bool returnToTop = false, bool haptic = true}) {
    final tab = widget.selfTabs.where((t) => t.id == id).firstOrNull;
    if (tab == null || id == selfSelected) return;
    if (haptic && !returnToTop) unawaited(AppHaptics.selection(context));
    nestedDragStartedAtTop = false;
    final currentOffset = outerScroll.hasClients ? outerScroll.offset : 0.0;
    final collapse = selfTabsCollapseOffset(context);
    final wasCollapsed = collapse > 0 && currentOffset >= collapse - 1.0;
    final wasSelfTab = selfTab != null;
    if (tab.builder != null) {
      if (hasBrowsed) {
        captureReading();
        commitReading();
      }
      if (outerScroll.hasClients && !wasSelfTab) {
        sectionOffsets[selectedSection == null
            ? 'feed'
            : sectionKey(selectedSection!)] = currentOffset;
      }
      update(() {
        selfTab = id;
        if (!visitedSelfTabs.contains(id)) visitedSelfTabs.add(id);
      });
      final target = wasCollapsed ? collapse : currentOffset;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || selfTab != id || !outerScroll.hasClients) return;
        outerScroll
            .jumpTo(target.clamp(0.0, outerScroll.position.maxScrollExtent));
        selfScrollChanged();
      });
      return;
    }
    update(() {
      selfTab = null;
      if (id == ProfileSelfTab.album && !visitedSelfTabs.contains(id)) {
        visitedSelfTabs.add(id);
      }
    });
    final targetId = id == ProfileSelfTab.album
        ? (albumSection?.id ?? 'album')
        : (sections.where((s) => s.isPosts).firstOrNull?.id ?? 'feed');
    selectSection(
      targetId,
      haptic: false,
      saveCurrent: !wasSelfTab,
      preserveEmbeddedCollapse: !returnToTop,
      restoreOffset: !returnToTop,
      wasCollapsed: wasCollapsed,
      currentOffset: currentOffset,
      collapseOffset: collapse,
    );
    if (showPosts &&
        !feed.loading &&
        !AppMutationBus.instance.isBackedOff(profileScope) &&
        (feed.error != null ||
            postsDirty ||
            feed.isRefreshStale(widget.revisitRefreshInterval))) {
      unawaited(load());
    }
  }

  /// Expands the header only when a new drag starts at the inner top.
  bool coordinateNested(String tabId, ScrollNotification notification) {
    if (tabId != innerSelfTab ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        !outerScroll.hasClients) {
      return false;
    }
    final outer = outerScroll.position;
    if (notification.context case final ctx?) {
      final scrollable = Scrollable.maybeOf(ctx, axis: Axis.vertical);
      final pos = scrollable?.position;
      if (scrollable != null && pos != null && !identical(pos, outer)) {
        selfTabPositions[tabId] = (scrollable: scrollable, position: pos);
      }
    }
    final canExpandHeader = outer.pixels > 0 && nestedDragStartedAtTop;
    if (notification is ScrollStartNotification) {
      nestedDragStartedAtTop = notification.dragDetails != null &&
          notification.metrics.pixels <=
              notification.metrics.minScrollExtent + 1.0;
    } else if (notification is ScrollEndNotification) {
      nestedDragStartedAtTop = false;
    } else if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;
      if (delta > 0 &&
          notification.metrics.pixels > notification.metrics.minScrollExtent &&
          outer.pixels < outer.maxScrollExtent) {
        outer.jumpTo((outer.pixels + delta).clamp(0, outer.maxScrollExtent));
      } else if (delta < 0 &&
          notification.dragDetails != null &&
          notification.metrics.pixels <= notification.metrics.minScrollExtent &&
          canExpandHeader) {
        outer.jumpTo((outer.pixels + delta).clamp(0, outer.maxScrollExtent));
      }
    } else if (notification is OverscrollNotification) {
      if (notification.overscroll < 0 &&
          notification.dragDetails != null &&
          canExpandHeader) {
        outer.jumpTo((outer.pixels + notification.overscroll)
            .clamp(0, outer.maxScrollExtent));
      } else if (notification.overscroll > 0 &&
          outer.pixels < outer.maxScrollExtent) {
        outer.jumpTo((outer.pixels + notification.overscroll)
            .clamp(0, outer.maxScrollExtent));
      }
    }
    refreshCanScrollToTop();
    return false;
  }

  bool get _isInnerSelfTabScrolled {
    final tabId = innerSelfTab;
    if (tabId == null) return false;
    final pos = _liveSelfTabPosition(tabId);
    return pos != null &&
        pos.hasPixels &&
        pos.hasContentDimensions &&
        pos.pixels > pos.minScrollExtent + 1;
  }

  void refreshCanScrollToTop() {
    final outerScrolled =
        outerScroll.positions.length == 1 && outerScroll.offset > 1;
    canScrollToTop.value = outerScrolled || _isInnerSelfTabScrolled;
  }

  double selfTabsCollapseOffset(BuildContext context) {
    final ro = pinnedTabsKey.currentContext?.findRenderObject();
    if (ro is RenderSliver && ro.geometry != null) {
      return math.max(
        0.0,
        ro.constraints.precedingScrollExtent -
            MediaQuery.paddingOf(context).top,
      );
    }
    return 0.0;
  }
}
