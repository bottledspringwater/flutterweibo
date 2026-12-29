import 'dart:async';
import '../performance/background_work.dart';
import 'latest_timeline.dart';
import '../reading/reading_store.dart';
import '../reading/reading_position_settings.dart';
import '../l10n/copy.dart';
import 'package:flutter/foundation.dart';

import '../diagnostics/diagnostic_log.dart';
import 'feed_data.dart';

enum TimelinePrependKind { refresh, gapFill }

/// Each source owns its state; refreshes and session clearing invalidate old work.
class FeedController extends ChangeNotifier {
  FeedController(
      {required this.load,
      this.keepCursorOnOverlap = false,
      this.readingStore,
      this.readingKey = 'latest',
      this.diagnostics,
      this.diagnosticTarget,
      this.diagnosticSource});

  final ReadingStore? readingStore;
  final String readingKey;
  final _timeline = LatestTimeline();
  int timelineRefreshPageLimit = 1;
  String? _owner;
  String? _pendingRestoreOwner;
  int _timelinePrependRevision = 0;
  int get timelinePrependRevision => _timelinePrependRevision;
  TimelinePrependKind? _lastPrependKind;
  TimelinePrependKind? get lastPrependKind => _lastPrependKind;
  String? _lastPrependBoundaryId;
  String? get lastPrependBoundaryId => _lastPrependBoundaryId;
  int _restoreRevision = 0;
  int _sessionRestoreRevision = 0;
  String? get readingOwner => _owner;
  int get readingRevision => _restoreRevision;
  int get sessionRestoreRevision => _sessionRestoreRevision;
  String? get readingAnchor => _timeline.anchor;
  bool hasGapBefore(String id) => _timeline.gaps.containsKey(id);
  bool canFillGap(String id) => _timeline.gaps[id] != null;
  final Map<String, FeedException> _gapErrors = {};
  String? _loadingGapId;
  String? get loadingGapId => loading ? _loadingGapId : null;
  FeedException? gapError(String id) => _gapErrors[id];
  bool hasGapError(String id) => _gapErrors.containsKey(id);
  String? _lastGap;
  Set<String> _timelineGapIds = const {};
  Set<String> get timelineGapIds => _timelineGapIds;

  Set<String> _timelinePostIds = const {};

  void _publishTimelinePosts() {
    if (!listEquals(_posts, _timeline.posts)) {
      _posts = List.unmodifiable(_timeline.posts);
      _timelinePostIds = {for (final post in _posts) post.id};
    }
    final gaps = _timeline.gaps.keys.toSet();
    if (!setEquals(gaps, _timelineGapIds)) {
      _timelineGapIds = Set.unmodifiable(gaps);
    }
    _gapErrors.removeWhere((id, _) => !_timeline.gaps.containsKey(id));
  }

  Future<void> restoreTimeline(String? uid, {bool snapToNewest = false}) async {
    if (_disposed ||
        readingStore == null ||
        (uid == _owner && _pendingRestoreOwner == null)) {
      return;
    }
    reset();
    if (uid == null) return;
    final revision = _restoreRevision;
    _pendingRestoreOwner = uid;
    try {
      final data = await readingStore!.loadTimeline(uid, readingKey);
      if (_disposed || revision != _restoreRevision) return;
      final snapshots = data['posts'];
      final posts = await decodeInBackground(
          snapshots, ReadingStore.decodePosts,
          large: snapshots is List && snapshots.length >= 12);
      if (_disposed || revision != _restoreRevision) return;
      _owner = uid;
      _pendingRestoreOwner = null;
      _sessionRestoreRevision++;
      _timeline.restore(data, decodedPosts: posts);
      if (snapToNewest && _timeline.posts.isNotEmpty) {
        _timeline.anchor = _timeline.posts.first.id;
      }
      _publishTimelinePosts();
      _next = _timeline.older;
      notifyListeners();
    } finally {
      if (revision == _restoreRevision) _pendingRestoreOwner = null;
    }
  }

  void rememberPost(String id) {
    if (_owner == null ||
        id == _timeline.anchor ||
        !ReadingPositionSettings.enabled(ReadingPositionOption.home).value)
      return;
    if (!_timelinePostIds.contains(id)) return;
    _timeline.anchor = id;
    unawaited(readingStore!.saveTimelineAnchor(_owner!, readingKey, id));
  }

