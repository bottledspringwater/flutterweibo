import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import '../../detail/post_actions.dart';
import '../../detail/post_detail_api.dart';
import '../../diagnostics/diagnostic_log.dart';
import '../../feed/feed_controller.dart';
import '../../feed/feed_data.dart';
import '../../feed/post_embed_cards.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../reading/reading_history.dart';
import '../../reading/reading_position.dart';
import '../../reading/reading_position_settings.dart';
import '../../reading/reading_store.dart';
import '../../search/search_api.dart';
import '../../session/app_mutation_bus.dart';
import '../../session/request_scheduler.dart';
import '../../ui/app_ui.dart';
import '../../widgets/status_bar_scroll_to_top.dart';
import '../profile_api.dart';
import '../profile_cache.dart';
import '../profile_page.dart';
import '../profile_reading.dart';
import '../profile_section_controller.dart';
import '../profile_sections.dart';
import 'profile_reading_controller.dart';
import 'profile_relationship_actions.dart';
import 'profile_scroll_controller.dart';
import 'profile_section_coordinator.dart';

/// Coordinates one mounted profile, including its session and per-tab state.
class ProfilePageController extends ChangeNotifier {
  ProfilePageController(this._host);
  final State<ProfilePage> _host;
  ProfilePage get widget => _host.widget;
  BuildContext get context => _host.context;
  bool get mounted => _host.mounted;

  void update([VoidCallback? change]) {
    change?.call();
    notifyListeners();
  }

  ReadingStore? cacheStore;
  String? profileOwner;
  ProfileCache? _openedCache;
  bool _boundSession = false, _sessionInvalidated = false;
  PostEmbedScope? _sessionScope;
  int? _openedGeneration;
  bool get isSessionCurrent =>
      mounted &&
      !_sessionInvalidated &&
      profileOwner == cacheStore?.owner.value &&
      _openedGeneration == _sessionScope?.sessionGeneration?.call();
  ProfileCache? get profileCache =>
      isSessionCurrent && _openedCache?.isCurrent == true ? _openedCache : null;

  void _sessionChanged() {
    if (!mounted || _sessionInvalidated || isSessionCurrent) return;
    _sessionInvalidated = true;
    readingTimer?.cancel();
    pendingReading = null;
    update();
  }

  Future<Map<String, dynamic>> sessionJson(Uri uri) async {
    if (!isSessionCurrent)
      throw const FeedException(Copy.yourAccountHasChanged);
    final result = await widget.getJson(uri);
    if (!isSessionCurrent)
      throw const FeedException(Copy.yourAccountHasChanged);
    return result;
  }

  String get _feedCacheKey => 'feed:$originalOnly';
  void _persistFeed() {
    if (!feed.loading &&
        feed.error == null &&
        feed.attempted &&
        profileCache != null)
      unawaited(profileCache!
          .saveFeed(
              _feedCacheKey, FeedPage(posts: feed.posts, next: feed.nextCursor))
          .catchError((Object _) {}));
  }

  Future<void> _restoreFeed() async {
    final cache = profileCache, key = _feedCacheKey;
    if (cache == null || feed.attempted) return;
    final saved = await cache.loadFeed(key);
    if (isSessionCurrent &&
        !feed.attempted &&
        key == _feedCacheKey &&
        identical(profileCache, cache) &&
        saved != null) feed.restoreCachedPage(saved);
  }

