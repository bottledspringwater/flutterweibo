import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../../l10n/ui_text.dart';
import '../../ui/app_ui.dart';
import '../feed_controller.dart';
import '../feed_refresh_settings.dart';
import 'feed_list_base.dart';
import 'feed_reading_position.dart';

/// Scroll notification tracking, oldest-first prepended-post reveal and
/// pull-to-refresh coordination for `FeedList`.
mixin FeedListPrependMixin on FeedListStateBase, FeedListReadingMixin {
  bool handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification.metrics.axis == Axis.vertical) {
      if ((notification is ScrollStartNotification &&
              notification.dragDetails != null) ||
          (notification is ScrollUpdateNotification &&
              notification.dragDetails != null) ||
          (notification is OverscrollNotification &&
              notification.dragDetails != null)) {
        userDragging = true;
      } else if (notification is ScrollEndNotification ||
          (notification is ScrollUpdateNotification &&
              notification.dragDetails == null) ||
          (notification is UserScrollNotification &&
              notification.direction == ScrollDirection.idle)) {
        userDragging = false;
      }
      if (pendingReveal case final pending?) {
        final metrics = notification.metrics;
        final referenceMin = pending.oldMinExtent ?? metrics.minScrollExtent;
        final movedAway = switch (pending.kind) {
          TimelinePrependKind.refresh => metrics.pixels - referenceMin > 120,
          TimelinePrependKind.gapFill =>
            metrics.pixels > 120 || metrics.pixels < -80,
        };
        if (movedAway) pendingReveal = null;
      }
    }
    if (notification is ScrollStartNotification &&
            notification.dragDetails != null ||
        notification is ScrollUpdateNotification &&
            notification.dragDetails != null ||
        notification is OverscrollNotification &&
            notification.dragDetails != null ||
        notification is ScrollEndNotification &&
            notification.dragDetails != null ||
        notification is UserScrollNotification &&
            notification.direction != ScrollDirection.idle) {
      positionRevision++;
      userInteractionRevision++;
      revealingPrepended = false;
      jumpingToNewest = false;
    }
    if (!userDragging && pendingReveal != null) {
      final pending = pendingReveal!;
      pendingReveal = null;
      final controller = widget.controller;
      if (mounted &&
          hasDimensions &&
          FeedRefreshSettings.refreshOrder.value ==
              FeedRefreshOrder.oldestFirst &&
          controller.readingOwner == pending.owner &&
          !returning &&
          !jumpingToNewest) {
        final pos = scroll.position;
        final referenceMin = pending.oldMinExtent ?? pos.minScrollExtent;
        final isGapFill = pending.kind == TimelinePrependKind.gapFill;
        final valid = isGapFill
            ? (pending.boundaryId == centerPost &&
                pos.pixels <= 120 &&
                pos.pixels >= -80)
            : (pos.pixels - referenceMin <= 120);
        if (valid) {
          final base = pending.basePixels ?? pos.minScrollExtent;
          startReveal(
            controller: controller,
            owner: pending.owner,
            oldMinExtent: referenceMin,
            basePixels: base,
            isGapFill: isGapFill,
            expectedHead: controller.posts.firstOrNull?.id,
          );
        }
      }
    }
    if (!returning && !jumpingToNewest && !revealingPrepended) {
      if (returnToReadingEnabled) {
        returnOffer.observe(notification, captureCurrentReadingPosition,
            reachedTarget: hasScrolledDownToReturnTarget);
      }
      if (notification is ScrollEndNotification) saveReadingPosition();
    }
    return false;
  }

  void onControllerChanged() {
    final controller = widget.controller;
    final owner = controller.readingOwner;
    if (owner != null &&
        owner == renderedOwner &&
        controller.readingRevision != renderedReadingRevision) {
      handledPrependRevision = controller.timelinePrependRevision;
      if (hasDimensions) {
        unawaited(settleRecenterAfterRevision(
            controller, owner, controller.readingRevision));
      }
      return;
    }
    if (controller.timelinePrependRevision == handledPrependRevision) return;
    if (FeedRefreshSettings.refreshOrder.value !=
            FeedRefreshOrder.oldestFirst ||
        owner == null) {
      handledPrependRevision = controller.timelinePrependRevision;
      return;
    }
    if (owner != renderedOwner || !hasDimensions) return;
    handledPrependRevision = controller.timelinePrependRevision;
    if (returning || jumpingToNewest) return;

    // Capture the previous layout before the new slivers change the extent.
    final pos = scroll.position;
    final oldMin = pos.minScrollExtent;
    final clamped = pos.pixels.clamp(oldMin, pos.maxScrollExtent);
    final kind = controller.lastPrependKind;
    final double basePixels;
    if (kind == TimelinePrependKind.refresh) {
      if (clamped - oldMin > 120) return;
      basePixels = oldMin;
    } else if (kind == TimelinePrependKind.gapFill) {
      if (controller.lastPrependBoundaryId != centerPost ||
          clamped > 120 ||
          clamped < -80) return;
      basePixels = 0;
    } else {
      return;
    }
    if (userDragging) {
      pendingReveal = (
        owner: owner,
        oldMinExtent: oldMin,
        basePixels: basePixels,
        kind: kind!,
        boundaryId: controller.lastPrependBoundaryId,
        prependRevision: controller.timelinePrependRevision,
      );
      return;
    }
    startReveal(
      controller: controller,
      owner: owner,
      oldMinExtent: oldMin,
      basePixels: basePixels,
      isGapFill: kind == TimelinePrependKind.gapFill,
      expectedHead: controller.posts.firstOrNull?.id,
    );
  }

  void startReveal({
    required FeedController controller,
    required String owner,
    required double oldMinExtent,
    required double basePixels,
    required bool isGapFill,
    String? expectedHead,
  }) {
    ScrollHoldController? activeHold;
    if (!isGapFill && hasDimensions) {
      final pos = scroll.position;
      if (pos.pixels < oldMinExtent && pos.isScrollingNotifier.value) {
        // Stop iOS overscroll-return spring velocity before prepended slivers
        // make negative pixels in-range (otherwise BallisticScrollActivity's
        // applyNewDimensions turns the upward spring velocity into a downward
        // friction fling past 0).
        activeHold = pos.hold(() {
          activeHold = null;
        });
      }
    }
    void releaseHold() {
      final hold = activeHold;
      activeHold = null;
      if (hold != null && mounted && hasDimensions) {
        hold.cancel();
      }
    }

    unawaited(revealPrependedPosts(
      controller: controller,
      owner: owner,
      oldMinExtent: oldMinExtent,
      basePixels: basePixels,
      isGapFill: isGapFill,
      expectedHead: expectedHead,
      releaseHold: releaseHold,
    ));
  }

  Future<void> revealPrependedPosts({
    required FeedController controller,
    required String owner,
    required double oldMinExtent,
    required double basePixels,
    required bool isGapFill,
    String? expectedHead,
    VoidCallback? releaseHold,
  }) async {
    final revision = ++positionRevision;
    final userInteractionBefore = userInteractionRevision;
    try {
      ScrollPosition? settled;
      for (var attempt = 0; attempt < 4; attempt++) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted ||
            revision != positionRevision ||
            userInteractionBefore != userInteractionRevision ||
            userDragging ||
            !identical(controller, widget.controller) ||
            controller.readingOwner != owner ||
            !hasDimensions) return;
        final candidate = scroll.position;
        settled = candidate;
        final builtExpected =
            expectedHead == null || renderedTimelineHead == expectedHead;
        final extentGrew = isGapFill ||
            candidate.minScrollExtent < oldMinExtent - 1 ||
            candidate.minScrollExtent < basePixels - 1;
        if (builtExpected && extentGrew) break;
      }
      if (settled == null || !settled.hasContentDimensions) return;
      if (!isGapFill &&
          settled.minScrollExtent >= oldMinExtent - 1 &&
          settled.minScrollExtent >= basePixels - 1) return;
      final reveal = math.min(112.0, settled.viewportDimension * 0.22);
      final target = (basePixels - reveal)
          .clamp(settled.minScrollExtent, settled.maxScrollExtent);
      if (target >= basePixels - 1 ||
          ((settled.pixels - target).abs() < 1 &&
              !settled.isScrollingNotifier.value)) return;
      revealingPrepended = true;
      try {
        final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
            MediaQuery.accessibleNavigationOf(context) ||
            !TickerMode.valuesOf(context).enabled;
        if (reduceMotion) {
          scroll.jumpTo(target);
        } else {
          await scroll.animateTo(target,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic);
        }
      } finally {
        if (revision == positionRevision) revealingPrepended = false;
      }
    } finally {
      releaseHold?.call();
    }
  }

  Future<void> snapToTopWithoutReturn() async {
    if (!hasDimensions) return;
    final controller = widget.controller;
    final owner = controller.readingOwner;
    final newestId = controller.posts.firstOrNull?.id;
    if (owner == null || newestId == null) return;
    final pos = scroll.position;
    final needsRecenter = centerPost != newestId;
    if (!needsRecenter && (pos.pixels - pos.minScrollExtent).abs() < 1) return;
    await settleRecenterAfterRevision(
        controller, owner, controller.readingRevision,
        joinedHead: newestId);
  }

  Future<void> settleRecenterAfterRevision(
      FeedController controller, String owner, int targetRevision,
      {String? joinedHead}) async {
    // A reading revision also changes positionRevision during the next build.
    final userInteractionBefore = userInteractionRevision;
    bool current() =>
        mounted &&
        identical(controller, widget.controller) &&
        controller.readingOwner == owner &&
        controller.readingRevision == targetRevision;
    jumpingToNewest = true;
    revealingPrepended = false;
    pendingReveal = null;
    try {
      final pos = scroll.position;
      scroll.jumpTo(0.0.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      if (joinedHead != null && centerPost != joinedHead) {
        setState(() => centerPost = joinedHead);
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!current() ||
          userInteractionBefore != userInteractionRevision ||
          !hasDimensions) return;
      if (joinedHead != null ||
          (controller.posts.isNotEmpty &&
              controller.readingAnchor == controller.posts.first.id) ||
          (!homeReadingEnabled &&
              FeedRefreshSettings.refreshOrder.value ==
                  FeedRefreshOrder.newestFirst)) {
        final settled = scroll.position;
        if ((settled.pixels - settled.minScrollExtent).abs() >= 0.5) {
          scroll.jumpTo(settled.minScrollExtent);
        }
        if (joinedHead != null) controller.rememberPost(joinedHead);
      }
    } finally {
      if (current()) jumpingToNewest = false;
    }
  }

  Future<void> refreshFeed() async {
    if (!mounted || widget.sessionPending) return;
    final controller = widget.controller;
    final hadPosts = controller.posts.isNotEmpty;
    if (!controller.refreshing) {
      final allowed = await widget.onRefresh?.call();
      if (allowed == false ||
          !mounted ||
          !identical(controller, widget.controller) ||
          widget.sessionPending) return;
    }
    final joining = controller.refreshing;
    final snapToNewest =
        FeedRefreshSettings.refreshOrder.value == FeedRefreshOrder.newestFirst;
    final persistentNewest = controller.readingOwner != null && snapToNewest;
    final posBefore =
        persistentNewest && hasDimensions ? scroll.position : null;
    final displacedBefore = posBefore != null &&
        (posBefore.pixels - posBefore.minScrollExtent >= 120 ||
            (controller.posts.isNotEmpty &&
                centerPost != controller.posts.first.id));
    final savedBefore = !joining &&
            persistentNewest &&
            returnToReadingEnabled &&
            returnOffer.target == null &&
            displacedBefore
        ? captureCurrentReadingPosition()
        : null;
    final beforeMetrics = savedBefore == null || posBefore == null
        ? null
        : FixedScrollMetrics(
            minScrollExtent: posBefore.minScrollExtent,
            maxScrollExtent: posBefore.maxScrollExtent,
            pixels: posBefore.pixels,
            viewportDimension: posBefore.viewportDimension,
            axisDirection: posBefore.axisDirection,
            devicePixelRatio: posBefore.devicePixelRatio,
          );
    setState(() {
      indicatorRefreshing = true;
      if (!persistentNewest) resetReturnTracking();
    });
    try {
      if (joining) {
        await controller.waitForRefresh();
        if (mounted &&
            identical(controller, widget.controller) &&
            snapToNewest &&
            controller.readingOwner != null &&
            controller.posts.isNotEmpty) {
          await snapToTopWithoutReturn();
        }
      } else {
        await controller.refresh(snapToNewest: snapToNewest);
        if (mounted &&
            identical(controller, widget.controller) &&
            controller.error == null &&
            savedBefore != null &&
            beforeMetrics != null &&
            returnToReadingEnabled &&
            returnOffer.target == null) {
          returnOffer.beforeJump(beforeMetrics, () => savedBefore,
              recenter: true);
        }
      }
      if (mounted &&
          identical(controller, widget.controller) &&
          (hadPosts || controller.posts.isNotEmpty)) {
        if (controller.error case final error?) {
          final message = ui(context, error.displayMessage).trim();
          showAppToast(
            context,
            message.isEmpty
                ? ui(context, Copy.unableToRefreshTryAgain)
                : message,
            tone: AppToastTone.error,
          );
        }
      }
    } finally {
      if (mounted) setState(() => indicatorRefreshing = false);
    }
  }
}