  void _persist() {
    if (_owner case final uid?) {
      unawaited(
          readingStore!.saveTimeline(uid, readingKey, _timeline.snapshot()));
    }
  }

  Future<void> fillGap(String id) => _fetch(refresh: false, gap: id);

  final DiagnosticLog? diagnostics;
  final DiagnosticTarget? diagnosticTarget;
  final DiagnosticSource? diagnosticSource;

  final Future<FeedPage> Function(FeedCursor? cursor) load;
  final bool keepCursorOnOverlap;
  List<WeiboPost> _posts = const [];
  FeedCursor? _next;
  FeedException? error;
  bool loading = false;
  bool refreshing = false;
  Completer<void>? _activeRefreshCompleter;
  bool attempted = false;
  int loadedPages = 0;
  DateTime? lastRefreshedAt;
  int _generation = 0;
  int _standardRefreshRevision = 0;
  int get standardRefreshRevision => _standardRefreshRevision;
  bool _disposed = false;
  bool _lastWasRefresh = true;

  List<WeiboPost> get posts => _posts;
  bool get hasMore => _next != null;
  FeedCursor? get nextCursor => _next;
  bool isRefreshStale(Duration maxAge, {DateTime? now}) =>
      !attempted ||
      lastRefreshedAt == null ||
      (now ?? DateTime.now()).difference(lastRefreshedAt!) >= maxAge;

  Future<void> refresh(
          {bool restart = false,
          bool snapToNewestIfAtTop = false,
          bool snapToNewest = false}) =>
      _fetch(
          refresh: true,
          restart: restart,
          snapToNewest: snapToNewest,
          snapToNewestIfAtTop: snapToNewestIfAtTop);
  Future<void> loadMore() => _fetch(refresh: false);
  Future<void> retry() => _fetch(refresh: _lastWasRefresh, gap: _lastGap);
  Future<void> waitForRefresh() =>
      _activeRefreshCompleter?.future ?? Future<void>.value();

  void _completeActiveRefresh() {
    final completer = _activeRefreshCompleter;
    _activeRefreshCompleter = null;
    completer?.complete();
  }

  void restoreCachedPage(FeedPage page) {
    if (_disposed || loading || attempted) return;
    _posts = List.unmodifiable(page.posts);
    _next = page.next;
    attempted = true;
    notifyListeners();
  }

  /// Explicitly resume a saved profile window, invalidating any late refresh.
  void resumeReadingPage(FeedPage page) {
    if (_disposed || _owner != null) return;
    _generation++;
    _completeActiveRefresh();
    final posts = {for (final post in _posts) post.id: post};
    for (final post in page.posts) posts.putIfAbsent(post.id, () => post);
    _posts = List.unmodifiable(posts.values);
    _next = page.next;
    loading = refreshing = false;
    attempted = true;
    error = null;
    notifyListeners();
  }