  Future<void> refreshFeed() async {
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

  final _readingViewports = <String, ReadingViewport>{};
  ReadingViewport get readingViewport =>
      _readingViewports.putIfAbsent(readingScope, ReadingViewport.new);
  ProfileReading? profileReading;
  Map<String, ProfileReadingEntry> offeredReading = {};
  ProfileReadingEntry? offeredLast, pendingReading;
  LatestSeenPost? lastSeenOnEntry;
  bool resumeDismissed = false;
  bool lastSeenDismissed = false, recordSeenScheduled = false;
  bool jumpingToLastSeen = false;
  Timer? readingTimer;
  int readingRevision = 0;
  bool restoringReading = false, readingGesture = false, hasBrowsed = false;

  void _readingChanged() {
    if (mounted) update();
  }

  late final ScrollController outerScroll =
      widget.scrollController ?? ScrollController();
  final activeCover = ValueNotifier<String?>(null);

  /// Embedded self tabs stay alive while hidden so switching keeps state.
  String? selfTab;
  bool nestedDragStartedAtTop = false;
  final visitedSelfTabs = <String>[];
  final selfTabPositions =
      <String, ({ScrollableState scrollable, ScrollPosition position})>{};

  final outerRefreshController = AppRefreshController();
  final selfTabRefreshControllers = <String, AppRefreshController>{};
  AppRefreshController? shellRefresh;

  List<String> _desktopCovers = const [];
  String _desktopIpLocation = '';
  bool? get followsViewer {
    final followState = currentFollowState?.profile.followMe;
    final mobile = userProfile?.followMe;
    final desktop = _desktopFollowMe;
    return followState == true || mobile == true || desktop == true
        ? true
        : followState ?? mobile ?? desktop;
  }

  String get ipLocation {
    final mobile = userProfile?.ipLocation ?? '';
    return mobile.isNotEmpty ? mobile : _desktopIpLocation;
  }

  List<String> get coverUrls {
    final mobile = userProfile?.covers ?? const <String>[];
    return _desktopCovers.length > mobile.length ? _desktopCovers : mobile;
  }

  final pinnedTabsKey = GlobalKey();
  final selfChromeOpacity = ValueNotifier<double>(1);
  final selfTabsPinned = ValueNotifier<double>(0);
  final tabSwipeProgress = ValueNotifier<double?>(null);
  final canScrollToTop = ValueNotifier<bool>(false);

  void selfScrollChanged() {
    if (outerScroll.positions.length != 1) return;
    final offset = outerScroll.offset;
    refreshCanScrollToTop();
    if (widget.embedded && mounted) {
      selfChromeOpacity.value = (1 - offset / 72).clamp(0.0, 1.0);
      final collapse = selfTabsCollapseOffset(context);
      if (collapse > 0) {
        const fade = 20.0;
        selfTabsPinned.value =
            ((offset - (collapse - fade)) / fade).clamp(0.0, 1.0);
      } else {
        selfTabsPinned.value = 0;
      }
    }
  }

  // Only share the two immutable header responses for this load. Action
  // preflight and post-write verification deliberately bypass this map.
  final headerReads = <Uri, Future<Map<String, dynamic>>>{};
  Future<Map<String, dynamic>> headerJson(Uri uri) {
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
                    final desktop = headerJson(Uri.https('weibo.com',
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

  late final profileApi =
      ProfileApi(getJson: headerJson, viewerUid: profileOwner);
  late final detailApi = PostDetailApi(getJson: sessionJson);
  bool originalOnly = false;
  List<ProfileSection> sections = const [], desktopSections = const [];
  String sectionId = 'feed';
  int? videoFiltersLoadedGeneration;
  final sectionFilters = <String, String>{};
  final sectionStates = <String, ProfileSectionController>{};
  final sectionOffsets = <String, double>{};
  bool feedUsesDesktopFallback = false;
  bool get isKnownSelf =>
      widget.embedded || (profileOwner != null && widget.uid == profileOwner);

  late final feed = FeedController(
      diagnostics: DiagnosticLog.app,
      diagnosticTarget: DiagnosticTarget.container,
      diagnosticSource: DiagnosticSource.mobile,
      load: (cursor) async {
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
        final first =
            await profileApi.cached(widget.uid, 'firstFeed', () async {
          feedUsesDesktopFallback = false;
          unawaited(refreshOwnPins());
          final page = await loadPosts(null);
          return (page, feedUsesDesktopFallback);
        });
        feedUsesDesktopFallback = first.$2;
        return first.$1;
      });

  UserProfile? userProfile;
  int? engagement;
  bool? _desktopFollowMe;
  ProfileDetailRelation? detailRelation;
  int loadGeneration = 0;
  Object? profileError;
  String? errorDiagnosticTag;
  bool loading = false;
  bool wasVisible = false;
  bool _loadedInitial = false;
  bool _pendingRefresh = false;
  DateTime? _lastSyncedAt;
  String get profileScope => 'profile:${widget.uid}';
  bool get postsDirty =>
      widget.embedded &&
      AppMutationBus.instance.isDirty(AppMutationDomain.myPosts,
          since: _lastSyncedAt, ownerUid: widget.uid);
  bool blocking = false;
  bool blocked = false;
  ProfileBlockState? blockState;
  Future<void>? blockRead;
  int blockRequest = 0;
  bool get restricted => blocked || blockState?.blockedBy == true;
  bool changingFollow = false;
  UserFollowState? currentFollowState;
  PostActionsApi? followActions;
  int followRequest = 0;

  void _bindRefreshSlot() {
    final slot = widget.embedded ? AppRefreshSlot.maybeOf(context) : null;
    if (identical(slot, shellRefresh)) return;
    shellRefresh?.setFallback(null);
    shellRefresh = slot;
    slot?.setFallback(manualRefresh);
  }

  void deactivate() {
    shellRefresh?.setFallback(null);
    shellRefresh = null;
  }

  void didChangeDependencies() {
    _bindRefreshSlot();
    final visible = TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    final becameVisible = visible && !wasVisible;
    wasVisible = visible;
    final store = ReadingScope.of(context);
    final session = PostEmbedScope.of(context);
    if (!_boundSession) {
      _boundSession = true;
      _sessionScope = session;
      _openedGeneration = session?.sessionGeneration?.call();
      session?.sessionChanges?.addListener(_sessionChanged);
      cacheStore = store;
      profileOwner = store?.owner.value;
      store?.owner.addListener(_sessionChanged);
      if (store != null && profileOwner != null) {
        _openedCache = ProfileCache(store, profileOwner!, widget.uid);
      }
    }
    if (!isSessionCurrent) return;
    if (profileReading == null &&
        profileCache != null &&
        profileOwner != widget.uid) {
      final state = profileReading =
          ProfileReading(cacheStore!, profileOwner!, widget.uid);
      state.addListener(_readingChanged);
      unawaited(loadReading(state));
    }
    final actions = PostActions.maybeOf(context);
    if (followActions != actions) {
      if (followActions != null) headerReads.clear();
      followActions = actions;
      currentFollowState = null;
      blockState = null;
      blocked = false;
      feed.reset();
      if (!isKnownSelf) {
        unawaited(loadFollowState());
        unawaited(loadBlockState());
      }
    }
    if (becameVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && wasVisible) _syncOnVisible();
      });
    }
  }

  void didUpdateWidget(ProfilePage oldWidget) {
    if (widget.embedded != oldWidget.embedded) _bindRefreshSlot();
    if (oldWidget.refreshRevision != widget.refreshRevision) {
      _pendingRefresh = true;
      if (wasVisible && !loading && isSessionCurrent && !changingFollow) {
        _pendingRefresh = false;
        unawaited(load());
      }
    }
  }

  void _syncOnVisible() {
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
        (_lastSyncedAt == null ||
            clock.now().difference(_lastSyncedAt!) >=
                widget.revisitRefreshInterval);
    final hasError = profileError != null ||
        (selfTab == null && showPosts && feed.error != null) ||
        (selfTab == null && !showPosts && sectionState?.error != null);
    if (!_loadedInitial ||
        _pendingRefresh ||
        (!backedOff && (hasError || postsDirty || stale))) {
      _pendingRefresh = false;
      unawaited(load());
    }
  }

  // The scroll registry compares callback identity on removal.
  late final VoidCallback _onScrollToTop =
      () => unawaited(scrollToTop(haptic: false));

  void initState() {
    ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
        .addListener(_readingChanged);
    feed.addListener(_persistFeed);
    outerScroll.addListener(selfScrollChanged);
    registerScrollToTopHandler(outerScroll, _onScrollToTop);
  }

  Future<void> load() async {
    if (!isSessionCurrent || loading || changingFollow) return;
    if (_loadedInitial || postsDirty) {
      headerReads.clear();
      ProfileMemoryCache.invalidate(profileOwner, widget.uid);
    }
    _loadedInitial = true;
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
        engagement = null;
        _desktopCovers = const [];
        _desktopFollowMe = null;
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
      final bus = AppMutationBus.instance;
      if (syncPosts && feed.error?.rateLimited == true) {
        bus.recordRateLimit(profileScope);
      } else if (!syncPosts || (feed.error == null && !feed.loading)) {
        final changedDuringLoad = widget.embedded &&
            bus.isDirty(AppMutationDomain.myPosts,
                since: startedAt, ownerUid: widget.uid);
        _lastSyncedAt = changedDuringLoad ? startedAt : clock.now();
        bus.recordSuccess(profileScope);
        if (widget.embedded && syncPosts && !changedDuringLoad) {
          bus.clearDirty(AppMutationDomain.myPosts, ownerUid: widget.uid);
        }
      }
    } catch (error) {
      if (isSessionCurrent && generation == loadGeneration) {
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
    } finally {
      if (isSessionCurrent && generation == loadGeneration) {
        update(() => loading = false);
        // Desktop sections may have arrived (and changed the selected section
        // key) while this load was running; start that controller now.
        kickSelectedSectionIfUnattempted();
      }
    }
  }

  String? get relationCacheOwner =>
      currentFollowState?.owner ?? blockState?.owner ?? profileOwner;

  Future<void> _loadEngagement(int generation,
      {bool loadDetail = false}) async {
    try {
      final desktop = await profileApi.fetchDesktop(widget.uid);
      if (isSessionCurrent && generation == loadGeneration) {
        changeReadingGeometry(() {
          engagement = desktop.engagement;
          _desktopCovers = desktop.covers;
          _desktopIpLocation = desktop.ipLocation;
          desktopSections = desktop.sections;
          _desktopFollowMe = desktop.followMe;
          updateSections();
        });
        _persistProfile();
        ensureVideoFiltersIfNeeded(generation);
        if (loadDetail && !widget.embedded && !restricted) {
          unawaited(_loadDetailRelation(generation));
        }
        if (!restricted && !loading) {
          final state = sectionState;
          if (state != null && !state.attempted) unawaited(state.refresh());
          if (showPosts && !feed.attempted && sections.any((s) => s.isPosts))
            unawaited(feed.refresh());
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

  @override
  void dispose() {
    readingRevision++;
    commitReading();
    _sessionScope?.sessionChanges?.removeListener(_sessionChanged);
    cacheStore?.owner.removeListener(_sessionChanged);
    ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
        .removeListener(_readingChanged);
    profileReading?.removeListener(_readingChanged);
    profileReading?.dispose();
    outerScroll.removeListener(selfScrollChanged);
    unregisterScrollToTopHandler(outerScroll, _onScrollToTop);
    if (widget.scrollController == null) outerScroll.dispose();
    selfChromeOpacity.dispose();
    selfTabsPinned.dispose();
    tabSwipeProgress.dispose();
    canScrollToTop.dispose();
    activeCover.dispose();
    feed.removeListener(_persistFeed);
    feed.dispose();
    for (final state in sectionStates.values) {
      state.dispose();
    }
    super.dispose();
  }

  AppLocalizations profileStrings(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
}
