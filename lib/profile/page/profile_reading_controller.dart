import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../../feed/feed_data.dart';
import '../../l10n/app_localizations.dart';
import '../../reading/reading_position.dart';
import '../../reading/reading_position_settings.dart';
import '../../reading/return_to_reading_controller.dart';
import '../../ui/app_ui.dart';
import '../profile_api.dart';
import '../profile_reading.dart';
import '../profile_sections.dart';
import 'profile_page_controller.dart';
import 'profile_section_coordinator.dart';

extension ProfileReadingController on ProfilePageController {
  String get readingScope => jsonEncode({
        'section': sectionId,
        'filter': sectionFilters[sectionId],
        'source': selectedSection == null ? null : sectionKey(selectedSection!),
        'original': originalOnly,
        if (postFilterMode == ProfilePostFilter.liked) 'postFilter': 'liked',
      });
  ProfileSectionPage get _readingPage => showPosts
      ? ProfileSectionPage(posts: feed.posts, next: feed.nextCursor)
      : sectionState?.data ?? const ProfileSectionPage();
  List<String> _readingIds(ProfileSectionPage page) => [
        for (final post in page.posts)
          if (post.id.isNotEmpty) 'post:${post.id}',
        for (final image in page.images)
          if (image.fullUrl.isNotEmpty) 'image:${image.fullUrl}',
      ];
  ProfileReadingEntry? get resumeEntry {
    final state = profileReading;
    if (state == null ||
        !showPosts ||
        !state.loaded ||
        !state.isCurrent ||
        !state.show ||
        !ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
            .value ||
        restricted ||
        restoringReading) return null;
    final entry = offeredReading[readingScope] ?? offeredLast;
    if (entry == null) return null;
    final section = canonicalProfileSection(entry.section);
    final primary = sections.where((s) => s.id == section).firstOrNull;
    if (primary == null && !(sections.isEmpty && entry.section == 'feed')) {
      return null;
    }
    if (primary != null && !primary.isPosts) return null;
    if (primary == null && section != 'feed') return null;
    final filter = canonicalProfileFilter(section, entry.filter);
    if (filter != null && primary?.filters.any((f) => f.id == filter) != true)
      return null;
    return entry;
  }

  (String, String?, ProfilePostFilter) get _readingSelection =>
      (sectionId, sectionFilters[sectionId], postFilterMode);

  bool get routeGestureInProgress =>
      ModalRoute.of(context)?.navigator?.userGestureInProgress == true;

  bool get _routeAllowsScrollRestore =>
      ModalRoute.isCurrentOf(context) != false && !routeGestureInProgress;

  void changeReadingGeometry(VoidCallback change) {
    final state = profileReading;
    final position = hasBrowsed && !restoringReading && state?.isCurrent == true
        ? readingViewport.capture(outerScroll, _readingIds(_readingPage))
        : null;
    final revision = readingRevision, selection = _readingSelection;
    update(change);
    if (position == null) return;
    unawaited(readingViewport.restore(
        position, outerScroll, _readingIds(_readingPage),
        isCurrent: () =>
            mounted &&
            revision == readingRevision &&
            selection == _readingSelection &&
            state!.isCurrent &&
            _routeAllowsScrollRestore));
  }

  Future<void> loadReading(ProfileReading state) async {
    await state.load();
    if (!mounted || !identical(profileReading, state) || !state.isCurrent)
      return;
    update(() {
      offeredReading = Map.of(state.entries);
      offeredLast = state.latest;
      lastSeenOnEntry = state.latestSeen;
    });
    scheduleRecordSeen();
  }

  bool get _chronologicalFeed =>
      showPosts && postFilterMode == ProfilePostFilter.all;