  Future<void> _fetch(
      {required bool refresh,
      String? gap,
      bool restart = false,
      bool snapToNewestIfAtTop = false,
      bool snapToNewest = false}) async {
    if (_disposed ||
        (loading && (!refresh || refreshing && !restart)) ||
        (!refresh && (gap == null ? _next : _timeline.gaps[gap]) == null))
      return;
    final generation = ++_generation;
    final refreshCompleter =
        refresh ? (_activeRefreshCompleter ??= Completer<void>()) : null;
    if (refresh && _pendingRestoreOwner != null) {
      // Keep the account's timeline active when the network supersedes disk.
      _owner = _pendingRestoreOwner;
      _pendingRestoreOwner = null;
      _restoreRevision++;
    }
    final cursor = refresh ? null : (gap == null ? _next : _timeline.gaps[gap]);
    var activeGap = gap;
    var timelineChanged = false;
    _lastGap = gap;
    _lastWasRefresh = refresh;
    _loadingGapId = gap;
    loading = true;
    refreshing = refresh;
    attempted = true;
    if (gap != null) {
      _gapErrors.remove(gap);
    } else {
      error = null;
    }
    notifyListeners();
    final span = diagnostics?.begin(DiagnosticEvent.feed,
        target: diagnosticTarget, source: diagnosticSource);
    try {
      final result = await load(cursor);
      if (_disposed || generation != _generation) return;
      span?.finish(
          result.posts.isEmpty
              ? DiagnosticOutcome.empty
              : DiagnosticOutcome.succeeded,
          count: result.posts.length);
      if (_owner != null) {
        final page = result.next?.sameAs(cursor) == true
            ? FeedPage(posts: result.posts)
            : result;
        final previousHead = _timeline.posts.firstOrNull?.id;
        final catchUpBoundary = _timeline.chronologicalHeadId;
        final previousSecond =
            _timeline.posts.length > 1 ? _timeline.posts[1].id : null;
        final previousAnchor = _timeline.anchor ?? previousHead;
        final beforeAnchorIndex = previousAnchor == null
            ? -1
            : _timeline.posts.indexWhere((post) => post.id == previousAnchor);
        final wasAtTop =
            _timeline.anchor == null || _timeline.anchor == previousHead;
        void updateRefreshPosition() {
          final shouldSnap = snapToNewest ||
              (snapToNewestIfAtTop && previousHead != null && wasAtTop);
          if (shouldSnap && _timeline.posts.isNotEmpty) {
            final nextHead = _timeline.posts.first.id;
            if (_timeline.anchor != nextHead ||
                (previousHead != null && nextHead != previousHead)) {
              _timeline.anchor = nextHead;
              _restoreRevision++;
            } else if (snapToNewest) {
              _restoreRevision++;
            }
          } else if (!shouldSnap &&
              previousHead != null &&
              _timeline.posts.isNotEmpty) {
            if (_timeline.posts.first.id != previousHead) {
              _timelinePrependRevision++;
              _lastPrependKind = TimelinePrependKind.refresh;
              _lastPrependBoundaryId = previousHead;
            } else if (beforeAnchorIndex > 0) {
              final afterAnchorIndex = _timeline.posts
                  .indexWhere((post) => post.id == previousAnchor);
              if (afterAnchorIndex > beforeAnchorIndex) {
                _timelinePrependRevision++;
                _lastPrependKind = TimelinePrependKind.refresh;
                _lastPrependBoundaryId = previousAnchor;
              }
            } else if (previousSecond != null) {
              final afterSecondIndex = _timeline.posts
                  .indexWhere((post) => post.id == previousSecond);
              if (afterSecondIndex > 1) {
                _timelinePrependRevision++;
                _lastPrependKind = TimelinePrependKind.refresh;
                _lastPrependBoundaryId = previousSecond;
              }
            }
          }
        }

        if (refresh) {
          _timeline.refresh(page);
          if (page.posts.isNotEmpty) updateRefreshPosition();
        } else if (gap != null) {
          final beforeIndex =
              _timeline.posts.indexWhere((post) => post.id == gap);
          _timeline.fill(gap, page);
          final afterIndex =
              _timeline.posts.indexWhere((post) => post.id == gap);
          if (beforeIndex >= 0 && afterIndex > beforeIndex) {
            _timelinePrependRevision++;
            _lastPrependKind = TimelinePrependKind.gapFill;
            _lastPrependBoundaryId = gap;
          }
        } else {
          _timeline.append(page);
        }
        _publishTimelinePosts();
        _next = _timeline.older;
        loadedPages = refresh ? 1 : loadedPages + 1;
        if (refresh) lastRefreshedAt = DateTime.now();
        timelineChanged = true;
        // Only follow the new boundary, leaving older gaps for manual loading.
        if (refresh) {
          final pageLimit = timelineRefreshPageLimit;
          final seen = <String>{};
          var batch = page;
          var positioned = page.posts.isNotEmpty;
          for (var count = 1; count < pageLimit; count++) {
            if (batch.posts.isEmpty && batch.filteredAds == 0) break;
            if (catchUpBoundary == null && _timeline.posts.isNotEmpty) break;
            final next = catchUpBoundary == null
                ? _timeline.older
                : _timeline.gaps[catchUpBoundary];
            if (next == null || !seen.add(next.parameters.toString())) break;
            _lastWasRefresh = false;
            _lastGap = catchUpBoundary;
            activeGap = catchUpBoundary;
            _loadingGapId = catchUpBoundary;
            _gapErrors.remove(catchUpBoundary);
            final extra = await load(next);
            if (_disposed || generation != _generation) return;
            batch = extra.next?.sameAs(next) == true ||
                    seen.contains(extra.next?.parameters.toString())
                ? FeedPage(posts: extra.posts)
                : extra;
            if (catchUpBoundary == null) {
              _timeline.append(batch);
            } else {
              _timeline.fill(catchUpBoundary, batch);
            }
            if (!positioned && batch.posts.isNotEmpty) {
              updateRefreshPosition();
              positioned = true;
            }
            _publishTimelinePosts();
            _next = _timeline.older;
            loadedPages++;
          }
          if (!positioned) updateRefreshPosition();
        }
        return;
      }
      final byId = <String, WeiboPost>{
        if (!refresh)
          for (final post in _posts) post.id: post,
      };
      for (final post in result.posts) {
        byId.putIfAbsent(post.id, () => post);
      }
      final hasNewPosts =
          refresh || byId.length > _posts.length || result.filteredAds > 0;
      _posts = List.unmodifiable(byId.values);
      if (refresh) _standardRefreshRevision++;
      _next = (hasNewPosts || keepCursorOnOverlap) &&
              result.next != null &&
              !result.next!.sameAs(cursor)
          ? result.next
          : null;
      loadedPages = refresh ? 1 : loadedPages + 1;
      if (refresh) lastRefreshedAt = DateTime.now();
    } on FeedException catch (failure) {
      if (!_disposed && generation == _generation) {
        if (activeGap != null && _timeline.gaps.containsKey(activeGap)) {
          _gapErrors[activeGap] = failure;
        } else {
          error = failure;
        }
        span?.finish(
          failure.rateLimited
              ? DiagnosticOutcome.rateLimited
              : failure.needsSession
                  ? DiagnosticOutcome.needsSession
                  : DiagnosticOutcome.failed,
          path: failure.endpoint,
          http: failure.httpStatus,
          code: failure.weiboCode,
          errorType: failure.errorType,
        );
      }
    } catch (e) {
      if (!_disposed && generation == _generation) {
        final classified = classifyUnexpectedError(
          e,
          fallbackMessage: Copy.unableToLoadCheckYourConnectionAnd,
          diagnostics: diagnostics ?? DiagnosticLog.app,
          event: DiagnosticEvent.feed,
          target: diagnosticTarget,
        );
        if (activeGap != null && _timeline.gaps.containsKey(activeGap)) {
          _gapErrors[activeGap] = classified;
        } else {
          error = classified;
        }
        span?.finish(
          classified.effectiveKind == FeedErrorKind.timeout
              ? DiagnosticOutcome.timedOut
              : classified.effectiveKind == FeedErrorKind.parseError
                  ? DiagnosticOutcome.parseError
                  : DiagnosticOutcome.failed,
          errorType: classified.errorType,
        );
      }
    } finally {
      span?.finish(DiagnosticOutcome.cancelled);
      if (!_disposed && generation == _generation) {
        // A failed catch-up still leaves the earlier pages worth keeping.
        if (timelineChanged) _persist();
        loading = false;
        refreshing = false;
        _loadingGapId = null;
        if (refreshCompleter != null &&
            identical(refreshCompleter, _activeRefreshCompleter)) {
          _completeActiveRefresh();
        }
        notifyListeners();
      }
    }
  }

