import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../detail/post_actions.dart';
import '../../feed/feed_data.dart';
import '../../ui/app_ui.dart';
import '../profile_api.dart';
import '../profile_section_controller.dart';
import '../profile_sections.dart';
import '../profile_reading.dart';
import 'profile_page_controller.dart';
import 'profile_reading_controller.dart';
import 'profile_scroll_controller.dart';

extension ProfileSectionCoordinator on ProfilePageController {
  ProfileSection? get primarySection =>
      sections.where((s) => s.id == sectionId).firstOrNull;
  ProfileSection? get selectedSection => filteredSection(primarySection);

  ProfileSection? filteredSection(ProfileSection? primary) =>
      primary?.filters
          .where((s) => s.id == sectionFilters[primary.id])
          .firstOrNull ??
      primary;

  bool get showPosts => selectedSection == null || selectedSection!.isPosts;
  String sectionKey(ProfileSection section) =>
      '${section.id}|${section.container}|${section.id == 'newVideo' && section.container != null ? null : section.desktopName}';
  ProfileSectionController? get sectionState =>
      sectionStateFor(selectedSection);

  ProfileSectionController? sectionStateFor(ProfileSection? section) {
    if (section == null || section.isPosts || !section.isSupported) return null;
    final key = sectionKey(section);
    return sectionStates.putIfAbsent(key, () {
      final state = ProfileSectionController(
          restore: () async => profileCache?.loadSection(key),
          save: (page) async => profileCache?.saveSection(key, page),
          // Resolve the latest merged section at request time so late mobile
          // or desktop metadata (e.g. `fallbackContainer`) is never lost.
          load: (cursor) => ProfileSectionsApi(getJson: sessionJson).fetch(
              widget.uid, _latestSectionForKey(key) ?? section,
              cursor: cursor));
      state.addListener(_sectionChanged);
      return state;
    });
  }

  ProfileSection? _latestSectionForKey(String key) {
    for (final primary in sections) {
      if (sectionKey(primary) == key) return primary;
      for (final filter in primary.filters) {
        if (sectionKey(filter) == key) return filter;
      }
    }
    return null;
  }

  /// Starts the currently selected section when metadata changed its key
  /// while a profile load was in flight.
  void kickSelectedSectionIfUnattempted() {
    if (!mounted || !isSessionCurrent || restricted || loading) return;
    final state = sectionState;
    if (state != null && !state.attempted && !state.loading) {
      unawaited(state.refresh());
    }
  }

  void _sectionChanged() {
    if (mounted) update();
  }

  void updateSections() {
    final previous = primarySection;
    final desktopVideo =
        desktopSections.where((s) => s.id == 'newVideo').firstOrNull;
    final normalized = canonicalProfileSection(sectionId,
        label: previous?.label, desktopVideoLabel: desktopVideo?.label);
    if (normalized != sectionId) {
      final filter = sectionFilters.remove(sectionId);
      if (filter != null) {
        sectionFilters[normalized] =
            canonicalProfileFilter(normalized, filter)!;
      }
      sectionId = normalized;
    }
    sections = mergeProfileSections(
        userProfile?.sections ?? const [], desktopSections);
    if (sections.isNotEmpty && !sections.any((s) => s.id == sectionId)) {
      sectionId =
          sections.where((s) => s.isPosts).firstOrNull?.id ?? sections.first.id;
    }
    // The signed-in user's album is always reachable from 「我的」.
    if (widget.embedded && albumSection == null) {
      sections = [
        ...sections,
        const ProfileSection(id: 'album', label: 'album', desktopName: 'album'),
      ];
    }
  }

