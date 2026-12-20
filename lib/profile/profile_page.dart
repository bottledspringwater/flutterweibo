import '../session/request_scheduler.dart';
import 'package:clock/clock.dart';

import '../diagnostics/diagnostic_log.dart';
import '../session/app_mutation_bus.dart';
import '../reading/reading_position_settings.dart';
import 'dart:convert';
import 'package:flutter/rendering.dart'
    show
        RenderSliver,
        RenderSliverSingleBoxAdapter,
        RenderViewport,
        ScrollDirection,
        SemanticsConfiguration,
        SliverGeometry;
import '../reading/reading_position.dart';
import '../reading/return_to_reading_controller.dart';
import 'profile_reading.dart';
import '../sharing/share_content.dart';
import '../sharing/share_menu.dart';
import '../identity/user_identity.dart';
import '../identity/user_name.dart';
import '../feed/media_viewer_surface.dart';
import 'profile_cover_slideshow.dart';
import '../feed/image_viewer.dart';
import '../reading/reading_history.dart';
import '../reading/reading_store.dart';
import 'profile_cache.dart';
import '../reading/cached_image.dart';
import '../widgets/status_bar_scroll_to_top.dart';
import 'profile_sections.dart';
import 'profile_section_controller.dart';
import 'profile_section_view.dart';
import '../feed/keyword_filters.dart';
import '../search/search_page.dart';
import '../search/search_api.dart';
import '../widgets/auto_pagination.dart';
import '../detail/post_actions.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import 'dart:async';
import 'dart:math' as math;
import '../navigation/glass_bottom_navigation.dart' show GlassBottomNavigation;
import '../navigation/top_tab_double_tap_settings.dart';
import 'package:material_ui/material_ui.dart';
import '../emoji/safe_emoji_text.dart';
import '../feed/feed_data.dart';
import '../feed/ip_location_settings.dart';
import '../feed/feed_controller.dart';
import '../feed/post_card.dart';
import '../feed/post_embed_cards.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import 'follow_group_editor.dart';
import 'follow_groups.dart';
import 'subscription_feed.dart';
import 'profile_api.dart';
import 'profile_people_page.dart';
import '../ui/app_ui.dart';
import 'profile_chrome.dart';

/// A tab on the signed-in user's own profile (the 「我的」 destination).
///
/// [posts] and [album] reuse the profile's native timeline and album section;
/// other tabs supply their own embedded page through [builder].
class ProfileSelfTab {
  const ProfileSelfTab({required this.id, required this.label, this.builder});
  static const posts = 'feed', album = 'album';
  final String id, label;
  final Widget Function(BuildContext context, bool active)? builder;
}

/// Opens a direct-message thread with a profile owner.
class ProfileDirectMessageScope extends InheritedWidget {
  const ProfileDirectMessageScope(
      {super.key, required this.onOpen, required super.child});
  final Future<void> Function(
      BuildContext context, String uid, String name, String? avatar) onOpen;

  static ProfileDirectMessageScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProfileDirectMessageScope>();

  @override
  bool updateShouldNotify(ProfileDirectMessageScope oldWidget) =>
      onOpen != oldWidget.onOpen;
}

class ProfilePage extends StatefulWidget {
  const ProfilePage(
      {super.key,
      required this.uid,
      required this.getJson,
      this.initialName,
      this.initialAvatar,
      this.onOpenPeople,
      this.selfTabs = const [],
      this.onSwitchAccount,
      this.onOpenSettings,
      this.onEditProfile,
      this.onFollowGroups,
      this.onOpenOfflineSaves,
      this.newFollowers = 0,
      this.scrollController,
      this.refreshRevision = 0,
      this.revisitRefreshInterval = const Duration(minutes: 3)});
  final String uid;
  final String? initialName, initialAvatar;
  final ValueChanged<ProfilePeopleKind>? onOpenPeople;
  final Future<Map<String, dynamic>> Function(Uri) getJson;

  /// Non-empty when embedded as the signed-in user's 「我的」 destination.
  final List<ProfileSelfTab> selfTabs;
  final VoidCallback? onSwitchAccount,
      onOpenSettings,
      onEditProfile,
      onFollowGroups,
      onOpenOfflineSaves;
  final int newFollowers;
  final ScrollController? scrollController;
  final int refreshRevision;
  final Duration revisitRefreshInterval;
  bool get embedded => selfTabs.isNotEmpty;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

const _coverBaseHeight = 100.0;
const _avatarSize = 64.0;
const _avatarRing = 3.0;
const _tabStripHeight = kToolbarHeight + 1;

/// Passes inner edge motion to the outer header as overscroll.
class _ProfileInnerScrollPhysics extends ScrollPhysics {
  const _ProfileInnerScrollPhysics({
    required this.canExpandOuter,
    required this.canCollapseOuter,
    super.parent,
  });

  final bool Function() canExpandOuter;
  final bool Function() canCollapseOuter;

  @override
  _ProfileInnerScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _ProfileInnerScrollPhysics(
        canExpandOuter: canExpandOuter,
        canCollapseOuter: canCollapseOuter,
        parent: buildParent(ancestor),
      );

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if ((offset > 0 &&
            position.pixels <= position.minScrollExtent &&
            canExpandOuter()) ||
        (offset < 0 &&
            position.pixels >= position.maxScrollExtent &&
            canCollapseOuter())) {
      return offset;
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (value < position.minScrollExtent &&
        position.pixels <= position.minScrollExtent &&
        canExpandOuter()) {
      return value - position.minScrollExtent;
    }
    if (value > position.maxScrollExtent &&
        position.pixels >= position.maxScrollExtent &&
        canCollapseOuter()) {
      return value - position.maxScrollExtent;
    }
    return super.applyBoundaryConditions(position, value);
  }
}

class _ProfileInnerScrollBehavior extends MaterialScrollBehavior {
  const _ProfileInnerScrollBehavior({
    required this.canExpandOuter,
    required this.canCollapseOuter,
  });

  final bool Function() canExpandOuter;
  final bool Function() canCollapseOuter;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      _ProfileInnerScrollPhysics(
        canExpandOuter: canExpandOuter,
        canCollapseOuter: canCollapseOuter,
        parent: super.getScrollPhysics(context),
      );
}

class _ProfilePageState extends State<ProfilePage> with WidgetsBindingObserver {
  ReadingStore? _cacheStore;
  String? _cacheOwner;
  ProfileCache? _openedCache;
  bool _boundSession = false, _sessionInvalidated = false;
  PostEmbedScope? _sessionScope;
  int? _openedGeneration;
  bool get _isSessionCurrent =>
      mounted &&
      !_sessionInvalidated &&
      _cacheOwner == _cacheStore?.owner.value &&
      _openedGeneration == _sessionScope?.sessionGeneration?.call();
  ProfileCache? get _cache =>
      _isSessionCurrent && _openedCache?.isCurrent == true
          ? _openedCache
          : null;

  void _sessionChanged() {
    if (!mounted || _sessionInvalidated || _isSessionCurrent) return;
    _sessionInvalidated = true;
    _readingTimer?.cancel();
    _pendingReading = null;
    setState(() {});
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    if (!_isSessionCurrent)
      throw const FeedException(Copy.yourAccountHasChanged);
    final result = await widget.getJson(uri);
    if (!_isSessionCurrent)
      throw const FeedException(Copy.yourAccountHasChanged);
    return result;
  }

  String get _feedCacheKey => 'feed:$_originalOnly';
  void _persistFeed() {
    if (!_feed.loading &&
        _feed.error == null &&
        _feed.attempted &&
        _cache != null)
      unawaited(_cache!
          .saveFeed(_feedCacheKey,
              FeedPage(posts: _feed.posts, next: _feed.nextCursor))
          .catchError((Object _) {}));
  }

  Future<void> _restoreFeed() async {
    final cache = _cache, key = _feedCacheKey;
    if (cache == null || _feed.attempted) return;
    final saved = await cache.loadFeed(key);
    if (_isSessionCurrent &&
        !_feed.attempted &&
        key == _feedCacheKey &&
        identical(_cache, cache) &&
        saved != null) _feed.restoreCachedPage(saved);
  }

  Future<void> _refreshFeed() async {
    await _restoreFeed();
    if (_isSessionCurrent) await _feed.refresh();
  }

  void _persistProfile() {
    final p = _profile, cache = _cache;
    if (p == null || cache == null) return;
    unawaited(cache
        .saveProfile(UserProfile(
            uid: p.uid,
            name: p.name,
            description: p.description,
            containerId: p.containerId,
            avatar: p.avatar,
            covers: _covers,
            followers: p.followers,
            followersDisplay: p.followersDisplay,
            following: p.following,
            postsCount: p.postsCount,
            verifiedReason: p.verifiedReason,
            ipLocation: _ipLocation,
            identity: p.identity,
            sections: _sections))
        .catchError((Object _) {}));
  }

  final _readingViewports = <String, ReadingViewport>{};
  ReadingViewport get _readingViewport =>
      _readingViewports.putIfAbsent(_readingScope, ReadingViewport.new);
  ProfileReading? _reading;
  Map<String, ProfileReadingEntry> _offeredReading = {};
  ProfileReadingEntry? _offeredLast, _pendingReading;
  LatestSeenPost? _lastSeenOnEntry;
  bool _resumeDismissed = false;
  bool _lastSeenDismissed = false, _recordSeenScheduled = false;
  bool _jumpingToLastSeen = false;
  Timer? _readingTimer;
  int _readingRevision = 0;
  bool _restoringReading = false, _readingGesture = false, _hasBrowsed = false;

  String get _readingScope => jsonEncode({
        'section': _sectionId,
        'filter': _filters[_sectionId],
        'source':
            _selectedSection == null ? null : _sectionKey(_selectedSection!),
        'original': _originalOnly,
      });
  ProfileSectionPage get _readingPage => _showPosts
      ? ProfileSectionPage(posts: _feed.posts, next: _feed.nextCursor)
      : _sectionState?.data ?? const ProfileSectionPage();
  List<String> _readingIds(ProfileSectionPage page) => [
        for (final post in page.posts)
          if (post.id.isNotEmpty) 'post:${post.id}',
        for (final image in page.images)
          if (image.fullUrl.isNotEmpty) 'image:${image.fullUrl}',
      ];
  ProfileReadingEntry? get _resumeEntry {
    final state = _reading;
    if (state == null ||
        !_showPosts ||
        !state.loaded ||
        !state.isCurrent ||
        !state.show ||
        !ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
            .value ||
        _restricted ||
        _restoringReading) return null;
    final entry = _offeredReading[_readingScope] ?? _offeredLast;
    if (entry == null) return null;
    final section = canonicalProfileSection(entry.section);
    final primary = _sections.where((s) => s.id == section).firstOrNull;
    if (primary == null && !(_sections.isEmpty && entry.section == 'feed')) {
      return null;
    }
    if (primary != null && !primary.isPosts) return null;
    if (primary == null && section != 'feed') return null;
    final filter = canonicalProfileFilter(section, entry.filter);
    if (filter != null && primary?.filters.any((f) => f.id == filter) != true)
      return null;
    return entry;
  }

  (String, String?, bool) get _readingSelection =>
      (_sectionId, _filters[_sectionId], _originalOnly);

  bool get _routeGestureInProgress =>
      ModalRoute.of(context)?.navigator?.userGestureInProgress == true;

  bool get _routeAllowsScrollRestore =>
      ModalRoute.isCurrentOf(context) != false && !_routeGestureInProgress;

  void _changeReadingGeometry(VoidCallback change) {
    final state = _reading;
    final position =
        _hasBrowsed && !_restoringReading && state?.isCurrent == true
            ? _readingViewport.capture(_scroll, _readingIds(_readingPage))
            : null;
    final revision = _readingRevision, selection = _readingSelection;
    setState(change);
    if (position == null) return;
    unawaited(_readingViewport.restore(
        position, _scroll, _readingIds(_readingPage),
        isCurrent: () =>
            mounted &&
            revision == _readingRevision &&
            selection == _readingSelection &&
            state!.isCurrent &&
            _routeAllowsScrollRestore));
  }

  void _readingChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadReading(ProfileReading state) async {
    await state.load();
    if (!mounted || !identical(_reading, state) || !state.isCurrent) return;
    setState(() {
      _offeredReading = Map.of(state.entries);
      _offeredLast = state.latest;
      _lastSeenOnEntry = state.latestSeen;
    });
    _scheduleRecordSeen();
  }

  bool get _chronologicalFeed => _showPosts && !_originalOnly;

