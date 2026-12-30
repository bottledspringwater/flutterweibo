import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_data.dart';
import '../../l10n/ui_text.dart';
import '../../search/search_api.dart';
import '../../session/app_mutation_bus.dart';
import '../../session/request_scheduler.dart';
import '../profile_api.dart';
import '../profile_reading.dart';
import 'profile_page_controller.dart';
import 'profile_reading_controller.dart';
import 'profile_relationship_actions.dart';
import 'profile_section_coordinator.dart';

/// Cohesive paging, caching, enrichment, and mutation-sync helpers for
/// [ProfilePageController].
extension ProfileControllerHelpers on ProfilePageController {
  String get _feedCacheKey => postFilterMode == ProfilePostFilter.liked
      ? 'feed:liked'
      : 'feed:$originalOnly';

  void persistFeedSnapshot() {
    if (!feed.loading &&
        feed.error == null &&
        feed.attempted &&
        profileCache != null) {
      unawaited(profileCache!
          .saveFeed(
              _feedCacheKey, FeedPage(posts: feed.posts, next: feed.nextCursor))
          .catchError((Object _) {}));
    }
  }

  Future<void> _restoreFeed() async {
    final cache = profileCache, key = _feedCacheKey;
    if (cache == null || feed.attempted) return;
    final saved = await cache.loadFeed(key);
    if (isSessionCurrent &&
        !feed.attempted &&
        key == _feedCacheKey &&
        identical(profileCache, cache) &&
        saved != null) {
      feed.restoreCachedPage(saved);
    }
  }

  Future<void> refreshFeedSnapshot() async {
    await _restoreFeed();
    if (isSessionCurrent) await feed.refresh();
  }

  void _persistProfile() {
    final p = userProfile, cache = profileCache;
    if (p == null || cache == null) return;
    unawaited(cache
        .saveProfile(UserProfile(
            uid: p.uid,
            name: p.name,
            description: p.description,
            containerId: p.containerId,
            avatar: p.avatar,
            covers: coverUrls,
            followers: p.followers,
            followersDisplay: p.followersDisplay,
            following: p.following,
            postsCount: p.postsCount,
            verifiedReason: p.verifiedReason,
            ipLocation: ipLocation,
            identity: p.identity,
            sections: sections))
        .catchError((Object _) {}));
  }

  Future<Map<String, dynamic>> readHeaderJson(Uri uri) {
    final query = uri.queryParameters;
    if (uri.path == '/ajax/statuses/mymblog' &&
        query['uid'] == widget.uid &&
        (query['page'] ?? '1') == '1' &&
        (query['feature'] ?? '0') == '0' &&
        !query.containsKey('since_id')) {
      final generation = loadGeneration;
      return headerReads.putIfAbsent(
          uri,
          () => ReadDemand.whileCurrent(
              () => isSessionCurrent && generation == loadGeneration,
              () => sessionJson(uri)));
    }
    if (uri.path == '/ajax/profile/info' ||
        (uri.path == '/api/container/getIndex' &&
            uri.queryParameters['type'] == 'uid' &&
            !uri.queryParameters.containsKey('containerid'))) {
      final generation = loadGeneration;
      return headerReads.putIfAbsent(
          uri,
          () => ReadDemand.whileCurrent(
                  () =>
                      isSessionCurrent &&
                      (generation == loadGeneration || generation == 0),
                  () async {
                if ((profileOwner != null || loadGeneration <= 1) &&
                    uri.host == 'm.weibo.cn' &&
                    uri.queryParameters['value'] == widget.uid) {
                  try {
                    final desktop = readHeaderJson(Uri.https('weibo.com',
                        '/ajax/profile/info', {'uid': widget.uid}));
                    // Keep a slow optional desktop endpoint from stalling guest profiles.
                    final json = profileOwner == null
                        ? await desktop
                            .timeout(const Duration(milliseconds: 40))
                        : await desktop;
                    final header = ProfileApi.mobileHeader(json, widget.uid);
                    if (header != null) return header;
                  } catch (_) {
                    // A mobile-only session can still load the profile.
                  }
                }
                return sessionJson(uri);
              }));
    }
    return sessionJson(uri);
  }