  void selectSection(
    String id, {
    String? filter,
    bool haptic = true,
    bool saveCurrent = true,
    bool preserveEmbeddedCollapse = false,
    bool restoreOffset = true,
    bool wasCollapsed = false,
    double? currentOffset,
    double? collapseOffset,
  }) {
    if (id == sectionId &&
        (filter == null || filter == sectionFilters[id]) &&
        !preserveEmbeddedCollapse) {
      return;
    }
    if (haptic && id != sectionId) unawaited(AppHaptics.selection(context));
    if (hasBrowsed) {
      captureReading();
      commitReading();
    }
    final revision = ++readingRevision;
    readingGesture = false;
    if (saveCurrent && outerScroll.hasClients)
      sectionOffsets[selectedSection == null
          ? 'feed'
          : sectionKey(selectedSection!)] = outerScroll.offset;
    update(() {
      sectionId = id;
      if (filter != null) sectionFilters[id] = filter;
    });
    ensureVideoFiltersIfNeeded(loadGeneration);
    final state = sectionState;
    if (state != null && !state.attempted) unawaited(state.refresh());
    if (!restoreOffset) return;
    final saved = sectionOffsets[
            selectedSection == null ? 'feed' : sectionKey(selectedSection!)] ??
        0;
    final double offset;
    if (preserveEmbeddedCollapse) {
      offset = wasCollapsed
          ? math.max(saved, collapseOffset ?? 0.0)
          : (currentOffset ?? 0.0);
    } else {
      offset = saved;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && revision == readingRevision && outerScroll.hasClients) {
        outerScroll
            .jumpTo(offset.clamp(0, outerScroll.position.maxScrollExtent));
        selfScrollChanged();
      }
    });
  }

  Future<void> moreSection() async {
    if (showPosts) {
      await feed.loadMore();
    } else {
      await sectionState?.more();
    }
  }

  Future<void> refreshOwnPins() async {
    final store = cacheStore, owner = profileOwner, actions = followActions;
    if (store == null || owner != widget.uid || actions == null) return;
    final cacheGeneration = store.generation;
    final mobileGeneration = actions.generation?.call();
    final desktopGeneration = actions.desktopGeneration?.call();
    // Timestamp the start so a slower refresh cannot undo a newer mutation.
    final observedAt = DateTime.now().microsecondsSinceEpoch;
    try {
      final pins =
          await actions.readProfilePins(widget.uid, readProfile: headerJson);
      if (!mounted ||
          !identical(actions, followActions) ||
          mobileGeneration != actions.generation?.call() ||
          desktopGeneration != actions.desktopGeneration?.call() ||
          !store.isCurrent(widget.uid, cacheGeneration)) return;
      await store.updateProfilePins(widget.uid, pins, observedAt: observedAt);
    } catch (_) {
      // A failed optional refresh must preserve existing pins and feed content.
    }
  }

  Future<FeedPage> loadPosts(FeedCursor? cursor) async {
    Future<FeedPage> loadDesktopPosts(ProfileSection section) async {
      final desktopSection = ProfileSection(
        id: section.id,
        label: section.label,
        desktopName: section.desktopName ?? 'feed',
      );
      final page = await ProfileSectionsApi(
              getJson: cursor == null ? headerJson : sessionJson)
          .fetch(widget.uid, desktopSection, cursor: cursor);
      return FeedPage(posts: page.posts, next: page.next);
    }

    final container = userProfile?.containerId;
    if (cursor != null && feedUsesMobileFallback && container != null) {
      return profileApi.posts(widget.uid, container, cursor);
    }
    final section =
        sections.where((s) => s.isPosts && s.desktopName != null).firstOrNull ??
            const ProfileSection(id: 'feed', label: '', desktopName: 'feed');
    final generation = loadGeneration;
    try {
      return await loadDesktopPosts(section);
    } catch (desktopError) {
      // A manual retry must make a fresh read after a failed shared page.
      if (cursor == null && generation == loadGeneration) {
        headerReads
            .removeWhere((uri, _) => uri.path == '/ajax/statuses/mymblog');
      }
      final expired = desktopError is FeedException &&
          desktopError.needsSession &&
          !desktopError.rateLimited &&
          desktopError.effectiveKind == FeedErrorKind.sessionExpired;
      if (cursor != null ||
          container == null ||
          !isSessionCurrent ||
          ProfileSectionsApi.isAccountChanged(desktopError) ||
          (stopsFetch(desktopError) && !expired)) rethrow;
      try {
        final fallback = await profileApi.posts(widget.uid, container, null);
        feedUsesMobileFallback = true;
        return fallback;
      } catch (mobileError) {
        if (stopsFetch(mobileError) ||
            ProfileSectionsApi.isAccountChanged(mobileError)) rethrow;
      }
      rethrow;
    }
  }

  void ensureVideoFiltersIfNeeded(int generation) {
    if (sectionId != 'newVideo' ||
        videoFiltersLoadedGeneration == generation ||
        !desktopSections.any((s) => s.desktopName == 'newVideo')) {
      return;
    }
    videoFiltersLoadedGeneration = generation;
    unawaited(_loadVideoFilters(generation));
  }

  Future<void> _loadVideoFilters(int generation) async {
    try {
      final filters = await profileApi.fetchVideoFilters(widget.uid);
      if (!isSessionCurrent || generation != loadGeneration) return;
      changeReadingGeometry(() {
        desktopSections = desktopSections
            .map((section) => section.desktopName == 'newVideo'
                ? ProfileSection(
                    id: section.id,
                    label: section.label,
                    desktopName: section.desktopName,
                    filters: filters)
                : section)
            .toList();
        updateSections();
      });
    } catch (_) {
      // Optional sub-tabs must not delay or hide the main catalogue.
    }
  }

  bool get canLoadMore =>
      selfTab == null &&
      !loading &&
      !restoringReading &&
      !restricted &&
      !jumpingToLastSeen &&
      (showPosts
          ? !feed.loading && feed.error == null && feed.hasMore
          : sectionState != null &&
              !sectionState!.loading &&
              sectionState!.error == null &&
              sectionState!.hasMore);

  void applyPostFilter(bool original) => selectPostFilter(
      original ? ProfilePostFilter.original : ProfilePostFilter.all);

  void selectPostFilter(ProfilePostFilter mode) {
    if (!mounted || mode == postFilterMode) return;
    if (hasBrowsed) {
      captureReading();
      commitReading();
    }
    readingRevision++;
    readingGesture = false;
    feed.reset();
    update(() => postFilterMode = mode);
    unawaited(refreshFeed());
  }
}