  LatestSeenPost? get lastSeenPrompt {
    final saved = lastSeenOnEntry;
    final state = profileReading;
    if (saved == null ||
        lastSeenDismissed ||
        !_chronologicalFeed ||
        restricted ||
        loading ||
        restoringReading ||
        state?.isCurrent != true ||
        !state!.show ||
        !ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
            .value) return null;
    final top = feed.posts.where((post) => post.pinned != true).firstOrNull;
    return top != null &&
            LatestSeenPost.fromPost(top)?.isNewerThan(saved) == true
        ? saved
        : null;
  }

  void scheduleRecordSeen() {
    if (recordSeenScheduled) return;
    recordSeenScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      recordSeenScheduled = false;
      if (!isSessionCurrent ||
          !_chronologicalFeed ||
          restricted ||
          restoringReading ||
          ModalRoute.of(context)?.isCurrent == false ||
          !ReadingPositionSettings.enabled(
                  ReadingPositionOption.profileRecording)
              .value) return;
      final state = profileReading;
      if (state == null ||
          !state.loaded ||
          !state.isCurrent ||
          !state.recording) {
        return;
      }
      LatestSeenPost? latest = state.latestSeen;
      for (final post in feed.posts) {
        if (!readingViewport.isVisible(outerScroll, 'post:${post.id}'))
          continue;
        final candidate = LatestSeenPost.fromPost(post);
        if (candidate != null && candidate.isNewerThan(latest))
          latest = candidate;
      }
      if (latest != null && !identical(latest, state.latestSeen)) {
        unawaited(state.rememberLatestSeen(latest).catchError((Object _) {}));
      }
    });
  }

  Future<void> jumpToLastSeen() async {
    final saved = lastSeenPrompt;
    if (saved == null || jumpingToLastSeen || !_routeAllowsScrollRestore) {
      return;
    }
    unawaited(AppHaptics.light(context));
    final revision = ++readingRevision;
    final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    bool current() =>
        isSessionCurrent &&
        readingRevision == revision &&
        _chronologicalFeed &&
        _routeAllowsScrollRestore;
    update(() => jumpingToLastSeen = true);
    try {
      bool containsAnchor() => feed.posts.any((post) => post.id == saved.id);
      for (var page = 0;
          page < 4 &&
              current() &&
              !containsAnchor() &&
              feed.hasMore &&
              !feed.loading &&
              feed.error == null;
          page++) {
        await feed.loadMore();
      }
      if (!current()) return;
      update(() => lastSeenDismissed = true);
      final found = containsAnchor() &&
          await readingViewport.restore(
            ReadingPosition(
                id: 'post:${saved.id}',
                leading: 12,
                pixels: outerScroll.offset),
            outerScroll,
            feed.posts.map((post) => 'post:${post.id}').toList(),
            isCurrent: current,
            animation: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 260),
          );
      if (current() && !found) {
        showAppToast(
            context, AppLocalizations.of(context)!.profileLastSeenMissing);
      }
    } finally {
      if (mounted) update(() => jumpingToLastSeen = false);
    }
  }

  void captureReading() {
    final state = profileReading;
    if (state == null ||
        !showPosts ||
        !state.loaded ||
        !state.isCurrent ||
        !state.recording ||
        !ReadingPositionSettings.enabled(ReadingPositionOption.profileRecording)
            .value ||
        restricted ||
        restoringReading ||
        loading ||
        ModalRoute.of(context)?.isCurrent == false) return;
    final page = _readingPage;
    final position = readingViewport.capture(outerScroll, _readingIds(page));
    if (position == null) return;
    pendingReading = ProfileReadingEntry(
        scope: readingScope,
        section: sectionId,
        filter: sectionFilters[sectionId],
        originalOnly: originalOnly,
        postFilter: postFilterMode,
        position: position,
        page: page);
  }

  void commitReading() {
    readingTimer?.cancel();
    final entry = pendingReading, state = profileReading;
    pendingReading = null;
    if (entry != null &&
        state != null &&
        !restricted &&
        ReadingPositionSettings.enabled(ReadingPositionOption.profileRecording)
            .value) unawaited(state.remember(entry).catchError((Object _) {}));
  }

  bool observeReading(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical)
      return false;
    if ((notification is ScrollStartNotification &&
            notification.dragDetails != null) ||
        (notification is UserScrollNotification &&
            notification.direction != ScrollDirection.idle)) {
      readingRevision++;
      readingGesture = true;
      hasBrowsed = true;
    }
    if (readingGesture && !restoringReading) {
      if (notification is ScrollUpdateNotification &&
          (notification.scrollDelta ?? 0) > 0) {
        final scrolledPast = notification.metrics.extentBefore;
        final lastSeenThreshold =
            math.max(600.0, MediaQuery.sizeOf(context).height * 0.85);
        final resumeThreshold =
            ReturnToReadingController.dismissDistance(notification.metrics);
        if (!lastSeenDismissed &&
            !jumpingToLastSeen &&
            lastSeenPrompt != null &&
            scrolledPast >= lastSeenThreshold) {
          update(() {
            lastSeenDismissed = true;
            if (scrolledPast >= resumeThreshold) {
              resumeDismissed = true;
            }
          });
        } else if (!resumeDismissed &&
            resumeEntry != null &&
            lastSeenPrompt == null &&
            scrolledPast >= resumeThreshold) {
          update(() => resumeDismissed = true);
        }
      }
      readingTimer?.cancel();
      readingTimer = Timer(const Duration(milliseconds: 300), () {
        captureReading();
        commitReading();
      });
    }
    if (notification is ScrollEndNotification) {
      readingGesture = false;
      captureReading();
      commitReading();
      scheduleRecordSeen();
    }
    return false;
  }

  Future<void> readingOption({bool? record, bool? display}) async {
    final state = profileReading;
    if (state == null) return;
    if (record == false) {
      readingTimer?.cancel();
      pendingReading = null;
    }
    try {
      await state.setOptions(record: record, display: display);
    } catch (_) {
      if (mounted && state.isCurrent)
        showAppToast(
            context, AppLocalizations.of(context)!.readingPositionSaveFailed,
            tone: AppToastTone.error);
    }
  }

  Future<void> resumeReading() async {
    final entry = resumeEntry, state = profileReading;
    if (entry == null ||
        state == null ||
        !showPosts ||
        loading ||
        restoringReading ||
        !_routeAllowsScrollRestore) return;
    commitReading();
    final revision = ++readingRevision;
    final oldFilterMode = postFilterMode;
    update(() {
      restoringReading = true;
      sectionId = canonicalProfileSection(entry.section);
      if (entry.filter == null) {
        sectionFilters.remove(sectionId);
      } else {
        sectionFilters[sectionId] =
            canonicalProfileFilter(sectionId, entry.filter)!;
      }
      postFilterMode = entry.postFilter;
    });
    try {
      if (showPosts) {
        if (postFilterMode != oldFilterMode) feed.reset();
        feed.resumeReadingPage(
            FeedPage(posts: entry.page.posts, next: entry.page.next));
      } else {
        final section = sectionState;
        if (section == null) return;
        section.resumeReadingPage(entry.page);
      }
      final viewport = readingViewport;
      final selection = _readingSelection;
      final ids = _readingIds(_readingPage);
      final restored = await viewport.restore(entry.position, outerScroll, ids,
          isCurrent: () =>
              mounted &&
              revision == readingRevision &&
              state.isCurrent &&
              selection == _readingSelection &&
              _routeAllowsScrollRestore);
      if (!mounted || revision != readingRevision) return;
      viewport.retain(ids);
      update(() {
        restoringReading = false;
        if (restored) {
          offeredReading.remove(entry.scope);
          if (offeredLast?.scope == entry.scope) offeredLast = null;
        }
      });
      if (restored) {
        hasBrowsed = true;
        captureReading();
        commitReading();
      }
    } finally {
      if (mounted && revision == readingRevision && restoringReading) {
        update(() => restoringReading = false);
      }
    }
  }

  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (hasBrowsed &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused)) {
      captureReading();
      commitReading();
    }
  }
}