  Future<FeedPage> loadProfileFeedPage(FeedCursor? cursor) async {
    if (postFilterMode == ProfilePostFilter.liked)
      return _loadLikedPosts(cursor);
    if (originalOnly) {
      final result =
          await SearchApi(getJson: sessionJson, profileUid: widget.uid)
              .scopedSearch('', SearchKind.profile,
                  page: integer(cursor?.parameters['page']) ?? 1,
                  cursor: cursor,
                  profileFilters: const {'hasori': '1'});
      return FeedPage(posts: result.posts, next: result.next);
    }
    if (cursor != null) return loadPosts(cursor);
    final first = await profileApi.cached(widget.uid, 'firstFeed', () async {
      feedUsesMobileFallback = false;
      unawaited(refreshOwnPins());
      final page = await loadPosts(null);
      return (page, feedUsesMobileFallback);
    });
    feedUsesMobileFallback = first.$2;
    return first.$1;
  }

  Future<FeedPage> _loadLikedPosts(FeedCursor? cursor) async {
    var page = integer(cursor?.parameters['page']) ?? 1;
    for (var attempt = 0; attempt < 3; attempt++, page++) {
      final Map<String, dynamic> json;
      try {
        json = await sessionJson(
            Uri.https('weibo.com', '/ajax/statuses/likelist', {
          'uid': widget.uid,
          'page': '$page',
          'with_total': 'true',
        }));
        requireSuccess(json);
      } on FeedException catch (error) {
        if (error.httpStatus == 403 &&
            !error.rateLimited &&
            !error.needsSession) {
          return const FeedPage(posts: []);
        }
        rethrow;
      }
      final data = asMap(json['data']);
      final rows = data['list'];
      if (rows is! List) {
        throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
      }
      final activeRows =
          rows.where((row) => integer(asMap(row)['deleted']) != 1).toList();
      final count = integer(json['count'] ?? data['count']) ?? 0;
      final total =
          integer(data['total_number'] ?? data['total'] ?? json['total']) ?? 0;
      final last = integer(json['total_page'] ?? data['total_page']) ??
          (count > 0 && total > 0 ? (total / count).ceil() : null);
      final hasNext = last != null
          ? page < last
          : rows.length >= 10 && weiboFlag(data['bottom_tips_visible']) != true;
      if (hasNext && rows.isNotEmpty && activeRows.isEmpty) continue;
      final parsed = FeedPage.fromJson({
        'ok': 1,
        'data': {'statuses': activeRows},
      });
      return FeedPage(
          posts: parsed.posts,
          filteredAds: parsed.filteredAds,
          next: hasNext ? FeedCursor({'page': '${page + 1}'}) : null);
    }
    throw const FeedException(Copy.noUsableContentReturnedTryAgainLater);
  }

  void syncProfileOnVisible() {
    if (!isSessionCurrent ||
        loading ||
        changingFollow ||
        ModalRoute.isCurrentOf(context) == false ||
        routeGestureInProgress) {
      return;
    }
    final nearTop = !outerScroll.hasClients || outerScroll.offset <= 120.0;
    final backedOff = AppMutationBus.instance.isBackedOff(profileScope);
    final stale = nearTop &&
        (lastSyncedAt == null ||
            clock.now().difference(lastSyncedAt!) >=
                widget.revisitRefreshInterval);
    final hasError = profileError != null ||
        (selfTab == null && showPosts && feed.error != null) ||
        (selfTab == null && !showPosts && sectionState?.error != null);
    if (!loadedInitial ||
        pendingRefresh ||
        (!backedOff && (hasError || postsDirty || stale))) {
      pendingRefresh = false;
      unawaited(loadProfile());
    }
  }

  void _recordFeedSyncOutcome({
    required DateTime startedAt,
    required bool syncPosts,
  }) {
    final bus = AppMutationBus.instance;
    if (syncPosts && feed.error?.rateLimited == true) {
      bus.recordRateLimit(profileScope);
    } else if (!syncPosts || (feed.error == null && !feed.loading)) {
      final changedDuringLoad = widget.embedded &&
          bus.isDirty(AppMutationDomain.myPosts,
              since: startedAt, ownerUid: widget.uid);
      lastSyncedAt = changedDuringLoad ? startedAt : clock.now();
      bus.recordSuccess(profileScope);
      if (widget.embedded && syncPosts && !changedDuringLoad) {
        bus.clearDirty(AppMutationDomain.myPosts, ownerUid: widget.uid);
      }
    }
  }

