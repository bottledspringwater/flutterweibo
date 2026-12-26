import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../reading/reading_position.dart';
import '../../ui/app_ui.dart';
import '../feed_list.dart';
import '../feed_refresh_settings.dart';
import 'feed_list_base.dart';

/// Reading-position tracking, scroll-to-top, jump-to-newest and
/// return-to-reading behavior for [FeedList].
mixin FeedListReadingMixin on FeedListStateBase {
  String? resolveReturnAnchor(ReadingPosition saved) {
    if (postIndexes.containsKey(saved.id)) return saved.id;
    for (final id in saved.neighbours) {
      if (postIndexes.containsKey(id)) return id;
    }
    return null;
  }

  void onHomeReadingSettingChanged() {
    if (!mounted || homeReadingEnabled) return;
    positionRevision++;
    userInteractionRevision++;
    revealingPrepended = false;
    userDragging = false;
    pendingReveal = null;
    resetReturnTracking();
    returning = false;
    jumpingToNewest = false;
    if (FeedRefreshSettings.refreshOrder.value ==
            FeedRefreshOrder.newestFirst &&
        widget.controller.readingOwner != null &&
        widget.controller.posts.isNotEmpty &&
        centerPost != widget.controller.posts.first.id) {
      if (scroll.hasClients && scroll.position.hasContentDimensions) {
        final pos = scroll.position;
        scroll.jumpTo(0.0.clamp(pos.minScrollExtent, pos.maxScrollExtent));
      }
      centerPost = widget.controller.posts.first.id;
    }
    setState(() {});
  }

  ReadingPosition? captureCurrentReadingPosition() {
    if (!scroll.hasClients || widget.controller.posts.isEmpty) return null;
    return readingViewport.capture(
      scroll,
      widget.controller.posts.map((p) => p.id).toList(growable: false),
    );
  }

  Future<void> handleScrollToTop() async {
    if (!scroll.hasClients || !scroll.position.hasContentDimensions) return;
    if (widget.controller.readingOwner != null &&
        widget.controller.posts.isNotEmpty &&
        homeReadingEnabled) {
      return showNewest(haptic: false);
    }
    final position = scroll.position;
    if (returnToReadingEnabled) {
      returnOffer.beforeJump(position, captureCurrentReadingPosition);
    }
    if ((position.pixels - position.minScrollExtent).abs() >= 1) {
      scroll.jumpTo(position.minScrollExtent);
    }
  }

  Future<void> showNewest({bool haptic = true}) async {
    if (!scroll.hasClients || !scroll.position.hasContentDimensions) return;
    final position = scroll.position;
    final newestId = widget.controller.posts.firstOrNull?.id;
    final needsRecenter = widget.controller.readingOwner != null &&
        newestId != null &&
        centerPost != newestId;
    if (returnToReadingEnabled) {
      returnOffer.beforeJump(position, captureCurrentReadingPosition,
          recenter: needsRecenter);
    }
    if (!needsRecenter &&
        (position.pixels - position.minScrollExtent).abs() < 1) {
      return;
    }
    if (haptic) unawaited(AppHaptics.light(context));
    final revision = ++positionRevision;
    revealingPrepended = false;
    pendingReveal = null;
    jumpingToNewest = true;
    try {
      if (needsRecenter) {
        // Stop any momentum at zero before re-centering so Viewport never
        // clamps or bounces from a stale negative scroll offset.
        scroll.jumpTo(
          0.0.clamp(position.minScrollExtent, position.maxScrollExtent),
        );
        if (!mounted || revision != positionRevision) return;
        setState(() {
          centerPost = newestId;
        });
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || revision != positionRevision || !scroll.hasClients) {
          return;
        }
        final settled = scroll.position;
        if (settled.hasContentDimensions &&
            (settled.pixels - settled.minScrollExtent).abs() >= 0.5) {
          scroll.jumpTo(settled.minScrollExtent);
        }
      } else {
        scroll.jumpTo(position.minScrollExtent);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || revision != positionRevision || !scroll.hasClients) {
          return;
        }
        final settled = scroll.position;
        if (settled.hasContentDimensions &&
            (settled.pixels - settled.minScrollExtent).abs() >= 1) {
          scroll.jumpTo(settled.minScrollExtent);
        }
      }
    } finally {
      if (revision == positionRevision) {
        jumpingToNewest = false;
      }
    }
  }

  Future<void> returnToReading() async {
    BottomTabTapGuardScope.maybeOf(context)?.call();
    final saved = returnOffer.target, controller = widget.controller;
    if (saved == null || returning) return;
    unawaited(AppHaptics.light(context));
    returnOffer.dismiss();
    final anchorId = resolveReturnAnchor(saved);
    if (anchorId == null) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('zh'));
      showAppToast(context, strings.returnToReadingUpdated);
      return;
    }
    final owner = controller.readingOwner, revision = ++positionRevision;
    pendingReveal = null;
    final readingRevision = controller.readingRevision;
    final canRecenter = owner != null && centerPost != anchorId;
    if (canRecenter &&
        scroll.hasClients &&
        scroll.position.hasContentDimensions) {
      final pos = scroll.position;
      scroll.jumpTo(0.0.clamp(pos.minScrollExtent, pos.maxScrollExtent));
    }
    setState(() {
      returning = true;
      if (canRecenter) centerPost = anchorId;
    });
    final target = canRecenter
        ? ReadingPosition(
            id: saved.id,
            leading: saved.leading,
            pixels: 0.0,
            neighbours: saved.neighbours,
          )
        : saved;
    final restored = await readingViewport.restore(target, scroll,
        controller.posts.map((p) => p.id).toList(growable: false),
        isCurrent: () =>
            mounted &&
            revision == positionRevision &&
            identical(controller, widget.controller) &&
            owner == controller.readingOwner &&
            readingRevision == controller.readingRevision);
    if (!mounted) return;
    setState(() => returning = false);
    if (restored) {
      saveReadingPosition();
    } else if (revision == positionRevision &&
        identical(controller, widget.controller) &&
        owner == controller.readingOwner &&
        readingRevision == controller.readingRevision &&
        resolveReturnAnchor(saved) == null) {
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('zh'));
      showAppToast(context, strings.returnToReadingUpdated);
    }
  }

  /// Opportunistically prunes unmounted keys from [postKeys] so long scroll
  /// sessions stay O(mounted rows), then inspects mounted [RenderBox]es in
  /// feed order and stops once past the viewport bottom.
  void saveReadingPosition() {
    if (!scroll.hasClients || widget.controller.readingOwner == null) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      return;
    }
    final position = scroll.position;
    if (!position.hasPixels || !position.hasViewportDimension) return;
    syncPostIndexes(widget.controller.posts);
    if (postKeys.isEmpty) return;

    final candidates = <({int index, String id, RenderBox box})>[];
    postKeys.removeWhere((id, key) {
      final index = postIndexes[id];
      if (index == null) return true;
      final element = key.currentContext;
      if (element == null || !element.mounted) return true;
      final renderObject = element.findRenderObject();
      if (renderObject is RenderBox &&
          renderObject.attached &&
          renderObject.hasSize) {
        candidates.add((index: index, id: id, box: renderObject));
      }
      return false;
    });
    if (candidates.isEmpty) return;
    candidates.sort((a, b) => a.index.compareTo(b.index));

    final pixels = position.pixels;
    final viewportBottom = position.viewportDimension;
    final minVisibleEnd = widget.topContentInset + 1;
    String? visibleId;
    var best = double.infinity;
    for (final (:id, :box, index: _) in candidates) {
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) continue;
      final start = viewport.getOffsetToReveal(box, 0).offset - pixels;
      if (start >= viewportBottom) break;
      if (start + box.size.height <= minVisibleEnd || start >= best) continue;
      visibleId = id;
      best = start;
    }
    if (visibleId != null) widget.controller.rememberPost(visibleId);
  }

  bool hasScrolledDownToReturnTarget(
    ReadingPosition saved,
    double pixels,
  ) {
    if (widget.controller.readingOwner != null &&
        postIndexes.containsKey(saved.id)) {
      if (centerPost == saved.id) {
        return pixels >= saved.pixels;
      }
      final savedIndex = postIndexes[saved.id]!;
      final box = postKeys[saved.id]?.currentContext?.findRenderObject();
      if (box != null && box.attached) {
        final viewport = RenderAbstractViewport.maybeOf(box);
        if (viewport != null) {
          final start = viewport.getOffsetToReveal(box, 0).offset - pixels;
          return start <= saved.leading;
        }
      }
      for (final entry in postKeys.entries) {
        if (entry.value.currentContext == null) continue;
        final visibleIndex = postIndexes[entry.key];
        if (visibleIndex == null || visibleIndex <= savedIndex) continue;
        if (readingViewport.isVisible(scroll, entry.key)) {
          return true;
        }
      }
      return false;
    }
    return pixels >= saved.pixels;
  }

  Widget buildReturnOverlay(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Positioned(
      left: 16,
      right: 16,
      bottom: 12 +
          math.max(
            widget.bottomOverlayClearance ?? 0,
            MediaQuery.paddingOf(context).bottom,
          ),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ReadingFeedButton(
          label: strings.returnToReading,
          icon: Icons.arrow_downward,
          onPressed: returning ? null : returnToReading,
          onDismiss: returning ? null : dismissReturnToReading,
          dismissKey: const ValueKey('feed-return-dismiss'),
          dismissTooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        ),
      ),
    );
  }
}
