import 'dart:async';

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
import '../../session/app_mutation_bus.dart';
import '../../ui/app_ui.dart';
import '../../widgets/status_bar_scroll_to_top.dart';
import '../profile_api.dart';
import '../profile_cache.dart';
import '../profile_page.dart';
import '../profile_reading.dart';
import '../profile_section_controller.dart';
import '../profile_sections.dart';
import 'profile_controller_helpers.dart';
import 'profile_reading_controller.dart';
import 'profile_relationship_actions.dart';
import 'profile_scroll_controller.dart';
import 'profile_section_coordinator.dart';

export 'profile_controller_helpers.dart';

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
    readingTimer = null;
    pendingReading = null;
    update();
  }

  Future<Map<String, dynamic>> sessionJson(Uri uri) async {
    if (!isSessionCurrent) {
      throw const FeedException(Copy.yourAccountHasChanged);
    }
    final result = await widget.getJson(uri);
    if (!isSessionCurrent) {
      throw const FeedException(Copy.yourAccountHasChanged);
    }
    return result;
  }

  void _persistFeed() => persistFeedSnapshot();

  Future<void> refreshFeed() => refreshFeedSnapshot();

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

  late final bool _ownsOuterScroll = widget.scrollController == null;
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
  bool? _desktopFollowMe;

  void resetDesktopEnrichment() {
    engagement = null;
    _desktopCovers = const [];
    _desktopFollowMe = null;
  }

  void applyDesktopEnrichment(DesktopProfileInfo desktop) {
    engagement = desktop.engagement;
    _desktopCovers = desktop.covers;
    _desktopIpLocation = desktop.ipLocation;
    desktopSections = desktop.sections;
    _desktopFollowMe = desktop.followMe;
    updateSections();
  }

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

  // Share header and first-page reads only within this load. Action
  // preflight and post-write verification deliberately bypass this map.
  final headerReads = <Uri, Future<Map<String, dynamic>>>{};
  Future<Map<String, dynamic>> headerJson(Uri uri) => readHeaderJson(uri);

  late final profileApi =
      ProfileApi(getJson: headerJson, viewerUid: profileOwner);
  late final detailApi = PostDetailApi(getJson: sessionJson);
  ProfilePostFilter postFilterMode = ProfilePostFilter.all;
  bool get originalOnly => postFilterMode == ProfilePostFilter.original;
  set originalOnly(bool value) => postFilterMode =
      value ? ProfilePostFilter.original : ProfilePostFilter.all;
  List<ProfileSection> sections = const [], desktopSections = const [];
  String sectionId = 'feed';
  int? videoFiltersLoadedGeneration;
  final sectionFilters = <String, String>{};
  final sectionStates = <String, ProfileSectionController>{};
  final sectionOffsets = <String, double>{};
  bool feedUsesMobileFallback = false;
  bool get isKnownSelf =>
      widget.embedded || (profileOwner != null && widget.uid == profileOwner);

  List<ProfileSelfTab>? _cachedSelfTabsSource;
  List<String> _cachedSelfTabIds = const [];
  List<ProfileSection>? _cachedSectionsSource;
  List<String> _cachedSectionIds = const [];

  List<String> get currentTabIds {
    if (widget.embedded) {
      final source = widget.selfTabs;
      if (!identical(_cachedSelfTabsSource, source)) {
        _cachedSelfTabsSource = source;
        _cachedSelfTabIds = List<String>.unmodifiable([
          for (final tab in source) tab.id,
        ]);
      }
      return _cachedSelfTabIds;
    }
    final source = sections;
    if (!identical(_cachedSectionsSource, source)) {
      _cachedSectionsSource = source;
      _cachedSectionIds = List<String>.unmodifiable([
        for (final section in source) section.id,
      ]);
    }
    return _cachedSectionIds;
  }

  late final feed = FeedController(
    diagnostics: DiagnosticLog.app,
    diagnosticTarget: DiagnosticTarget.container,
    diagnosticSource: DiagnosticSource.mobile,
    load: loadProfileFeedPage,
  );

  UserProfile? userProfile;
  int? engagement;
  ProfileDetailRelation? detailRelation;
  int loadGeneration = 0;
  Object? profileError;
  String? errorDiagnosticTag;
  bool loading = false;
  bool wasVisible = false;
  bool loadedInitial = false;
  bool pendingRefresh = false;
  DateTime? lastSyncedAt;
  String get profileScope => 'profile:${widget.uid}';
  bool get postsDirty =>
      widget.embedded &&
      AppMutationBus.instance.isDirty(AppMutationDomain.myPosts,
          since: lastSyncedAt, ownerUid: widget.uid);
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
        if (mounted && wasVisible) syncProfileOnVisible();
      });
    }
  }

  void didUpdateWidget(ProfilePage oldWidget) {
    if (widget.embedded != oldWidget.embedded) _bindRefreshSlot();
    if (oldWidget.refreshRevision != widget.refreshRevision) {
      pendingRefresh = true;
      if (wasVisible && !loading && isSessionCurrent && !changingFollow) {
        pendingRefresh = false;
        unawaited(load());
      }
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

  Future<void> load() => loadProfile();

  String? get relationCacheOwner =>
      currentFollowState?.owner ?? blockState?.owner ?? profileOwner;

  @override
  void dispose() {
    readingRevision++;
    commitReading();
    readingTimer?.cancel();
    readingTimer = null;
    shellRefresh?.setFallback(null);
    shellRefresh = null;
    outerRefreshController.setFallback(null);
    outerRefreshController.reset();
    for (final controller in selfTabRefreshControllers.values) {
      controller.setFallback(null);
      controller.reset();
    }
    selfTabRefreshControllers.clear();
    _sessionScope?.sessionChanges?.removeListener(_sessionChanged);
    cacheStore?.owner.removeListener(_sessionChanged);
    ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
        .removeListener(_readingChanged);
    profileReading?.removeListener(_readingChanged);
    profileReading?.dispose();
    profileReading = null;
    outerScroll.removeListener(selfScrollChanged);
    unregisterScrollToTopHandler(outerScroll, _onScrollToTop);
    if (_ownsOuterScroll) outerScroll.dispose();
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
    sectionStates.clear();
    selfTabPositions.clear();
    headerReads.clear();
    _readingViewports.clear();
    sectionOffsets.clear();
    visitedSelfTabs.clear();
    offeredReading.clear();
    offeredLast = null;
    pendingReading = null;
    _cachedSelfTabsSource = null;
    _cachedSectionsSource = null;
    _sessionScope = null;
    cacheStore = null;
    followActions = null;
    super.dispose();
  }

  AppLocalizations profileStrings(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
}