  void _handleProfileLoadError(Object error) {
    if (error is FeedException && error.rateLimited) {
      AppMutationBus.instance.recordRateLimit(profileScope);
    }
    final classified = classifyUnexpectedError(
      error,
      fallbackMessage: Copy.unableToLoadThisProfileTryAgain2,
      diagnostics: DiagnosticLog.app,
    );
    update(() {
      profileError = classified.displayMessage;
      errorDiagnosticTag = classified.diagnosticTag;
    });
  }

  Future<void> loadProfile() async {
    if (!isSessionCurrent || loading || changingFollow) return;
    if (loadedInitial || postsDirty) {
      headerReads.clear();
      ProfileMemoryCache.invalidate(profileOwner, widget.uid);
    }
    loadedInitial = true;
    final startedAt = clock.now();
    final refresh = userProfile != null;
    final generation = ++loadGeneration;
    final cachedRelation = refresh
        ? null
        : ProfileRelationCache.readDetail(profileOwner, widget.uid);
    update(() {
      loading = true;
      profileError = null;
      errorDiagnosticTag = null;
      if (!refresh) {
        resetDesktopEnrichment();
        detailRelation =
            cachedRelation?.hasSummary == true ? cachedRelation : null;
      }
    });
    // Share the desktop response with the header and relationship reads.
    unawaited(_loadEngagement(
      generation,
      loadDetail: !widget.embedded &&
          !restricted &&
          (refresh || cachedRelation == null),
    ));
    try {
      final cache = profileCache;
      if (userProfile == null && cache != null) {
        final saved = await cache.loadProfile();
        if (!isSessionCurrent || generation != loadGeneration) return;
        if (saved != null) {
          update(() {
            userProfile = saved;
            updateSections();
          });
          await _restoreFeed();
        }
      }
      final profile = await profileApi.fetch(widget.uid);
      if (!isSessionCurrent || generation != loadGeneration) return;
      update(() {
        userProfile = profile;
        updateSections();
      });
      _persistProfile();
      if (!isKnownSelf) {
        if (refresh && followActions != null) {
          unawaited(loadFollowState());
        }
        if (refresh) {
          await loadBlockState();
        } else {
          await blockRead;
        }
      }
      if (!isSessionCurrent || generation != loadGeneration) return;
      if (!restricted && !showPosts) {
        final section = sectionState;
        await section?.refresh();
        if (!isSessionCurrent ||
            generation != loadGeneration ||
            section?.error != null ||
            section?.loading == true) return;
      }
      final syncPosts = postsDirty ||
          ((showPosts || restricted) && (selfTab == null || !feed.attempted));
      if (syncPosts) {
        if ((profile.containerId != null || sections.any((s) => s.isPosts)) &&
            !restricted) {
          await feed.refresh();
        } else {
          feed.reset();
        }
      }
      if (!isSessionCurrent || generation != loadGeneration) return;
      _recordFeedSyncOutcome(startedAt: startedAt, syncPosts: syncPosts);
    } catch (error) {
      if (isSessionCurrent && generation == loadGeneration) {
        _handleProfileLoadError(error);
      }
    } finally {
      if (isSessionCurrent && generation == loadGeneration) {
        update(() => loading = false);
        // Desktop sections may have arrived (and changed the selected section
        // key) while this load was running; start that controller now.
        kickSelectedSectionIfUnattempted();
      }
    }
  }

  Future<void> _loadEngagement(int generation,
      {bool loadDetail = false}) async {
    try {
      final desktop = await profileApi.fetchDesktop(widget.uid);
      if (isSessionCurrent && generation == loadGeneration) {
        changeReadingGeometry(() => applyDesktopEnrichment(desktop));
        _persistProfile();
        ensureVideoFiltersIfNeeded(generation);
        if (loadDetail && !widget.embedded && !restricted) {
          unawaited(_loadDetailRelation(generation));
        }
        if (!restricted && !loading) {
          final state = sectionState;
          if (state != null && !state.attempted) unawaited(state.refresh());
          if (showPosts && !feed.attempted && sections.any((s) => s.isPosts)) {
            unawaited(feed.refresh());
          }
        }
      }
    } catch (_) {
      // Optional desktop metrics must not hide the mobile profile or timeline.
    }
  }

  Future<void> _loadDetailRelation(int generation) async {
    try {
      final relation = await profileApi.fetchDesktopDetail(widget.uid);
      if (isSessionCurrent && generation == loadGeneration) {
        changeReadingGeometry(() {
          detailRelation = relation.hasSummary ? relation : null;
        });
      }
    } catch (_) {
      // Optional relationship summary must not block profile loading.
    }
  }
}
