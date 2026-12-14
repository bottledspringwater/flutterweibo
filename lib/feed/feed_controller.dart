import 'dart:async';
import '../performance/background_work.dart';
import 'latest_timeline.dart';
import '../reading/reading_store.dart';
import '../reading/reading_position_settings.dart';
import '../l10n/copy.dart';
import 'package:flutter/foundation.dart';

import '../diagnostics/diagnostic_log.dart';
import 'feed_data.dart';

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
  int _restoreRevision = 0;
  String? get readingOwner => _owner;
  int get readingRevision => _restoreRevision;
  String? get readingAnchor => _timeline.anchor;
  bool hasGapBefore(String id) => _timeline.gaps.containsKey(id);
  bool canFillGap(String id) => _timeline.gaps[id] != null;
  String? _lastGap;
  Set<String> _timelineGapIds = const {};
  Set<String> get timelineGapIds => _timelineGapIds;

  void _publishTimelinePosts() {
    if (!listEquals(_posts, _timeline.posts)) {
      _posts = List.unmodifiable(_timeline.posts);
    }
    final gaps = _timeline.gaps.keys.toSet();
    if (!setEquals(gaps, _timelineGapIds)) {
      _timelineGapIds = Set.unmodifiable(gaps);
    }
  }

  Future<void> restoreTimeline(String? uid) async {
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
      _timeline.restore(data, decodedPosts: posts);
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
    if (!_posts.any((post) => post.id == id)) return;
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

  Future<void> refresh({bool restart = false, bool snapToNewestIfAtTop = false}) =>
      _fetch(
          refresh: true,
          restart: restart,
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
      bool snapToNewestIfAtTop = false}) async {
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
    _lastGap = gap;
    _lastWasRefresh = refresh;
    loading = true;
    refreshing = refresh;
    attempted = true;
    error = null;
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
        final wasAtTop =
            _timeline.anchor == null || _timeline.anchor == previousHead;
        if (refresh) {
          _timeline.refresh(page);
          if (snapToNewestIfAtTop &&
              previousHead != null &&
              wasAtTop &&
              _timeline.posts.isNotEmpty &&
              _timeline.posts.first.id != previousHead) {
            _timeline.anchor = _timeline.posts.first.id;
            _restoreRevision++;
          }
        } else if (gap != null) {
          _timeline.fill(gap, page);
        } else {
          _timeline.append(page);
        }
        _publishTimelinePosts();
        _next = _timeline.older;
        loadedPages = refresh ? 1 : loadedPages + 1;
        if (refresh) lastRefreshedAt = DateTime.now();
        _persist();
        // Only follow the new boundary, leaving older gaps for manual loading.
        if (refresh && previousHead != null) {
          final pageLimit = timelineRefreshPageLimit;
          final seen = <String>{};
          for (var count = 1; count < pageLimit; count++) {
            final next = _timeline.gaps[previousHead];
            if (next == null || !seen.add(next.parameters.toString())) break;
            _lastWasRefresh = false;
            _lastGap = previousHead;
            final extra = await load(next);
            if (_disposed || generation != _generation) return;
            _timeline.fill(
                previousHead,
                extra.next?.sameAs(next) == true
                    ? FeedPage(posts: extra.posts)
                    : extra);
            _publishTimelinePosts();
            _next = _timeline.older;
            loadedPages++;
            _persist();
          }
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
      final hasNewPosts = refresh || byId.length > _posts.length;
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
        error = failure;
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
        error = classified;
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
        loading = false;
        refreshing = false;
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
    _standardRefreshRevision++;
    _owner = null;
    _pendingRestoreOwner = null;
    _timeline.restore({});
    _lastGap = null;
    _posts = const [];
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