  LatestSeenPost? get _lastSeenPrompt {
    final saved = _lastSeenOnEntry;
    final state = _reading;
    if (saved == null ||
        _lastSeenDismissed ||
        !_chronologicalFeed ||
        _restricted ||
        _loading ||
        _restoringReading ||
        state?.isCurrent != true ||
        !state!.show ||
        !ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
            .value) return null;
    final top = _feed.posts.where((post) => post.pinned != true).firstOrNull;
    return top != null &&
            LatestSeenPost.fromPost(top)?.isNewerThan(saved) == true
        ? saved
        : null;
  }

  void _scheduleRecordSeen() {
    if (_recordSeenScheduled) return;
    _recordSeenScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _recordSeenScheduled = false;
      if (!_isSessionCurrent ||
          !_chronologicalFeed ||
          _restricted ||
          _restoringReading ||
          ModalRoute.of(context)?.isCurrent == false ||
          !ReadingPositionSettings.enabled(
                  ReadingPositionOption.profileRecording)
              .value) return;
      final state = _reading;
      if (state == null ||
          !state.loaded ||
          !state.isCurrent ||
          !state.recording) {
        return;
      }
      LatestSeenPost? latest = state.latestSeen;
      for (final post in _feed.posts) {
        if (!_readingViewport.isVisible(_scroll, 'post:${post.id}')) continue;
        final candidate = LatestSeenPost.fromPost(post);
        if (candidate != null && candidate.isNewerThan(latest))
          latest = candidate;
      }
      if (latest != null && !identical(latest, state.latestSeen)) {
        unawaited(state.rememberLatestSeen(latest).catchError((Object _) {}));
      }
    });
  }

  Future<void> _jumpToLastSeen() async {
    final saved = _lastSeenPrompt;
    if (saved == null || _jumpingToLastSeen || !_routeAllowsScrollRestore) {
      return;
    }
    unawaited(AppHaptics.light(context));
    final revision = ++_readingRevision;
    final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    bool current() =>
        _isSessionCurrent &&
        _readingRevision == revision &&
        _chronologicalFeed &&
        _routeAllowsScrollRestore;
    setState(() => _jumpingToLastSeen = true);
    try {
      bool containsAnchor() => _feed.posts.any((post) => post.id == saved.id);
      for (var page = 0;
          page < 4 &&
              current() &&
              !containsAnchor() &&
              _feed.hasMore &&
              !_feed.loading &&
              _feed.error == null;
          page++) {
        await _feed.loadMore();
      }
      if (!current()) return;
      setState(() => _lastSeenDismissed = true);
      final found = containsAnchor() &&
          await _readingViewport.restore(
            ReadingPosition(
                id: 'post:${saved.id}', leading: 12, pixels: _scroll.offset),
            _scroll,
            _feed.posts.map((post) => 'post:${post.id}').toList(),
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
      if (mounted) setState(() => _jumpingToLastSeen = false);
    }
  }

  double _readingBottomInset(BuildContext context) {
    final paddingBottom = MediaQuery.paddingOf(context).bottom;
    if (!widget.embedded) return 12 + paddingBottom;
    return 12 +
        math.max(
          paddingBottom,
          MediaQuery.viewPaddingOf(context).bottom +
              GlassBottomNavigation.overlayClearance,
        );
  }

  void _handleScrollToTop() {
    unawaited(_scrollToTop(haptic: false));
  }

  void _jumpInnerTabToTop() {
    final tabId = _innerSelfTab;
    final inner = tabId == null ? null : _liveSelfTabPosition(tabId);
    if (inner != null &&
        inner.hasPixels &&
        inner.hasContentDimensions &&
        (inner.pixels - inner.minScrollExtent).abs() >= 1) {
      inner.jumpTo(inner.minScrollExtent);
    }
  }

  Future<void> _scrollToTop({bool haptic = true}) async {
    if (!_scroll.hasClients) return;
    if (haptic) unawaited(AppHaptics.light(context));
    _jumpInnerTabToTop();
    _canScrollToTop.value = false;
    final position = _scroll.position;
    if (position.hasContentDimensions &&
        (position.pixels - position.minScrollExtent).abs() >= 1) {
      _scroll.jumpTo(position.minScrollExtent);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients || _scroll.positions.length != 1) {
          return;
        }
        final current = _scroll.position;
        if (current.hasContentDimensions &&
            !current.isScrollingNotifier.value &&
            (current.pixels - current.minScrollExtent).abs() >= 1) {
          _scroll.jumpTo(current.minScrollExtent);
        }
        _selfScrollChanged();
      });
    } else {
      _selfScrollChanged();
    }
  }

  Future<void> _returnToActualTopAndPosts() async {
    unawaited(AppHaptics.light(context));
    final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (_selfSelected != ProfileSelfTab.posts) {
      _selectSelfTab(ProfileSelfTab.posts, returnToTop: true);
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted ||
        _selfSelected != ProfileSelfTab.posts ||
        !_scroll.hasClients) return;
    final position = _scroll.position;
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
    if (!_scroll.hasClients) return;
    final collapse = _selfTabsCollapseOffset(context);
    final isPinned = collapse > 0 && _scroll.offset >= collapse - 1.0;
    if (!isPinned) {
      await _scrollToTop(haptic: haptic);
      return;
    }
    if (haptic) unawaited(AppHaptics.light(context));
    _jumpInnerTabToTop();
    final position = _scroll.position;
    if (position.hasContentDimensions) {
      final target =
          collapse.clamp(position.minScrollExtent, position.maxScrollExtent);
      if ((position.pixels - target).abs() >= 1) {
        _scroll.jumpTo(target);
      }
    }
    _selfScrollChanged();
  }

  Widget _lastSeenBanner(BuildContext context, LatestSeenPost saved) {
    final strings = AppLocalizations.of(context)!;
    return Positioned(
      left: 16,
      right: 16,
      bottom: _readingBottomInset(context),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AppFloatingPill(
              icon: Icons.arrow_downward,
              label: saved.preview.isEmpty
                  ? strings.profileLastSeenPost
                  : strings.profileLastSeen(saved.preview),
              trailingLabel: strings.profileLastSeenJump,
              onPressed:
                  _jumpingToLastSeen || _feed.loading ? null : _jumpToLastSeen,
              dismissTooltip: strings.profileLastSeenDismiss,
              dismissHaptic: !_routeGestureInProgress,
              onDismiss: () {
                if (!_routeGestureInProgress)
                  setState(() => _lastSeenDismissed = true);
              }),
        ),
      ),
    );
  }

  void _captureReading() {
    final state = _reading;
    if (state == null ||
        !_showPosts ||
        !state.loaded ||
        !state.isCurrent ||
        !state.recording ||
        !ReadingPositionSettings.enabled(ReadingPositionOption.profileRecording)
            .value ||
        _restricted ||
        _restoringReading ||
        _loading ||
        ModalRoute.of(context)?.isCurrent == false) return;
    final page = _readingPage;
    final position = _readingViewport.capture(_scroll, _readingIds(page));
    if (position == null) return;
    _pendingReading = ProfileReadingEntry(
        scope: _readingScope,
        section: _sectionId,
        filter: _filters[_sectionId],
        originalOnly: _originalOnly,
        position: position,
        page: page);
  }

  void _commitReading() {
    _readingTimer?.cancel();
    final entry = _pendingReading, state = _reading;
    _pendingReading = null;
    if (entry != null &&
        state != null &&
        !_restricted &&
        ReadingPositionSettings.enabled(ReadingPositionOption.profileRecording)
            .value) unawaited(state.remember(entry).catchError((Object _) {}));
  }

  bool _observeReading(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical)
      return false;
    if ((notification is ScrollStartNotification &&
            notification.dragDetails != null) ||
        (notification is UserScrollNotification &&
            notification.direction != ScrollDirection.idle)) {
      _readingRevision++;
      _readingGesture = true;
      _hasBrowsed = true;
    }
    if (_readingGesture && !_restoringReading) {
      if (notification is ScrollUpdateNotification &&
          (notification.scrollDelta ?? 0) > 0) {
        final scrolledPast = notification.metrics.extentBefore;
        final lastSeenThreshold =
            math.max(600.0, MediaQuery.sizeOf(context).height * 0.85);
        final resumeThreshold =
            ReturnToReadingController.dismissDistance(notification.metrics);
        if (!_lastSeenDismissed &&
            !_jumpingToLastSeen &&
            _lastSeenPrompt != null &&
            scrolledPast >= lastSeenThreshold) {
          setState(() {
            _lastSeenDismissed = true;
            if (scrolledPast >= resumeThreshold) {
              _resumeDismissed = true;
            }
          });
        } else if (!_resumeDismissed &&
            _resumeEntry != null &&
            _lastSeenPrompt == null &&
            scrolledPast >= resumeThreshold) {
          setState(() => _resumeDismissed = true);
        }
      }
      _readingTimer?.cancel();
      _readingTimer = Timer(const Duration(milliseconds: 300), () {
        _captureReading();
        _commitReading();
      });
    }
    if (notification is ScrollEndNotification) {
      _readingGesture = false;
      _captureReading();
      _commitReading();
      _scheduleRecordSeen();
    }
    return false;
  }

  Future<void> _readingOption({bool? record, bool? display}) async {
    final state = _reading;
    if (state == null) return;
    if (record == false) {
      _readingTimer?.cancel();
      _pendingReading = null;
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

  Future<void> _resumeReading() async {
    final entry = _resumeEntry, state = _reading;
    if (entry == null ||
        state == null ||
        !_showPosts ||
        _loading ||
        _restoringReading ||
        !_routeAllowsScrollRestore) return;
    _commitReading();
    final revision = ++_readingRevision;
    final oldOriginalOnly = _originalOnly;
    setState(() {
      _restoringReading = true;
      _sectionId = canonicalProfileSection(entry.section);
      if (entry.filter == null) {
        _filters.remove(_sectionId);
      } else {
        _filters[_sectionId] =
            canonicalProfileFilter(_sectionId, entry.filter)!;
      }
      _originalOnly = entry.originalOnly;
    });
    try {
      if (_showPosts) {
        if (_originalOnly != oldOriginalOnly) _feed.reset();
        _feed.resumeReadingPage(
            FeedPage(posts: entry.page.posts, next: entry.page.next));
      } else {
        final section = _sectionState;
        if (section == null) return;
        section.resumeReadingPage(entry.page);
      }
      final viewport = _readingViewport;
      final selection = _readingSelection;
      final ids = _readingIds(_readingPage);
      final restored = await viewport.restore(entry.position, _scroll, ids,
          isCurrent: () =>
              mounted &&
              revision == _readingRevision &&
              state.isCurrent &&
              selection == _readingSelection &&
              _routeAllowsScrollRestore);
      if (!mounted || revision != _readingRevision) return;
      viewport.retain(ids);
      setState(() {
        _restoringReading = false;
        if (restored) {
          _offeredReading.remove(entry.scope);
          if (_offeredLast?.scope == entry.scope) _offeredLast = null;
        }
      });
      if (restored) {
        _hasBrowsed = true;
        _captureReading();
        _commitReading();
      }
    } finally {
      if (mounted && revision == _readingRevision && _restoringReading) {
        setState(() => _restoringReading = false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_hasBrowsed &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused)) {
      _captureReading();
      _commitReading();
    }
  }

  late final ScrollController _scroll =
      widget.scrollController ?? ScrollController();
  final _activeCover = ValueNotifier<String?>(null);

  /// Embedded self tabs stay alive while hidden so switching keeps state.
  String? _selfTab;
  bool _nestedDragStartedAtTop = false;
  final _visitedSelfTabs = <String>[];
  final _selfTabPositions =
      <String, ({ScrollableState scrollable, ScrollPosition position})>{};

  /// Returns the tracked inner scroll position for [tabId] only while its
  /// Scrollable is still mounted and still owns that exact position. Stale
  /// entries (disposed/detached positions) are evicted so callers never
  /// `jumpTo` on a disposed ScrollPosition.
  ScrollPosition? _liveSelfTabPosition(String tabId) {
    final entry = _selfTabPositions[tabId];
    if (entry == null) return null;
    final scrollable = entry.scrollable;
    if (!scrollable.mounted) {
      _selfTabPositions.remove(tabId);
      return null;
    }
    final ScrollPosition current;
    try {
      current = scrollable.position;
    } catch (_) {
      _selfTabPositions.remove(tabId);
      return null;
    }
    if (!identical(current, entry.position)) {
      _selfTabPositions.remove(tabId);
      return null;
    }
    return current;
  }

  final _outerRefreshController = AppRefreshController();
  final _selfTabRefreshControllers = <String, AppRefreshController>{};
  AppRefreshController? _shellRefresh;

  AppRefreshController get _profileRefreshController => _innerSelfTab == null
      ? _shellRefresh ?? _outerRefreshController
      : _outerRefreshController;

  Future<void> _manualRefresh({bool fromAlbumIndicator = false}) async {
    if (!mounted || !_isSessionCurrent) return;
    if (fromAlbumIndicator) {
      await _load();
      return;
    }
    final inner = _selfTabRefreshControllers[_innerSelfTab];
    if (inner != null && inner.hasIndicator) {
      await inner.trigger();
    } else if (_profileRefreshController.hasIndicator) {
      await _profileRefreshController.trigger();
    }
  }

  void _handleTopTabDoubleTap() => unawaited(performTopTabDoubleTap(
        scroll: _scroll,
        scrollToTop: _scrollTabContentToTop,
        onRefresh: _manualRefresh,
      ));

  ProfileSection? get _albumSection => _sections
      .where((s) => s.id == 'album' || s.desktopName == 'album')
      .firstOrNull;

  String get _selfSelected =>
      _selfTab ??
      (_albumSection != null && _primarySection == _albumSection
          ? ProfileSelfTab.album
          : ProfileSelfTab.posts);

  String? get _innerSelfTab =>
      widget.embedded && _selfSelected == ProfileSelfTab.album
          ? ProfileSelfTab.album
          : _selfTab;

  void _selectSelfTab(String id,
      {bool returnToTop = false, bool haptic = true}) {
    final tab = widget.selfTabs.where((t) => t.id == id).firstOrNull;
    if (tab == null || id == _selfSelected) return;
    if (haptic && !returnToTop) unawaited(AppHaptics.selection(context));
    _nestedDragStartedAtTop = false;
    final currentOffset = _scroll.hasClients ? _scroll.offset : 0.0;
    final collapse = _selfTabsCollapseOffset(context);
    final wasCollapsed = collapse > 0 && currentOffset >= collapse - 1.0;
    final wasSelfTab = _selfTab != null;
    if (tab.builder != null) {
      if (_hasBrowsed) {
        _captureReading();
        _commitReading();
      }
      if (_scroll.hasClients && !wasSelfTab) {
        _sectionOffsets[_selectedSection == null
            ? 'feed'
            : _sectionKey(_selectedSection!)] = currentOffset;
      }
      setState(() {
        _selfTab = id;
        if (!_visitedSelfTabs.contains(id)) _visitedSelfTabs.add(id);
      });
      final target = wasCollapsed ? collapse : currentOffset;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _selfTab != id || !_scroll.hasClients) return;
        _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
        _selfScrollChanged();
      });
      return;
    }
    setState(() {
      _selfTab = null;
      if (id == ProfileSelfTab.album && !_visitedSelfTabs.contains(id)) {
        _visitedSelfTabs.add(id);
      }
    });
    final targetId = id == ProfileSelfTab.album
        ? (_albumSection?.id ?? 'album')
        : (_sections.where((s) => s.isPosts).firstOrNull?.id ?? 'feed');
    _selectSection(
      targetId,
      haptic: false,
      saveCurrent: !wasSelfTab,
      preserveEmbeddedCollapse: !returnToTop,
      restoreOffset: !returnToTop,
      wasCollapsed: wasCollapsed,
      currentOffset: currentOffset,
      collapseOffset: collapse,
    );
    if (_showPosts &&
        !_feed.loading &&
        !AppMutationBus.instance.isBackedOff(_profileScope) &&
        (_feed.error != null ||
            _postsDirty ||
            _feed.isRefreshStale(widget.revisitRefreshInterval))) {
      unawaited(_load());
    }
  }

  /// Expands the header only when a new drag starts at the inner top.
  bool _coordinateNested(String tabId, ScrollNotification notification) {
    if (tabId != _innerSelfTab ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        !_scroll.hasClients) {
      return false;
    }
    final outer = _scroll.position;
    if (notification.context case final ctx?) {
      final scrollable = Scrollable.maybeOf(ctx, axis: Axis.vertical);
      final pos = scrollable?.position;
      if (scrollable != null && pos != null && !identical(pos, outer)) {
        _selfTabPositions[tabId] = (scrollable: scrollable, position: pos);
      }
    }
    final canExpandHeader = outer.pixels > 0 && _nestedDragStartedAtTop;
    if (notification is ScrollStartNotification) {
      _nestedDragStartedAtTop = notification.dragDetails != null &&
          notification.metrics.pixels <=
              notification.metrics.minScrollExtent + 1.0;
    } else if (notification is ScrollEndNotification) {
      _nestedDragStartedAtTop = false;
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
    _refreshCanScrollToTop();
    return false;
  }

  List<String> _desktopCovers = const [];
  String _desktopIpLocation = '';
  bool? get _followMe {
    final followState = _followState?.profile.followMe;
    final mobile = _profile?.followMe;
    final desktop = _desktopFollowMe;
    return followState == true || mobile == true || desktop == true
        ? true
        : followState ?? mobile ?? desktop;
  }

  String get _ipLocation {
    final mobile = _profile?.ipLocation ?? '';
    return mobile.isNotEmpty ? mobile : _desktopIpLocation;
  }

  List<String> get _covers {
    final mobile = _profile?.covers ?? const <String>[];
    return _desktopCovers.length > mobile.length ? _desktopCovers : mobile;
  }

  final _pinnedTabsKey = GlobalKey();
  final _selfChromeOpacity = ValueNotifier<double>(1);
  final _selfTabsPinned = ValueNotifier<double>(0);
  final _tabSwipeProgress = ValueNotifier<double?>(null);
  final _canScrollToTop = ValueNotifier<bool>(false);

  bool get _isInnerSelfTabScrolled {
    final tabId = _innerSelfTab;
    if (tabId == null) return false;
    final pos = _liveSelfTabPosition(tabId);
    return pos != null &&
        pos.hasPixels &&
        pos.hasContentDimensions &&
        pos.pixels > pos.minScrollExtent + 1;
  }

  void _refreshCanScrollToTop() {
    final outerScrolled = _scroll.positions.length == 1 && _scroll.offset > 1;
    _canScrollToTop.value = outerScrolled || _isInnerSelfTabScrolled;
  }

  double _selfTabsCollapseOffset(BuildContext context) {
    final ro = _pinnedTabsKey.currentContext?.findRenderObject();
    if (ro is RenderSliver && ro.geometry != null) {
      return math.max(
        0.0,
        ro.constraints.precedingScrollExtent -
            MediaQuery.paddingOf(context).top,
      );
    }
    return 0.0;
  }

  void _selfScrollChanged() {
    if (_scroll.positions.length != 1) return;
    final offset = _scroll.offset;
    _refreshCanScrollToTop();
    if (widget.embedded && mounted) {
      _selfChromeOpacity.value = (1 - offset / 72).clamp(0.0, 1.0);
      final collapse = _selfTabsCollapseOffset(context);
      if (collapse > 0) {
        const fade = 20.0;
        _selfTabsPinned.value =
            ((offset - (collapse - fade)) / fade).clamp(0.0, 1.0);
      } else {
        _selfTabsPinned.value = 0;
      }
    }
  }

  // Only share the two immutable header responses for this load. Action
  // preflight and post-write verification deliberately bypass this map.
  final _headerReads = <Uri, Future<Map<String, dynamic>>>{};
  Future<Map<String, dynamic>> _headerJson(Uri uri) {
    if (uri.path == '/ajax/profile/info' ||
        (uri.path == '/api/container/getIndex' &&
            uri.queryParameters['type'] == 'uid' &&
            !uri.queryParameters.containsKey('containerid'))) {
      final generation = _generation;
      return _headerReads.putIfAbsent(
          uri,
          () => ReadDemand.whileCurrent(
                  () =>
                      _isSessionCurrent &&
                      (generation == _generation || generation == 0), () async {
                if ((_cacheOwner != null || _generation <= 1) &&
                    uri.host == 'm.weibo.cn' &&
                    uri.queryParameters['value'] == widget.uid) {
                  try {
                    final desktop = _headerJson(Uri.https('weibo.com',
                        '/ajax/profile/info', {'uid': widget.uid}));
                    // Keep a slow optional desktop endpoint from stalling guest profiles.
                    final json = _cacheOwner == null
                        ? await desktop
                            .timeout(const Duration(milliseconds: 40))
                        : await desktop;
                    final header = ProfileApi.mobileHeader(json, widget.uid);
                    if (header != null) return header;
                  } catch (_) {
                    // A mobile-only session can still load the profile.
                  }
                }
                return _getJson(uri);
              }));
    }
    return _getJson(uri);
  }

  late final _api = ProfileApi(getJson: _headerJson, viewerUid: _cacheOwner);
  late final _detail = PostDetailApi(getJson: _getJson);
  bool _originalOnly = false;
  List<ProfileSection> _sections = const [], _desktopSections = const [];
  String _sectionId = 'feed';
  int? _videoFiltersLoadedGeneration;
  final _filters = <String, String>{};
  final _sectionStates = <String, ProfileSectionController>{};
  final _sectionOffsets = <String, double>{};
  ProfileSection? get _primarySection =>
      _sections.where((s) => s.id == _sectionId).firstOrNull;
  ProfileSection? get _selectedSection => _filteredSection(_primarySection);

  ProfileSection? _filteredSection(ProfileSection? primary) =>
      primary?.filters.where((s) => s.id == _filters[primary.id]).firstOrNull ??
      primary;

  bool get _showPosts => _selectedSection == null || _selectedSection!.isPosts;
  String _sectionKey(ProfileSection section) =>
      '${section.id}|${section.container}|${section.id == 'newVideo' && section.container != null ? null : section.desktopName}';
  ProfileSectionController? get _sectionState =>
      _sectionStateFor(_selectedSection);

  ProfileSectionController? _sectionStateFor(ProfileSection? section) {
    if (section == null || section.isPosts || !section.isSupported) return null;
    final key = _sectionKey(section);
    return _sectionStates.putIfAbsent(key, () {
      final state = ProfileSectionController(
          restore: () async => _cache?.loadSection(key),
          save: (page) async => _cache?.saveSection(key, page),
          // Resolve the latest merged section at request time so late mobile
          // or desktop metadata (e.g. `fallbackContainer`) is never lost.
          load: (cursor) => ProfileSectionsApi(getJson: _getJson).fetch(
              widget.uid, _latestSectionForKey(key) ?? section,
              cursor: cursor));
      state.addListener(_sectionChanged);
      return state;
    });
  }

  ProfileSection? _latestSectionForKey(String key) {
    for (final primary in _sections) {
      if (_sectionKey(primary) == key) return primary;
      for (final filter in primary.filters) {
        if (_sectionKey(filter) == key) return filter;
      }
    }
    return null;
  }

  /// Starts the currently selected section when metadata changed its key
  /// while a profile load was in flight.
  void _kickSelectedSectionIfUnattempted() {
    if (!mounted || !_isSessionCurrent || _restricted || _loading) return;
    final state = _sectionState;
    if (state != null && !state.attempted && !state.loading) {
      unawaited(state.refresh());
    }
  }

  void _sectionChanged() {
    if (mounted) setState(() {});
  }

  void _updateSections() {
    final previous = _primarySection;
    final desktopVideo =
        _desktopSections.where((s) => s.id == 'newVideo').firstOrNull;
    final normalized = canonicalProfileSection(_sectionId,
        label: previous?.label, desktopVideoLabel: desktopVideo?.label);
    if (normalized != _sectionId) {
      final filter = _filters.remove(_sectionId);
      if (filter != null) {
        _filters[normalized] = canonicalProfileFilter(normalized, filter)!;
      }
      _sectionId = normalized;
    }
    _sections =
        mergeProfileSections(_profile?.sections ?? const [], _desktopSections);
    if (_sections.isNotEmpty && !_sections.any((s) => s.id == _sectionId)) {
      _sectionId = _sections.where((s) => s.isPosts).firstOrNull?.id ??
          _sections.first.id;
    }
    // The signed-in user's album is always reachable from 「我的」.
    if (widget.embedded && _albumSection == null) {
      _sections = [
        ..._sections,
        const ProfileSection(id: 'album', label: 'album', desktopName: 'album'),
      ];
    }
  }

  void _selectSection(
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
    if (id == _sectionId &&
        (filter == null || filter == _filters[id]) &&
        !preserveEmbeddedCollapse) {
      return;
    }
    if (haptic && id != _sectionId) unawaited(AppHaptics.selection(context));
    if (_hasBrowsed) {
      _captureReading();
      _commitReading();
    }
    final revision = ++_readingRevision;
    _readingGesture = false;
    if (saveCurrent && _scroll.hasClients)
      _sectionOffsets[_selectedSection == null
          ? 'feed'
          : _sectionKey(_selectedSection!)] = _scroll.offset;
    setState(() {
      _sectionId = id;
      if (filter != null) _filters[id] = filter;
    });
    _ensureVideoFiltersIfNeeded(_generation);
    final state = _sectionState;
    if (state != null && !state.attempted) unawaited(state.refresh());
    if (!restoreOffset) return;
    final saved = _sectionOffsets[_selectedSection == null
            ? 'feed'
            : _sectionKey(_selectedSection!)] ??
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
      if (mounted && revision == _readingRevision && _scroll.hasClients) {
        _scroll.jumpTo(offset.clamp(0, _scroll.position.maxScrollExtent));
        _selfScrollChanged();
      }
    });
  }

  Future<void> _moreSection() async {
    if (_showPosts) {
      await _feed.loadMore();
    } else {
      await _sectionState?.more();
    }
  }

  bool get _hidePostFilterForProfileError =>
      !_originalOnly && _error != null && _feed.posts.isEmpty;

  String _localizedSectionTabLabel(
    BuildContext context,
    ProfileSection section,
  ) {
    final strings = _strings(context);
    return switch (section.label.trim()) {
      '微博' => strings.profileSectionPosts,
      '精选' => strings.profileSectionFeatured,
      '视频' => strings.profileSectionVideos,
      '相册' || 'album' => strings.profileSectionAlbum,
      '超话' => strings.profileSectionSuperTopics,
      '文章' => strings.profileSectionArticles,
      _ => profileSectionLabel(context, section),
    };
  }

  String? get _offlineSelfTabId {
    for (final tab in widget.selfTabs) {
      final id = tab.id.toLowerCase();
      final label = tab.label.toLowerCase();
      if (id == 'offline' ||
          id == 'history' ||
          id.contains('offline') ||
          id.contains('history') ||
          label.contains('离线') ||
          label.contains('历史') ||
          label.contains('offline') ||
          label.contains('history')) {
        return tab.id;
      }
    }
    return null;
  }

  Widget _sectionTabs(BuildContext context) => ProfileTabStrip(
        labels: {
          for (final section in _sections)
            section.id: _localizedSectionTabLabel(context, section),
        },
        selected: _sectionId,
        page: _tabSwipeProgress,
        onSelected: (id) => _selectSection(id),
        onDoubleTapSelected: _handleTopTabDoubleTap,
        trailing: _showPosts && !_hidePostFilterForProfileError
            ? _postFilter(context, compact: true)
            : null,
      );

  Widget _selfTabs(BuildContext context) => ProfileTabStrip(
        labels: {for (final tab in widget.selfTabs) tab.id: tab.label},
        selected: _selfSelected,
        page: _tabSwipeProgress,
        onSelected: _selectSelfTab,
        onDoubleTapSelected: _handleTopTabDoubleTap,
        trailing: _innerSelfTab == null &&
                _showPosts &&
                !_hidePostFilterForProfileError
            ? _postFilter(context, compact: true)
            : null,
        pinnedProgress: _selfTabsPinned,
        onPinnedBack: _returnToActualTopAndPosts,
        pinnedBackTooltip: _strings(context).profileBackToTop,
      );

  /// Embedded self tabs stay alive while hidden so switching keeps state.
  Widget _selfTabBody(BuildContext context) {
    final selected = _innerSelfTab;
    final ids = [
      ..._visitedSelfTabs,
      if (selected == ProfileSelfTab.album &&
          !_visitedSelfTabs.contains(ProfileSelfTab.album))
        ProfileSelfTab.album,
    ];
    return SliverOffstage(
      key: const ValueKey('profile-self-body'),
      offstage: selected == null,
      sliver: SliverLayoutBuilder(builder: (context, constraints) {
        final height = constraints.viewportMainAxisExtent -
            MediaQuery.paddingOf(context).top -
            _tabStripHeight;
        final index = ids.indexOf(selected ?? '');
        return SliverToBoxAdapter(
          child: SizedBox(
            height: height < 240 ? 240 : height,
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: ScrollConfiguration(
                behavior: _ProfileInnerScrollBehavior(
                  canExpandOuter: () =>
                      _scroll.hasClients &&
                      _scroll.position.pixels > 0 &&
                      _nestedDragStartedAtTop,
                  canCollapseOuter: () =>
                      _scroll.hasClients &&
                      _scroll.position.pixels <
                          _scroll.position.maxScrollExtent,
                ),
                child: IndexedStack(
                  index: index < 0 ? null : index,
                  sizing: StackFit.expand,
                  children: [
                    for (final id in ids)
                      if (widget.selfTabs.where((t) => t.id == id).firstOrNull
                          case final tab?)
                        TickerMode(
                          key: ValueKey('profile-self-$id'),
                          enabled: _wasVisible && selected == id,
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (notification) =>
                                _coordinateNested(id, notification),
                            child: AppRefreshSlot(
                              controller: _selfTabRefreshControllers
                                  .putIfAbsent(id, AppRefreshController.new),
                              child: Builder(
                                builder: (context) => id == ProfileSelfTab.album
                                    ? _embeddedAlbum(context)
                                    : tab.builder!(
                                        context, _wasVisible && selected == id),
                              ),
                            ),
                          ),
                        )
                      else
                        SizedBox.shrink(key: ValueKey('profile-self-$id')),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _embeddedAlbum(BuildContext context) {
    final section = _filteredSection(_albumSection);
    final state = _sectionStateFor(section);
    return AppRefreshIndicator(
      onRefresh: () => _manualRefresh(fromAlbumIndicator: true),
      child: AutoPagination(
        enabled: _innerSelfTab == ProfileSelfTab.album && _canLoadMore,
        progress: (
          section == null ? null : _sectionKey(section),
          state?.pages,
          state?.data.next?.parameters.toString(),
        ),
        onLoadMore: () async => await state?.more(),
        child: CustomScrollView(
          primary: false,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: _otherSectionSlivers(context, embeddedAlbum: true),
        ),
      ),
    );
  }

  List<Widget> _tabBodySlivers(BuildContext context) => [
        if (_visitedSelfTabs.isNotEmpty || _innerSelfTab != null)
          _selfTabBody(context),
        if (_innerSelfTab == null)
          if (!_showPosts)
            ..._otherSectionSlivers(context)
          else ...[
            if (!widget.embedded &&
                _sections.length <= 1 &&
                !_hidePostFilterForProfileError)
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Divider(height: 1),
                    Padding(
                      padding:
                          const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 8),
                      child: _postFilter(context),
                    ),
                  ],
                ),
              ),
            SliverList.builder(
                key: ValueKey('profile-feed-$_readingScope'),
                itemCount: _feed.posts.length,
                itemBuilder: (context, index) {
                  final post = _feed.posts[index];
                  return _readingViewport.item(
                      'post:${post.id}',
                      PostCard(
                          key: ValueKey(post.id),
                          post: post,
                          getJson: _getJson,
                          onOpen: () => _openPost(post),
                          onOpenRetweet: _openPost));
                }),
            SliverToBoxAdapter(
                child: PaginationFooter(
              loading: _feed.loading,
              hasMore: _feed.hasMore,
              error: _feed.error?.displayMessage,
              diagnosticTag: _feed.error?.diagnosticTag,
              onLoadMore: _feed.loadMore,
              onRetry: _feed.retry,
              showEnd: _profile != null,
              endLabel: _profile?.containerId == null &&
                      !_sections.any((s) => s.isPosts)
                  ? Copy.postsAreUnavailableForThisUser2
                  : _feed.posts.isEmpty
                      ? Copy.noPostsAvailable
                      : Copy.youReAllCaughtUp,
            )),
          ],
      ];

  List<Widget> _otherSectionSlivers(BuildContext context,
      {bool embeddedAlbum = false}) {
    final primary = embeddedAlbum ? _albumSection : _primarySection;
    final section = _filteredSection(primary);
    if (section == null) return const [];
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final state = _sectionStateFor(section);
    return [
      if (primary != null && primary.filters.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: AppSection(children: [
              AppRow(
                title: profileSectionLabel(context, section),
                onTap: () async {
                  final id = await showAppActionSheet<String>(
                    context,
                    title: _localizedSectionTabLabel(context, primary),
                    selectionFeedback: true,
                    actions: [
                      for (final option in [primary, ...primary.filters])
                        AppSheetAction(
                            value: option.id,
                            label: profileSectionLabel(context, option),
                            selected: option.id == section.id),
                    ],
                  );
                  if (mounted && id != null && _primarySection == primary) {
                    _selectSection(_sectionId, filter: id);
                  }
                },
              ),
            ]),
          ),
        ),
      if (state != null)
        ...profileSectionSlivers(context,
            uid: widget.uid,
            state: state,
            getJson: _getJson,
            section: section,
            reading: embeddedAlbum ? null : _readingViewport,
            keyPrefix: embeddedAlbum ? _sectionKey(section) : _readingScope)
      else
        SliverToBoxAdapter(
            child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(children: [
                  Text(strings.profileSectionUnsupported),
                  TextButton.icon(
                      icon: const Icon(Icons.open_in_new),
                      label: Text(strings.profileSectionOpenWeb),
                      onPressed: () => openProfileSectionLink(
                          context,
                          widget.uid,
                          ProfileSectionLink(
                              title:
                                  _localizedSectionTabLabel(context, section),
                              url: Uri.https('weibo.com', '/u/${widget.uid}', {
                                'tabtype': section.desktopName ?? 'feed'
                              }).toString()),
                          _getJson)),
                ]))),
    ];
  }

  Future<void> _refreshOwnPins() async {
    final store = _cacheStore, owner = _cacheOwner, actions = _followActions;
    if (store == null || owner != widget.uid || actions == null) return;
    final cacheGeneration = store.generation;
    final mobileGeneration = actions.generation?.call();
    final desktopGeneration = actions.desktopGeneration?.call();
    // Timestamp the start so a slower refresh cannot undo a newer mutation.
    final observedAt = DateTime.now().microsecondsSinceEpoch;
    try {
      final pins = await actions.readProfilePins(widget.uid);
      if (!mounted ||
          !identical(actions, _followActions) ||
          mobileGeneration != actions.generation?.call() ||
          desktopGeneration != actions.desktopGeneration?.call() ||
          !store.isCurrent(widget.uid, cacheGeneration)) return;
      await store.updateProfilePins(widget.uid, pins, observedAt: observedAt);
    } catch (_) {
      // A failed optional refresh must preserve existing pins and feed content.
    }
  }

  bool _feedUsesDesktopFallback = false;
  bool get _isKnownSelf =>
      widget.embedded || (_cacheOwner != null && widget.uid == _cacheOwner);

  late final _feed = FeedController(
      diagnostics: DiagnosticLog.app,
      diagnosticTarget: DiagnosticTarget.container,
      diagnosticSource: DiagnosticSource.mobile,
      load: (cursor) async {
        if (_originalOnly) {
          final result =
              await SearchApi(getJson: _getJson, profileUid: widget.uid)
                  .scopedSearch('', SearchKind.profile,
                      page: integer(cursor?.parameters['page']) ?? 1,
                      cursor: cursor,
                      profileFilters: const {'hasori': '1'});
          return FeedPage(posts: result.posts, next: result.next);
        }
        if (cursor != null) return _loadPosts(cursor);
        final first = await _api.cached(widget.uid, 'firstFeed', () async {
          _feedUsesDesktopFallback = false;
          unawaited(_refreshOwnPins());
          final page = await _loadPosts(null);
          return (page, _feedUsesDesktopFallback);
        });
        _feedUsesDesktopFallback = first.$2;
        return first.$1;
      });

  Future<FeedPage> _loadPosts(FeedCursor? cursor) async {
    Future<FeedPage> loadDesktopPosts(ProfileSection section) async {
      final desktopSection = ProfileSection(
        id: section.id,
        label: section.label,
        desktopName: section.desktopName ?? 'feed',
      );
      final page = await ProfileSectionsApi(getJson: _getJson)
          .fetch(widget.uid, desktopSection, cursor: cursor);
      return FeedPage(posts: page.posts, next: page.next);
    }

    final container = _profile?.containerId;
    if (container == null) {
      final section = _sections
          .where((s) => s.isPosts && s.desktopName != null)
          .firstOrNull;
      if (section == null)
        throw const FeedException(Copy.postsAreUnavailableForThisUser);
      return loadDesktopPosts(section);
    }
    if (cursor != null && _feedUsesDesktopFallback) {
      final section = _sections
              .where((s) => s.isPosts && s.desktopName != null)
              .firstOrNull ??
          const ProfileSection(id: 'feed', label: '', desktopName: 'feed');
      return loadDesktopPosts(section);
    }
    try {
      return await _api.posts(widget.uid, container, cursor);
    } catch (mobileError) {
      final isAccountChanged = mobileError is FeedException &&
          (mobileError.effectiveKind == FeedErrorKind.accountChanged ||
              mobileError.displayMessage == Copy.yourAccountHasChanged);
      if (cursor == null &&
          _isSessionCurrent &&
          !isAccountChanged &&
          !stopsFetch(mobileError)) {
        final section = _sections
                .where((s) => s.isPosts && s.desktopName != null)
                .firstOrNull ??
            const ProfileSection(id: 'feed', label: '', desktopName: 'feed');
        try {
          final fallback = await loadDesktopPosts(section);
          _feedUsesDesktopFallback = true;
          return fallback;
        } catch (_) {
          // Keep the primary mobile error when desktop fallback also fails.
        }
      }
      throw mobileError;
    }
  }

  UserProfile? _profile;
  int? _engagement;
  bool? _desktopFollowMe;
  ProfileDetailRelation? _relation;
  int _generation = 0;
  Object? _error;
  String? _errorDiagnosticTag;
  bool _loading = false;
  bool _wasVisible = false;
  bool _loadedInitial = false;
  bool _pendingRefresh = false;
  DateTime? _lastSyncedAt;
  String get _profileScope => 'profile:${widget.uid}';
  bool get _postsDirty =>
      widget.embedded &&
      AppMutationBus.instance.isDirty(AppMutationDomain.myPosts,
          since: _lastSyncedAt, ownerUid: widget.uid);
  bool _blocking = false;
  bool _blocked = false;
  ProfileBlockState? _blockState;
  Future<void>? _blockRead;
  int _blockRequest = 0;
  bool get _restricted => _blocked || _blockState?.blockedBy == true;
  bool _changingFollow = false;
  UserFollowState? _followState;
  PostActionsApi? _followActions;
  int _followRequest = 0;

  void _bindRefreshSlot() {
    final slot = widget.embedded ? AppRefreshSlot.maybeOf(context) : null;
    if (identical(slot, _shellRefresh)) return;
    _shellRefresh?.setFallback(null);
    _shellRefresh = slot;
    slot?.setFallback(_manualRefresh);
  }

  @override
  void deactivate() {
    _shellRefresh?.setFallback(null);
    _shellRefresh = null;
    super.deactivate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindRefreshSlot();
    final visible = TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    final becameVisible = visible && !_wasVisible;
    _wasVisible = visible;
    final store = ReadingScope.of(context);
    final session = PostEmbedScope.of(context);
    if (!_boundSession) {
      _boundSession = true;
      _sessionScope = session;
      _openedGeneration = session?.sessionGeneration?.call();
      session?.sessionChanges?.addListener(_sessionChanged);
      _cacheStore = store;
      _cacheOwner = store?.owner.value;
      store?.owner.addListener(_sessionChanged);
      if (store != null && _cacheOwner != null) {
        _openedCache = ProfileCache(store, _cacheOwner!, widget.uid);
      }
    }
    if (!_isSessionCurrent) return;
    if (_reading == null && _cache != null && _cacheOwner != widget.uid) {
      final state =
          _reading = ProfileReading(_cacheStore!, _cacheOwner!, widget.uid);
      state.addListener(_readingChanged);
      unawaited(_loadReading(state));
    }
    final actions = PostActions.maybeOf(context);
    if (_followActions != actions) {
      if (_followActions != null) _headerReads.clear();
      _followActions = actions;
      _followState = null;
      _blockState = null;
      _blocked = false;
      _feed.reset();
      if (!_isKnownSelf) {
        unawaited(_loadFollowState());
        unawaited(_loadBlockState());
      }
    }
    if (becameVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _wasVisible) _syncOnVisible();
      });
    }
  }

  @override
  void didUpdateWidget(covariant ProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.embedded != oldWidget.embedded) _bindRefreshSlot();
    if (oldWidget.refreshRevision != widget.refreshRevision) {
      _pendingRefresh = true;
      if (_wasVisible && !_loading && _isSessionCurrent && !_changingFollow) {
        _pendingRefresh = false;
        unawaited(_load());
      }
    }
  }

  void _syncOnVisible() {
    if (!_isSessionCurrent ||
        _loading ||
        _changingFollow ||
        ModalRoute.isCurrentOf(context) == false ||
        _routeGestureInProgress) {
      return;
    }
    final nearTop = !_scroll.hasClients || _scroll.offset <= 120.0;
    final backedOff = AppMutationBus.instance.isBackedOff(_profileScope);
    final stale = nearTop &&
        (_lastSyncedAt == null ||
            clock.now().difference(_lastSyncedAt!) >=
                widget.revisitRefreshInterval);
    final hasError = _error != null ||
        (_selfTab == null && _showPosts && _feed.error != null) ||
        (_selfTab == null && !_showPosts && _sectionState?.error != null);
    if (!_loadedInitial ||
        _pendingRefresh ||
        (!backedOff && (hasError || _postsDirty || stale))) {
      _pendingRefresh = false;
      unawaited(_load());
    }
  }

  Future<void> _loadFollowState() async {
    final request = ++_followRequest;
    final actions = _followActions;
    if (!_isSessionCurrent || actions == null || _restricted) return;
    try {
      final state = await _api.cached(widget.uid, 'follow',
          () => actions.readFollowState(widget.uid, readProfile: _headerJson));
      if (_isSessionCurrent && request == _followRequest) {
        setState(() => _followState = state);
      }
    } catch (_) {
      if (_isSessionCurrent && request == _followRequest) {
        setState(() => _followState = null);
      }
    }
  }

  Future<void> _changeFollow() async {
    final state = _followState;
    final actions = _followActions;
    final following = state?.profile.isFollowing;
    if (_changingFollow ||
        _blocking ||
        _restricted ||
        actions == null ||
        state == null ||
        following == null ||
        state.owner == widget.uid) return;
    setState(() => _changingFollow = true);
    ++_followRequest;
    try {
      if (following) {
        final confirmed = await showAppConfirmDialog(
          context,
          title: ui(context, Copy.unfollowUserQuestion),
          destructive: true,
          cancelLabel: ui(context, Copy.cancel),
          confirmLabel: ui(context, Copy.unfollowUser),
        );
        if (!_isSessionCurrent || confirmed != true) return;
      }
      _headerReads.clear();
      final result = await actions.setFollowing(widget.uid, !following,
          expectedUid: state.owner, expectedFollowing: following);
      ProfileMemoryCache.invalidate(state.owner, widget.uid);
      SpecialFollowCache.invalidate(state.owner);
      if (!_isSessionCurrent) return;
      setState(() {
        _followState = result;
        _profile = result.profile;
      });
      if (!following) unawaited(AppHaptics.light(context));
      final strings = AppLocalizations.of(context)!;
      showAppToast(
          context,
          following
              ? strings.superTopicUnfollowed
              : strings.superTopicFollowing,
          tone: AppToastTone.success);
    } catch (error) {
      if (!_isSessionCurrent) return;
      setState(() => _followState = null);
      showAppToast(
          context,
          ui(
              context,
              error is FeedException
                  ? error.displayMessage
                  : Copy.followResultUnconfirmed),
          tone: AppToastTone.error);
      if (!stopsFetch(error)) unawaited(_loadFollowState());
    } finally {
      if (_isSessionCurrent) setState(() => _changingFollow = false);
    }
  }

  Future<void> _loadBlockState() {
    final request = ++_blockRequest;
    final actions = _followActions;
    return _blockRead = () async {
      if (!_isSessionCurrent || actions?.desktopGetJson == null) return;
      try {
        final state = await _api.cached(
            widget.uid,
            'block',
            () =>
                actions!.readBlockState(widget.uid, readProfile: _headerJson));
        if (!_isSessionCurrent || request != _blockRequest) return;
        setState(() {
          _blockState = state;
          _blocked = state.blocked == true;
        });
        if (_restricted) _feed.reset();
      } catch (_) {
        // Missing permission or a failed read cannot establish a block.
      }
    }();
  }

  Future<void> _block(PostActionsApi actions, {bool unblock = false}) async {
    if (!_isSessionCurrent || _blocking || _changingFollow) return;
    final strings = AppLocalizations.of(context)!;
    setState(() => _blocking = true);
    ++_blockRequest;
    try {
      // Capture the owner before confirmation, and recheck before submitting.
      final state = await actions.readBlockState(widget.uid);
      if (!_isSessionCurrent) return;
      final label = unblock ? strings.unblockUser : strings.blockOnWeibo;
      final confirmed = await showAppConfirmDialog(
        context,
        title: label,
        message: unblock
            ? strings.unblockUserConfirm(
                _profile?.name ?? widget.initialName ?? widget.uid)
            : strings.blockOnWeiboConfirm,
        cancelLabel: ui(context, Copy.cancel),
        confirmLabel: label,
        destructive: !unblock,
      );
      if (!_isSessionCurrent || confirmed != true) return;
      _headerReads.clear();
      if (unblock) {
        await actions.unblockUser(uid: widget.uid, expectedOwner: state.owner);
      } else {
        await actions.blockUser(widget.uid, expectedOwner: state.owner);
      }
      ProfileMemoryCache.invalidate(state.owner, widget.uid);
      SpecialFollowCache.invalidate(state.owner);
      if (!_isSessionCurrent) return;
      setState(() {
        _blocked = !unblock;
        _blockState = ProfileBlockState(
            owner: state.owner, blocked: !unblock, blockedBy: state.blockedBy);
      });
      showAppToast(
          context, unblock ? strings.userUnblocked : strings.userBlocked,
          tone: AppToastTone.success);
      _feed.reset();
      if (unblock) {
        await _load();
        unawaited(_loadFollowState());
      }
    } catch (error) {
      if (_isSessionCurrent)
        showAppToast(
            context,
            ui(
                context,
                error is FeedException
                    ? error.displayMessage
                    : Copy.weiboBlockUnavailable),
            tone: AppToastTone.error);
    } finally {
      if (_isSessionCurrent) setState(() => _blocking = false);
    }
  }

  Future<void> _muteAccount(KeywordFilters filters) async {
    final strings = AppLocalizations.of(context)!;
    final muted = filters.accounts.containsKey(widget.uid);
    try {
      if (muted) {
        await filters.unmuteAccount(widget.uid);
      } else {
        await filters.muteAccount(
            widget.uid, _profile?.name ?? widget.initialName ?? widget.uid);
      }
      ProfileMemoryCache.invalidate(_cacheOwner, widget.uid);
      if (mounted)
        showAppToast(context,
            muted ? strings.filterAccountUnmuted : strings.filterAccountMuted,
            tone: AppToastTone.success);
    } catch (_) {
      if (mounted)
        showAppToast(context, strings.filterSaveFailed,
            tone: AppToastTone.error);
    }
  }

  bool _canEditUserGroups(BuildContext context) {
    if (widget.embedded || _restricted) return false;
    if (_followState?.profile.isFollowing != true) return false;
    final groups = FollowGroupsScope.maybeOf(context);
    final owner = groups?.owner;
    return groups != null &&
        groups.canEdit &&
        owner != null &&
        owner.$1 != widget.uid;
  }

  Future<void> _openSetFollowGroups() async {
    if (!_isSessionCurrent) return;
    final groups = FollowGroupsScope.maybeOf(context);
    final owner = groups?.owner;
    if (groups == null ||
        !groups.canEdit ||
        owner == null ||
        owner.$1 == widget.uid) {
      return;
    }
    await showUserFollowGroupsSheet(
      context,
      groups: groups,
      owner: owner,
      targetUid: widget.uid,
      targetName:
          _profile?.name ?? widget.initialName ?? ui(context, Copy.weiboUser),
    );
  }

  String? get _avatarUrl => _profile?.avatar ?? widget.initialAvatar;

  void _openAvatar() {
    final avatar = _avatarUrl;
    if (avatar == null || avatar.isEmpty) return;
    Navigator.of(context).push(MediaViewerRoute<void>(
        builder: (_) => ImageViewer(images: [
              PostImage(thumbnailUrl: avatar, fullUrl: avatar)
                  .withLargeFallback(),
            ], initialIndex: 0)));
  }

  void _openCovers() {
    final covers = List<String>.of(_covers);
    if (covers.isEmpty) return;
    final active = covers.indexOf(_activeCover.value ?? '');
    Navigator.of(context).push(MediaViewerRoute<void>(
        builder: (_) => ImageViewer(images: [
              for (final url in covers)
                PostImage(thumbnailUrl: url, fullUrl: url),
            ], initialIndex: active < 0 ? 0 : active)));
  }

  Widget _profileMenu(BuildContext context) {
    final actions = PostActions.maybeOf(context);
    final filters = KeywordFilterScope.of(context);
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(Localizations.localeOf(context));
    final self = _isKnownSelf ||
        (_blockState?.owner ?? _followState?.owner) == widget.uid;
    final canSetGroup = !self && _canEditUserGroups(context);
    return GlassTopAction(
      key: const ValueKey('profile-actions'),
      tooltip: ui(context, Copy.moreOptions),
      icon: const Icon(Icons.more_vert),
      onPressed: _blocking || _changingFollow || _loading
          ? null
          : () async {
              final value = await showAppActionSheet<String>(
                context,
                title: ui(context, Copy.moreOptions),
                actions: [
                  AppSheetAction(
                      value: 'share',
                      label: strings.share,
                      icon: Icons.ios_share_outlined),
                  if (canSetGroup)
                    AppSheetAction(
                        value: 'setGroup',
                        label: strings.followGroupsSetGroup,
                        icon: Icons.folder_outlined),
                  if (_avatarUrl != null && _avatarUrl!.isNotEmpty)
                    AppSheetAction(
                        value: 'avatar',
                        label: strings.profileViewAvatar,
                        icon: Icons.account_circle_outlined),
                  if (_covers.isNotEmpty)
                    AppSheetAction(
                        value: 'cover',
                        label: strings.profileViewCover,
                        icon: Icons.image_outlined),
                  if (_reading?.loaded == true && _reading!.isCurrent) ...[
                    AppSheetAction(
                        value: 'recordReading',
                        label: strings.profileRecordReading,
                        selected: _reading!.recording),
                    AppSheetAction(
                        value: 'showReading',
                        label: strings.profileShowReading,
                        selected: _reading!.show),
                  ],
                  if (filters != null)
                    AppSheetAction(
                        value: 'mute',
                        label: filters.accounts.containsKey(widget.uid)
                            ? strings.filterUnmuteAccount
                            : strings.filterMuteAccount,
                        icon: Icons.volume_off_outlined),
                  if (actions?.canBlock == true && !self)
                    AppSheetAction(
                        value: 'block',
                        label: _blocked
                            ? strings.unblockUser
                            : strings.blockOnWeibo,
                        icon: Icons.block_outlined,
                        destructive: !_blocked),
                ],
              );
              if (!context.mounted || !mounted) return;
              switch (value) {
                case 'share':
                  await showShareMenu(
                      context,
                      ShareContent.profile(
                          widget.uid,
                          _profile?.name ??
                              widget.initialName ??
                              ui(context, Copy.weiboUser)));
                case 'setGroup':
                  await _openSetFollowGroups();
                case 'avatar':
                  _openAvatar();
                case 'cover':
                  _openCovers();
                case 'recordReading':
                  if (_reading?.isCurrent == true)
                    await _readingOption(record: !_reading!.recording);
                case 'showReading':
                  if (_reading?.isCurrent == true)
                    await _readingOption(display: !_reading!.show);
                case 'mute':
                  if (filters != null) await _muteAccount(filters);
                case 'block':
                  if (actions != null) await _block(actions, unblock: _blocked);
              }
            },
    );
  }

  Widget _restriction(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final actions = PostActions.maybeOf(context);
    return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          const Icon(Icons.block_outlined),
          const SizedBox(height: 12),
          Text(_blocked ? strings.profileBlocked : strings.profileBlockedBy,
              textAlign: TextAlign.center),
          if (_blocked && actions?.canBlock == true)
            TextButton(
                onPressed:
                    _blocking ? null : () => _block(actions!, unblock: true),
                child: Text(strings.unblockUser)),
        ]));
  }

  @override
  void initState() {
    super.initState();
    ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
        .addListener(_readingChanged);
    WidgetsBinding.instance.addObserver(this);
    _feed.addListener(_persistFeed);
    _scroll.addListener(_selfScrollChanged);
    registerScrollToTopHandler(_scroll, _handleScrollToTop);
  }

  Future<void> _load() async {
    if (!_isSessionCurrent || _loading || _changingFollow) return;
    if (_loadedInitial || _postsDirty) {
      _headerReads.clear();
      ProfileMemoryCache.invalidate(_cacheOwner, widget.uid);
    }
    _loadedInitial = true;
    final startedAt = clock.now();
    final refresh = _profile != null;
    final generation = ++_generation;
    final cachedRelation = refresh
        ? null
        : ProfileRelationCache.readDetail(_cacheOwner, widget.uid);
    setState(() {
      _loading = true;
      _error = null;
      _errorDiagnosticTag = null;
      if (!refresh) {
        _engagement = null;
        _desktopCovers = const [];
        _desktopFollowMe = null;
        _relation = cachedRelation?.hasSummary == true ? cachedRelation : null;
      }
    });
    // Share the desktop response with the header and relationship reads.
    unawaited(_loadEngagement(
      generation,
      loadDetail: !widget.embedded &&
          !_restricted &&
          (refresh || cachedRelation == null),
    ));
    try {
      final cache = _cache;
      if (_profile == null && cache != null) {
        final saved = await cache.loadProfile();
        if (!_isSessionCurrent || generation != _generation) return;
        if (saved != null) {
          setState(() {
            _profile = saved;
            _updateSections();
          });
          await _restoreFeed();
        }
      }
      final profile = await _api.fetch(widget.uid);
      if (!_isSessionCurrent || generation != _generation) return;
      setState(() {
        _profile = profile;
        _updateSections();
      });
      _persistProfile();
      if (!_isKnownSelf) {
        if (refresh && _followActions != null) {
          unawaited(_loadFollowState());
        }
        if (refresh) {
          await _loadBlockState();
        } else {
          await _blockRead;
        }
      }
      if (!_isSessionCurrent || generation != _generation) return;
      if (!_restricted && !_showPosts) {
        final section = _sectionState;
        await section?.refresh();
        if (!_isSessionCurrent ||
            generation != _generation ||
            section?.error != null ||
            section?.loading == true) return;
      }
      final syncPosts = _postsDirty ||
          ((_showPosts || _restricted) &&
              (_selfTab == null || !_feed.attempted));
      if (syncPosts) {
        if ((profile.containerId != null || _sections.any((s) => s.isPosts)) &&
            !_restricted) {
          await _feed.refresh();
        } else {
          _feed.reset();
        }
      }
      if (!_isSessionCurrent || generation != _generation) return;
      final bus = AppMutationBus.instance;
      if (syncPosts && _feed.error?.rateLimited == true) {
        bus.recordRateLimit(_profileScope);
      } else if (!syncPosts || (_feed.error == null && !_feed.loading)) {
        final changedDuringLoad = widget.embedded &&
            bus.isDirty(AppMutationDomain.myPosts,
                since: startedAt, ownerUid: widget.uid);
        _lastSyncedAt = changedDuringLoad ? startedAt : clock.now();
        bus.recordSuccess(_profileScope);
        if (widget.embedded && syncPosts && !changedDuringLoad) {
          bus.clearDirty(AppMutationDomain.myPosts, ownerUid: widget.uid);
        }
      }
    } catch (error) {
      if (_isSessionCurrent && generation == _generation) {
        if (error is FeedException && error.rateLimited) {
          AppMutationBus.instance.recordRateLimit(_profileScope);
        }
        final classified = classifyUnexpectedError(
          error,
          fallbackMessage: Copy.unableToLoadThisProfileTryAgain2,
          diagnostics: DiagnosticLog.app,
        );
        setState(() {
          _error = classified.displayMessage;
          _errorDiagnosticTag = classified.diagnosticTag;
        });
      }
    } finally {
      if (_isSessionCurrent && generation == _generation) {
        setState(() => _loading = false);
        // Desktop sections may have arrived (and changed the selected section
        // key) while this load was running; start that controller now.
        _kickSelectedSectionIfUnattempted();
      }
    }
  }

  String? get _relationCacheOwner =>
      _followState?.owner ?? _blockState?.owner ?? _cacheOwner;

  Future<void> _loadEngagement(int generation,
      {bool loadDetail = false}) async {
    try {
      final desktop = await _api.fetchDesktop(widget.uid);
      if (_isSessionCurrent && generation == _generation) {
        _changeReadingGeometry(() {
          _engagement = desktop.engagement;
          _desktopCovers = desktop.covers;
          _desktopIpLocation = desktop.ipLocation;
          _desktopSections = desktop.sections;
          _desktopFollowMe = desktop.followMe;
          _updateSections();
        });
        _persistProfile();
        _ensureVideoFiltersIfNeeded(generation);
        if (loadDetail && !widget.embedded && !_restricted) {
          unawaited(_loadDetailRelation(generation));
        }
        if (!_restricted && !_loading) {
          final state = _sectionState;
          if (state != null && !state.attempted) unawaited(state.refresh());
          if (_showPosts && !_feed.attempted && _sections.any((s) => s.isPosts))
            unawaited(_feed.refresh());
        }
      }
    } catch (_) {
      // Optional desktop metrics must not hide the mobile profile or timeline.
    }
  }

  Future<void> _loadDetailRelation(int generation) async {
    try {
      final relation = await _api.fetchDesktopDetail(widget.uid);
      if (_isSessionCurrent && generation == _generation) {
        _changeReadingGeometry(() {
          _relation = relation.hasSummary ? relation : null;
        });
      }
    } catch (_) {
      // Optional relationship summary must not block profile loading.
    }
  }

  void _ensureVideoFiltersIfNeeded(int generation) {
    if (_sectionId != 'newVideo' ||
        _videoFiltersLoadedGeneration == generation ||
        !_desktopSections.any((s) => s.desktopName == 'newVideo')) {
      return;
    }
    _videoFiltersLoadedGeneration = generation;
    unawaited(_loadVideoFilters(generation));
  }

  Future<void> _loadVideoFilters(int generation) async {
    try {
      final filters = await _api.fetchVideoFilters(widget.uid);
      if (!_isSessionCurrent || generation != _generation) return;
      _changeReadingGeometry(() {
        _desktopSections = _desktopSections
            .map((section) => section.desktopName == 'newVideo'
                ? ProfileSection(
                    id: section.id,
                    label: section.label,
                    desktopName: section.desktopName,
                    filters: filters)
                : section)
            .toList();
        _updateSections();
      });
    } catch (_) {
      // Optional sub-tabs must not delay or hide the main catalogue.
    }
  }

  @override
  void dispose() {
    _readingRevision++;
    _commitReading();
    _sessionScope?.sessionChanges?.removeListener(_sessionChanged);
    _cacheStore?.owner.removeListener(_sessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    ReadingPositionSettings.enabled(ReadingPositionOption.profilePrompt)
        .removeListener(_readingChanged);
    _reading?.removeListener(_readingChanged);
    _reading?.dispose();
    _scroll.removeListener(_selfScrollChanged);
    unregisterScrollToTopHandler(_scroll, _handleScrollToTop);
    if (widget.scrollController == null) _scroll.dispose();
    _selfChromeOpacity.dispose();
    _selfTabsPinned.dispose();
    _tabSwipeProgress.dispose();
    _canScrollToTop.dispose();
    _activeCover.dispose();
    _feed.removeListener(_persistFeed);
    _feed.dispose();
    for (final state in _sectionStates.values) {
      state.dispose();
    }
    super.dispose();
  }

  bool get _canLoadMore =>
      _selfTab == null &&
      !_loading &&
      !_restoringReading &&
      !_restricted &&
      !_jumpingToLastSeen &&
      (_showPosts
          ? !_feed.loading && _feed.error == null && _feed.hasMore
          : _sectionState != null &&
              !_sectionState!.loading &&
              _sectionState!.error == null &&
              _sectionState!.hasMore);

  void _openPost(WeiboPost post) {
    _captureReading();
    _commitReading();
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PostDetailPage(initial: post, api: _detail)));
  }

  Widget _postFilter(BuildContext context, {bool compact = false}) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final count = _profile?.postsCount;
    final label = _originalOnly
        ? strings.profileOriginalPosts
        : count == null
            ? strings.profileAllPosts
            : '${strings.profileAllPosts} (${uiCount(context, count)})';
    void applyFilter(bool original) {
      if (!mounted || original == _originalOnly) return;
      if (_hasBrowsed) {
        _captureReading();
        _commitReading();
      }
      _readingRevision++;
      _readingGesture = false;
      _feed.reset();
      setState(() => _originalOnly = original);
      unawaited(_refreshFeed());
    }

    return AppChoiceMenuButton<bool>(
      key: const ValueKey('profile-post-filter'),
      value: _originalOnly,
      displayLabel: label,
      highlighted: _originalOnly,
      compact: compact,
      maxWidth: compact ? 164 : null,
      options: [
        AppChoiceOption(value: false, label: strings.profileAllPosts),
        AppChoiceOption(value: true, label: strings.profileOriginalPosts),
      ],
      onChanged: applyFilter,
    );
  }

  @override
  Widget build(BuildContext context) => _isSessionCurrent
      ? _buildProfile(context)
      : Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leading: GlassCircleButton.maybeLeadingOf(context),
            actions: [
              if (widget.embedded && widget.onOpenSettings != null)
                IconButton(
                  tooltip: ui(context, Copy.settings),
                  onPressed: widget.onOpenSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
            ],
          ),
          body: const SizedBox.shrink(),
        );

  Widget _buildProfile(BuildContext context) => StatusBarScrollToTop(
      controller: () => _scroll,
      child: Scaffold(
        body: SafeArea(
            top: false,
            bottom: false,
            child: Stack(fit: StackFit.expand, children: [
              NotificationListener<ScrollNotification>(
                  onNotification: _observeReading,
                  child: AnimatedBuilder(
                      animation: _feed,
                      builder: (context, _) {
                        _scheduleRecordSeen();
                        final tabs = widget.embedded
                            ? widget.selfTabs.map((tab) => tab.id).toList()
                            : _sections.map((section) => section.id).toList();
                        final selected =
                            widget.embedded ? _selfSelected : _sectionId;
                        return AppRefreshIndicator(
                            controller: _profileRefreshController,
                            attachToSlot: _innerSelfTab == null,
                            onRefresh: _load,
                            edgeOffset: MediaQuery.paddingOf(context).top,
                            child: AutoPagination(
                                enabled: _innerSelfTab == null && _canLoadMore,
                                progress: _innerSelfTab != null
                                    ? ('self', _innerSelfTab)
                                    : _showPosts
                                        ? (
                                            _sectionId,
                                            _feed.posts.length,
                                            _feed.nextCursor?.parameters
                                                .toString()
                                          )
                                        : (
                                            _selectedSection?.id,
                                            _sectionState?.pages,
                                            _sectionState?.data.next?.parameters
                                                .toString()
                                          ),
                                onLoadMore: _moreSection,
                                child: ProfileTabSwipeDetector(
                                    pageProgress: _tabSwipeProgress,
                                    tabIds: tabs,
                                    selected: selected,
                                    onSelect: widget.embedded
                                        ? (id) =>
                                            _selectSelfTab(id, haptic: false)
                                        : (id) =>
                                            _selectSection(id, haptic: false),
                                    child: CustomScrollView(
                                        controller: _scroll,
                                        physics:
                                            const AlwaysScrollableScrollPhysics(),
                                        slivers: [
                                          SliverToBoxAdapter(
                                              child: _header(context)),
                                          if (_loading && _profile == null)
                                            SliverToBoxAdapter(
                                              child: LinearProgressIndicator(
                                                minHeight: 1.5,
                                                backgroundColor:
                                                    Colors.transparent,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primary
                                                    .withValues(alpha: 0.45),
                                              ),
                                            ),
                                          if (_error != null)
                                            SliverToBoxAdapter(
                                                child: AppStateView(
                                                    title: _error!,
                                                    onRetry: _load,
                                                    diagnosticTag:
                                                        _errorDiagnosticTag)),
                                          if (_restricted)
                                            SliverToBoxAdapter(
                                                child: _restriction(context))
                                          else ...[
                                            if (widget.embedded)
                                              _PinnedBelowStatusBarSliver(
                                                key: _pinnedTabsKey,
                                                topInset: MediaQuery.paddingOf(
                                                        context)
                                                    .top,
                                                child: _selfTabs(context),
                                              )
                                            else if (_sections.length > 1)
                                              SliverToBoxAdapter(
                                                  child: _sectionTabs(context)),
                                            SliverHorizontalSlide(
                                              progress: _tabSwipeProgress,
                                              activeIndex:
                                                  tabs.indexOf(selected),
                                              sliver: SliverMainAxisGroup(
                                                slivers:
                                                    _tabBodySlivers(context),
                                              ),
                                            ),
                                          ],
                                          if (_innerSelfTab == null)
                                            if (widget.embedded)
                                              SliverLayoutBuilder(
                                                builder:
                                                    (context, constraints) {
                                                  final topPadding =
                                                      MediaQuery.paddingOf(
                                                              context)
                                                          .top;
                                                  final minBody = math.max(
                                                    0.0,
                                                    constraints
                                                            .viewportMainAxisExtent -
                                                        topPadding -
                                                        _tabStripHeight,
                                                  );
                                                  final headerAndTabs =
                                                      _selfTabsCollapseOffset(
                                                              context) +
                                                          topPadding +
                                                          _tabStripHeight;
                                                  final currentBody = math.max(
                                                    0.0,
                                                    constraints
                                                            .precedingScrollExtent -
                                                        headerAndTabs,
                                                  );
                                                  final pad = math.max(
                                                    MediaQuery.paddingOf(
                                                            context)
                                                        .bottom,
                                                    minBody - currentBody,
                                                  );
                                                  return SliverToBoxAdapter(
                                                      child: SizedBox(
                                                          height: pad));
                                                },
                                              )
                                            else
                                              SliverToBoxAdapter(
                                                child: SizedBox(
                                                    height:
                                                        MediaQuery.paddingOf(
                                                                context)
                                                            .bottom),
                                              ),
                                        ]))));
                      })),
              if (widget.embedded)
                ValueListenableBuilder<double>(
                  valueListenable: _selfTabsPinned,
                  builder: (context, pinned, _) => Stack(
                    children: [
                      if (pinned < 1)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: 1 - pinned,
                              child: const StatusBarScrim(extraFade: 44),
                            ),
                          ),
                        ),
                      if (pinned > 0)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: MediaQuery.paddingOf(context).top,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: pinned,
                              child: ColoredBox(
                                color:
                                    Theme.of(context).scaffoldBackgroundColor,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              else
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: StatusBarScrim(extraFade: 44),
                ),
              if (!widget.embedded) ...[
                PositionedDirectional(
                  top: MediaQuery.paddingOf(context).top + 8,
                  start: 8,
                  child: const GlassCircleButton.back(),
                ),
                PositionedDirectional(
                  top: MediaQuery.paddingOf(context).top + 8,
                  end: 8,
                  child: GlassActionGroup(actions: [
                    if (Theme.of(context).platform != TargetPlatform.iOS)
                      ProfileBackToTopAction(
                        canScroll: _canScrollToTop,
                        tooltip: _strings(context).profileBackToTop,
                        onPressed: _scrollToTop,
                      ),
                    GlassTopAction(
                      key: const ValueKey('profile-search'),
                      tooltip: ui(context, Copy.searchProfilePosts),
                      onPressed: _openProfileSearch,
                      icon: const Icon(Icons.search),
                    ),
                    _profileMenu(context),
                  ]),
                ),
              ],
              AnimatedBuilder(
                animation: _feed,
                builder: (context, _) => switch (_lastSeenPrompt) {
                  final saved? => _lastSeenBanner(context, saved),
                  null => const SizedBox.shrink(),
                },
              ),
              if (widget.embedded) _selfTopActions(context),
              _resumePill(context),
            ])),
      ));

  Widget _resumePill(BuildContext context) => AnimatedBuilder(
        animation: _feed,
        builder: (context, _) {
          if (_resumeEntry == null ||
              _lastSeenPrompt != null ||
              _resumeDismissed ||
              _restricted) {
            return const SizedBox.shrink();
          }
          final strings = _strings(context);
          return Positioned(
            left: 16,
            right: 16,
            bottom: _readingBottomInset(context),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: AppFloatingPill(
                dismissHaptic: !_routeGestureInProgress,
                buttonKey: const ValueKey('profile-resume-pill'),
                label: strings.profileContinueReading,
                icon: Icons.arrow_downward,
                onPressed: _loading ? null : _resumeReading,
                onDismiss: () {
                  if (!_routeGestureInProgress) {
                    setState(() => _resumeDismissed = true);
                  }
                },
                dismissKey: const ValueKey('profile-resume-dismiss'),
                dismissTooltip: strings.profileLastSeenDismiss,
              ),
            ),
          );
        },
      );

  void _openProfileSearch() =>
      Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => SearchPage(
          api: SearchApi(getJson: _getJson, profileUid: widget.uid),
          detailApi: _detail,
        ),
      ));

  double _coverHeightOf(BuildContext context) =>
      _coverBaseHeight + MediaQuery.paddingOf(context).top;

  AppLocalizations _strings(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(
          Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

  /// Self-profile controls over the cover.
  Widget _selfTopActions(BuildContext context) {
    final strings = _strings(context);
    return PositionedDirectional(
      top: MediaQuery.paddingOf(context).top + 8,
      end: 10,
      child: ValueListenableBuilder<double>(
        valueListenable: _selfChromeOpacity,
        builder: (context, opacity, child) => IgnorePointer(
          ignoring: opacity == 0,
          child: Opacity(opacity: opacity, child: child),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (widget.onSwitchAccount != null) ...[
            GlassPillButton(
              key: const ValueKey('profile-switch-account'),
              label: strings.switchAccount,
              icon: Icons.arrow_drop_down_rounded,
              onPressed: widget.onSwitchAccount,
            ),
            const SizedBox(width: 8),
          ],
          GlassActionGroup(actions: [
            if (Theme.of(context).platform != TargetPlatform.iOS)
              ProfileBackToTopAction(
                canScroll: _canScrollToTop,
                tooltip: strings.profileBackToTop,
                onPressed: _scrollToTop,
              ),
            GlassTopAction(
              key: const ValueKey('profile-search'),
              tooltip: ui(context, Copy.searchProfilePosts),
              onPressed: _openProfileSearch,
              icon: const Icon(Icons.search),
            ),
            if (widget.onOpenSettings != null)
              GlassTopAction(
                key: const ValueKey('profile-settings'),
                tooltip: ui(context, Copy.settings),
                onPressed: widget.onOpenSettings,
                icon: const Icon(Icons.settings_outlined),
              ),
          ]),
        ]),
      ),
    );
  }

  /// Right-aligned controls across from the overlapping avatar.
  Widget _primaryActions(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = _strings(context);
    final label =
        theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700);
    const actionHeight = 36.0;
    ButtonStyle tonalStyle(
      OutlinedBorder shape, {
      EdgeInsetsGeometry padding = EdgeInsets.zero,
      bool square = false,
    }) =>
        FilledButton.styleFrom(
          shape: shape,
          backgroundColor: colors.surfaceContainerHigh,
          foregroundColor: colors.onSurface,
          side: BorderSide.none,
          elevation: 0,
          minimumSize: square
              ? const Size.square(actionHeight)
              : const Size(0, actionHeight),
          fixedSize: square ? const Size.square(actionHeight) : null,
          maximumSize: square
              ? const Size.square(actionHeight)
              : const Size(double.infinity, actionHeight),
          padding: padding,
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
          textStyle: label,
        );
    if (widget.embedded) {
      final offlineTabId = _offlineSelfTabId;
      final canOpenOffline =
          widget.onOpenOfflineSaves != null || offlineTabId != null;
      if (!canOpenOffline && widget.onEditProfile == null) {
        return const SizedBox.shrink();
      }
      return Row(mainAxisSize: MainAxisSize.min, children: [
        if (canOpenOffline)
          FilledButton.tonalIcon(
            key: const ValueKey('profile-offline-saves'),
            style: tonalStyle(
              const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: widget.onOpenOfflineSaves ??
                () => _selectSelfTab(offlineTabId!),
            icon: const Icon(Icons.download_done_rounded, size: 16),
            label: Text(strings.offlineLibrary),
          ),
        if (canOpenOffline && widget.onEditProfile != null)
          const SizedBox(width: 8),
        if (widget.onEditProfile != null)
          FilledButton.tonal(
            key: const ValueKey('profile-edit'),
            style: tonalStyle(
              const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: widget.onEditProfile,
            child: Text(strings.settingsEditProfileShort),
          ),
      ]);
    }
    final owner = _blockState?.owner ?? _followState?.owner;
    final follow = _followState;
    final showFollow = follow != null &&
        follow.owner != widget.uid &&
        follow.profile.isFollowing != null &&
        !_restricted;
    final message = ProfileDirectMessageScope.maybeOf(context);
    final showMessage =
        message != null && owner != null && owner != widget.uid && !_restricted;
    final following = follow?.profile.isFollowing == true;
    final showSetGroup = showFollow && following && _canEditUserGroups(context);
    final followMe = _followMe;
    final isMutual = following && followMe == true;
    final followsMeOnly = !following && followMe == true;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (showMessage)
        Tooltip(
          message: strings.chatTab,
          child: FilledButton.tonal(
            key: const ValueKey('profile-message'),
            style: tonalStyle(const CircleBorder(), square: true),
            onPressed: () => message.onOpen(
                context,
                widget.uid,
                _profile?.name ??
                    widget.initialName ??
                    ui(context, Copy.weiboUser),
                _profile?.avatar ?? widget.initialAvatar),
            child: const Icon(Icons.mail_outline, size: 18),
          ),
        ),
      if (showSetGroup)
        Tooltip(
          message: strings.followGroupsSetGroup,
          child: FilledButton.tonal(
            key: const ValueKey('profile-set-group'),
            style: tonalStyle(const CircleBorder(), square: true),
            onPressed: _changingFollow || _blocking || _loading
                ? null
                : _openSetFollowGroups,
            child: const Icon(Icons.folder_outlined, size: 18),
          ),
        ),
      if ((showMessage || showSetGroup) && showFollow) const SizedBox(width: 4),
      if (showFollow)
        FilledButton(
          key: const ValueKey('profile-follow'),
          style: FilledButton.styleFrom(
            shape: const StadiumBorder(),
            backgroundColor:
                following ? colors.surfaceContainerHigh : colors.onSurface,
            foregroundColor: following ? colors.onSurface : colors.surface,
            side: BorderSide.none,
            elevation: 0,
            minimumSize: const Size(0, actionHeight),
            maximumSize: const Size(double.infinity, actionHeight),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
            textStyle: label,
          ),
          onPressed:
              _changingFollow || _blocking || _loading ? null : _changeFollow,
          child: isMutual
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.swap_horiz_rounded, size: 16),
                    const SizedBox(width: 4),
                    const UiText(Copy.mutualFollows),
                  ],
                )
              : following
                  ? const UiText(Copy.followingUser)
                  : followsMeOnly
                      ? Text(strings.followBackUser)
                      : const UiText(Copy.followUser),
        ),
    ]);
  }

  Widget _header(BuildContext context) {
    final profile = _profile;
    final avatar = profile?.avatar ?? widget.initialAvatar;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = _strings(context);
    final coverHeight = _coverHeightOf(context);
    const ringSize = _avatarSize + _avatarRing * 2;
    final muted =
        theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    final placeholder = Icon(Icons.person_outline,
        color: colors.onSurfaceVariant, size: _avatarSize * .5);
    final self = widget.embedded;
    final newFollowers = self && widget.newFollowers > 0;
    final owner = _blockState?.owner ?? _followState?.owner;
    final isOwnProfile = self || (owner != null && owner == widget.uid);
    final following =
        _followState?.profile.isFollowing ?? _profile?.isFollowing;
    final followMe = _followMe;
    final showFollowsYou =
        !isOwnProfile && !_restricted && followMe == true && following != true;
    final relation = !isOwnProfile && !_restricted ? _relation : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: coverHeight + math.max(ringSize / 2 + 2, 44.0),
        child: Stack(clipBehavior: Clip.none, children: [
          PositionedDirectional(
            top: 0,
            start: 0,
            end: 0,
            height: coverHeight,
            child: _covers.isEmpty
                ? ColoredBox(
                    key: const ValueKey('profile-banner'),
                    color: Color.alphaBlend(
                        colors.primary.withValues(alpha: .2),
                        theme.scaffoldBackgroundColor))
                : ProfileCoverSlideshow(
                    key: ValueKey((widget.uid, _generation)),
                    images: _covers,
                    height: coverHeight,
                    scroll: _scroll,
                    onImageChanged: (cover) => _activeCover.value = cover,
                  ),
          ),
          PositionedDirectional(
            start: 16,
            top: coverHeight - ringSize / 2,
            child: GestureDetector(
              onTap: avatar == null ? null : _openAvatar,
              child: Container(
                key: const ValueKey('profile-avatar'),
                width: ringSize,
                height: ringSize,
                padding: const EdgeInsets.all(_avatarRing),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.scaffoldBackgroundColor),
                child: ClipOval(
                  child: ColoredBox(
                    color: colors.surfaceContainerHighest,
                    child: avatar == null
                        ? placeholder
                        : CachedImage(avatar,
                            width: _avatarSize,
                            height: _avatarSize,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => placeholder),
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            end: 16,
            top: coverHeight - 4,
            child: _primaryActions(context),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 2, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              UserName(
                  name: profile?.name ??
                      widget.initialName ??
                      ui(context, Copy.weiboUser),
                  identity: profile?.identity ?? const UserIdentity(),
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
          if (profile?.verifiedReason case final reason? when reason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: UiText(Copy.verified0,
                  args: [reason],
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colors.onSurfaceVariant)),
            ),
          if (profile != null && profile.description.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 5),
                child: SelectionArea(
                    child: SafeEmojiText(profile.description,
                        style: theme.textTheme.bodyMedium))),
          if (_ipLocation.isNotEmpty)
            ValueListenableBuilder<bool>(
                valueListenable: IpLocationSettings.enabled,
                builder: (context, show, _) => show
                    ? Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          Icon(Icons.place_outlined,
                              size: 15, color: colors.onSurfaceVariant),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(strings.profileIpLocation(_ipLocation),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(color: colors.onSurfaceVariant)),
                          ),
                        ]))
                    : const SizedBox.shrink()),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: ProfileStatsWrap(
                separatorStyle: muted,
                runSpacing: 2,
                entries: [
                  _metricEntry(
                    context,
                    Copy.following0,
                    profile?.following,
                    () => _openPeople(ProfilePeopleKind.following),
                  ),
                  _metricEntry(
                    context,
                    Copy.followers0,
                    profile?.followersDisplay ?? profile?.followers,
                    () => _openPeople(
                      newFollowers && widget.onOpenPeople != null
                          ? ProfilePeopleKind.newFollowers
                          : ProfilePeopleKind.fans,
                    ),
                    newFollowers,
                  ),
                  if (_engagement case final total?)
                    _metricEntry(context, Copy.interactions0, total),
                ],
              ),
            ),
            if (showFollowsYou)
              AppBadge(
                  key: const ValueKey('profile-follows-you'),
                  label: strings.followsYouBadge,
                  pill: true,
                  backgroundColor: colors.primary.withValues(alpha: .12),
                  foregroundColor: colors.primary),
            if (self && widget.onFollowGroups != null)
              InkWell(
                key: const ValueKey('profile-follow-groups'),
                onTap: widget.onFollowGroups,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                  child: Text('${strings.followGroupsTitle} ›',
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.primary, fontWeight: FontWeight.w600)),
                ),
              ),
          ]),
          if (relation != null && relation.hasSummary)
            _commonFollowsSummary(context, relation),
        ]),
      ),
    ]);
  }

  Widget _commonFollowsSummary(
      BuildContext context, ProfileDetailRelation relation) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = _strings(context);
    final group = relation.followedByFollowing;
    final preview = group.users.take(3).toList();
    final total = group.total ?? preview.length;
    final separator =
        Localizations.localeOf(context).languageCode == 'zh' ? '、' : ', ';
    final names = preview.map((user) => '@${user.name}').join(separator);
    final summary = preview.isNotEmpty
        ? (total > preview.length
            ? strings.followedByFollowingSummary(names, total)
            : strings.followedByFollowingSummaryExact(names))
        : relation.friendInfo;
    if (summary.isEmpty) return const SizedBox.shrink();
    const avatarSize = 20.0;
    const overlap = 13.0;
    final stackWidth =
        preview.isEmpty ? 0.0 : avatarSize + (preview.length - 1) * overlap;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: InkWell(
        key: const ValueKey('profile-common-follows'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _openPeople(ProfilePeopleKind.common),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            children: [
              if (preview.isNotEmpty) ...[
                SizedBox(
                  width: stackWidth,
                  height: avatarSize,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var i = preview.length - 1; i >= 0; i--)
                        PositionedDirectional(
                          start: i * overlap,
                          top: 0,
                          child: Container(
                            width: avatarSize,
                            height: avatarSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colors.surfaceContainerHighest,
                              border: Border.all(
                                color: theme.scaffoldBackgroundColor,
                                width: 1.5,
                              ),
                            ),
                            child: ClipOval(
                              child: preview[i].avatar == null
                                  ? Icon(Icons.person_outline,
                                      size: 12, color: colors.onSurfaceVariant)
                                  : CachedImage(
                                      preview[i].avatar!,
                                      width: avatarSize,
                                      height: avatarSize,
                                      fit: BoxFit.cover,
                                      cacheWidth: 60,
                                      errorBuilder: (_, __, ___) => Icon(
                                        Icons.person_outline,
                                        size: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
              ] else ...[
                Icon(Icons.people_outline_rounded,
                    size: 16, color: colors.onSurfaceVariant),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: SafeEmojiText(
                  summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded,
                  size: 16, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  ProfileMetricEntry _metricEntry(
    BuildContext context,
    Copy label,
    Object? count, [
    VoidCallback? onTap,
    bool badge = false,
  ]) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final value = uiCount(context, count);
    final labelText = ui(context, label, ['']).trim();
    final valueStyle = theme.textTheme.bodyMedium
        ?.copyWith(color: colors.onSurface, fontWeight: FontWeight.w700);
    final labelStyle =
        theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    final estimatedWidth = 4.0 +
        ProfileStatsWrap.measureTextWidth(context, value, valueStyle) +
        4.0 +
        ProfileStatsWrap.measureTextWidth(context, labelText, labelStyle) +
        (badge ? 12.0 : 0.0);
    return ProfileMetricEntry(
      estimatedWidth: estimatedWidth,
      child: _metric(context, label, count, onTap, badge),
    );
  }

  Widget _metric(BuildContext context, Copy label, Object? count,
      [VoidCallback? onTap, bool badge = false]) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final value = uiCount(context, count);
    final semantics = ui(context, label, [value]);
    return Semantics(
      label:
          badge ? '$semantics, ${_strings(context).newFollowers}' : semantics,
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(value,
                style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface, fontWeight: FontWeight.w700)),
            const SizedBox(width: 4),
            Text(ui(context, label, ['']).trim(),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: colors.onSurfaceVariant)),
            if (badge)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Container(
                  key: const ValueKey('profile-new-followers-dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                      color: colors.error, shape: BoxShape.circle),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  void _openPeople(ProfilePeopleKind kind) {
    if (widget.onOpenPeople case final open?) {
      open(kind);
      return;
    }
    final owner = _blockState?.owner ?? _followState?.owner;
    final showCommon =
        !widget.embedded && (owner == null || owner != widget.uid);
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ProfilePeoplePage(
              uid: widget.uid,
              getJson: _getJson,
              initialKind: kind,
              showCommon: showCommon,
              initialRelation: _relation,
              cacheOwner: _relationCacheOwner,
            )));
  }
}

/// Pins its child below [topInset] once scrolled up to the status bar.
class _PinnedBelowStatusBarSliver extends StatelessWidget {
  const _PinnedBelowStatusBarSliver({
    super.key,
    required this.topInset,
    this.child,
  });

  final double topInset;
  final Widget? child;

  @override
  Widget build(BuildContext context) => _PinnedBelowStatusBarRenderObjectWidget(
        topInset: topInset,
        child:
            Semantics(container: true, explicitChildNodes: true, child: child),
      );
}

class _PinnedBelowStatusBarRenderObjectWidget
    extends SingleChildRenderObjectWidget {
  const _PinnedBelowStatusBarRenderObjectWidget({
    required this.topInset,
    super.child,
  });

  final double topInset;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPinnedBelowStatusBarSliver(topInset);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderPinnedBelowStatusBarSliver renderObject,
  ) {
    renderObject.topInset = topInset;
  }
}

class _RenderPinnedBelowStatusBarSliver extends RenderSliverSingleBoxAdapter {
  _RenderPinnedBelowStatusBarSliver(this._topInset);

  double _topInset;
  bool _pinned = false;

  set topInset(double value) {
    if (_topInset == value) return;
    _topInset = value;
    markNeedsLayout();
  }

  double get _childExtent {
    final c = child;
    if (c == null) return 0.0;
    assert(c.hasSize);
    return switch (constraints.axis) {
      Axis.vertical => c.size.height,
      Axis.horizontal => c.size.width,
    };
  }

  @override
  double childMainAxisPosition(covariant RenderObject child) => 0;

  @override
  void performLayout() {
    final constraints = this.constraints;
    child?.layout(constraints.asBoxConstraints(), parentUsesSize: true);
    final childExtent = _childExtent;
    final double naturalTop = constraints.viewportMainAxisExtent.isFinite
        ? math.max(
            0.0,
            constraints.viewportMainAxisExtent -
                constraints.remainingPaintExtent,
          )
        : 0.0;
    final double pinnedOrigin = math.max(0.0, _topInset - naturalTop);
    _pinned = pinnedOrigin > 0;
    final double paintOrigin = math.max(constraints.overlap, pinnedOrigin);
    final double paintExtent = math.min(
      childExtent,
      math.max(0.0, constraints.remainingPaintExtent - paintOrigin),
    );
    final double layoutExtent = (childExtent - constraints.scrollOffset)
        .clamp(0.0, paintExtent)
        .toDouble();
    geometry = SliverGeometry(
      scrollExtent: childExtent,
      paintOrigin: paintOrigin,
      paintExtent: paintExtent,
      layoutExtent: layoutExtent,
      maxPaintExtent: childExtent,
      maxScrollObstructionExtent: childExtent,
      cacheExtent:
          calculateCacheOffset(constraints, from: 0.0, to: childExtent),
      hasVisualOverflow: true,
    );
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    if (geometry != null &&
        (geometry!.layoutExtent < _childExtent || _pinned)) {
      config.addTagForChildren(RenderViewport.excludeFromScrolling);
    }
  }
}
