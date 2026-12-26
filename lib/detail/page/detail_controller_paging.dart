import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import 'package:flutterweibo/detail/page/detail_controller_state.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/l10n/ui_text.dart';

int countLoadedDetailComments(DetailEntryState state) {
  var count = 0;
  for (final entry in state.entries) {
    count += 1 + (entry.replyCount ?? entry.replies.length);
  }
  return count;
}

bool hasUnloadedFoldedComments(
  DetailEntryState state, {
  required DetailTab selected,
  required int postComments,
}) {
  if (selected != DetailTab.comments ||
      !state.attempted ||
      state.loading ||
      state.hasMore ||
      state.error != null) {
    return false;
  }
  final expectedTotal = math.max(postComments, state.totalNumber ?? 0);
  if (expectedTotal <= 0) return false;
  return state.entries.isEmpty ||
      countLoadedDetailComments(state) < expectedTotal;
}

String? normalizeDetailTrendsText(String? text) {
  final trimmed = text?.trim() ?? '';
  if (trimmed.isEmpty || trimmed == '已加载全部评论') return null;
  return trimmed;
}

double? _tabsTopOffset(GlobalKey tabsKey) {
  final renderObject = tabsKey.currentContext?.findRenderObject();
  final viewport = RenderAbstractViewport.maybeOf(renderObject);
  if (renderObject == null || viewport == null) return null;
  return math.max(0.0, viewport.getOffsetToReveal(renderObject, 0.0).offset);
}

({double? targetOffset, double? anchorSpacer}) computeSortOrderScrollAnchor(
  ScrollController scroll,
  GlobalKey tabsKey,
) {
  if (!scroll.hasClients) return (targetOffset: null, anchorSpacer: null);
  final currentOffset = scroll.offset;
  final tabsTop = _tabsTopOffset(tabsKey);
  final targetOffset =
      tabsTop != null ? math.min(currentOffset, tabsTop) : currentOffset;
  double? anchorSpacer;
  if (targetOffset > 0) {
    final viewportHeight = scroll.position.viewportDimension;
    final anchorBase = tabsTop ?? targetOffset;
    final neededSpacer = targetOffset + viewportHeight - anchorBase - 120;
    if (neededSpacer > 0) anchorSpacer = neededSpacer;
  }
  return (targetOffset: targetOffset, anchorSpacer: anchorSpacer);
}

Future<void> runLoadDetailEntries({
  required DetailEntryState state,
  required DetailTab tab,
  required String postId,
  required String? authorUid,
  required String? cacheScope,
  required PostDetailApi api,
  required bool refresh,
  required bool useCache,
  required bool Function() isMounted,
  required void Function(VoidCallback) update,
}) async {
  if (!refresh && (state.loading || !state.hasMore)) return;
  // A refresh supersedes older pages, including a request started before a write.
  final version = ++state.requestVersion;
  update(() {
    state.loading = true;
    state.error = null;
    state.diagnosticTag = null;
    state.retryRefresh = refresh;
  });
  final page = refresh ? 1 : state.page;
  final cacheToken = PostDetailCache.shared.epoch(postId);
  final cacheable = cacheScope != null &&
      tab == DetailTab.comments &&
      state.order == DetailOrder.hot &&
      page == 1;
  try {
    final cached = useCache && cacheable
        ? PostDetailCache.shared.comments(cacheScope, postId)
        : null;
    final result = cached ??
        await api.fetchEntries(
          postId,
          tab,
          page: page,
          order: tab == DetailTab.comments ? state.order : null,
          cursor: refresh ? null : state.cursor,
          authorUid: authorUid,
        );
    if (cached == null && cacheable && isMounted()) {
      PostDetailCache.shared.putComments(cacheScope, postId, result, cacheToken);
    }
    if (!isMounted() || version != state.requestVersion) return;
    update(() {
      if (refresh) {
        state.entries.clear();
        state.resetFoldedState();
      }
      final ids = state.entries.map((e) => e.id).toSet();
      final fresh = result.entries.where((e) => ids.add(e.id)).toList();
      state.entries.addAll(fresh);
      state.hasMore =
          result.hasMore && (result.cursor != null || fresh.isNotEmpty);
      state.cursor = result.cursor;
      state.page = page + 1;
      state.attempted = true;
      if (result.source == 'desktop') {
        state.desktopTried = true;
        if (result.maxIdType != null) {
          state.lastDesktopMaxIdType = result.maxIdType;
        }
      } else if (result.source == 'mobile' && result.maxIdType != null) {
        state.lastMobileMaxIdType = result.maxIdType;
      }
      if (result.trendsText != null) state.trendsText = result.trendsText;
      if (result.totalNumber != null) state.totalNumber = result.totalNumber;
    });
  } catch (error) {
    if (isMounted() && version == state.requestVersion) {
      final classified =
          classifyDetailError(error, Copy.unableToLoadTheListTryAgain);
      update(() {
        state.error = classified.displayMessage;
        state.diagnosticTag = classified.diagnosticTag;
      });
    }
  } finally {
    if (isMounted() && version == state.requestVersion) {
      update(() => state.loading = false);
    }
  }
}

Future<void> runLoadDetailFoldedComments({
  required DetailEntryState state,
  required String postId,
  required String? authorUid,
  required PostDetailApi api,
  required bool mutating,
  required bool Function() isMounted,
  required void Function(VoidCallback) update,
}) async {
  if (state.loading || state.foldedLoading || state.foldedChecked || mutating) {
    return;
  }
  final version = state.requestVersion;
  update(() {
    state.foldedLoading = true;
    state.foldedError = null;
    state.foldedDiagnosticTag = null;
  });
  try {
    final result = await api.fetchFoldedComments(
      postId,
      authorUid: authorUid,
      order: state.order,
      existingIds: state.entries.map((e) => e.id).toSet(),
      desktopTried: state.desktopTried,
      lastDesktopMaxIdType: state.lastDesktopMaxIdType,
      lastMobileMaxIdType: state.lastMobileMaxIdType,
    );
    if (!isMounted() || version != state.requestVersion) return;
    update(() {
      final ids = state.entries.map((e) => e.id).toSet();
      final fresh = [
        for (final entry in result.entries)
          if (ids.add(entry.id)) entry.withFolded(true),
      ];
      state.entries.addAll(fresh);
      state.foldedChecked = true;
      state.foldedAddedCount = fresh.length;
      if (result.trendsText != null) state.trendsText = result.trendsText;
      if (result.totalNumber != null) state.totalNumber = result.totalNumber;
    });
  } catch (error) {
    if (isMounted() && version == state.requestVersion) {
      final classified =
          classifyDetailError(error, Copy.unableToLoadTheListTryAgain);
      update(() {
        state.foldedError = classified.displayMessage;
        state.foldedDiagnosticTag = classified.diagnosticTag;
      });
    }
  } finally {
    if (isMounted() && version == state.requestVersion) {
      update(() => state.foldedLoading = false);
    }
  }
}