  /// Removes a single post from the active feed (e.g. after official
  /// "not interested" feedback is accepted by the server).
  bool removePost(String id) {
    if (_disposed || id.isEmpty) return false;
    if (_owner != null) {
      if (!_timeline.remove(id)) return false;
      _publishTimelinePosts();
      _next = _timeline.older;
      _persist();
      notifyListeners();
      return true;
    }
    final next = _posts.where((post) => post.id != id).toList();
    if (next.length == _posts.length) return false;
    _posts = List.unmodifiable(next);
    notifyListeners();
    return true;
  }

  void reset() {
    if (_disposed) return;
    _generation++;
    _completeActiveRefresh();
    _restoreRevision++;
    _sessionRestoreRevision++;
    _standardRefreshRevision++;
    _owner = null;
    _pendingRestoreOwner = null;
    _timeline.restore({});
    _lastPrependKind = null;
    _lastPrependBoundaryId = null;
    _lastGap = null;
    _loadingGapId = null;
    _gapErrors.clear();
    _posts = const [];
    _timelinePostIds = const {};
    _timelineGapIds = const {};
    _next = null;
    error = null;
    loading = false;
    refreshing = false;
    attempted = false;
    loadedPages = 0;
    lastRefreshedAt = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _completeActiveRefresh();
    super.dispose();
  }
}
